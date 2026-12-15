# ARSNET - Windows Update: ciclo de vida de la versión, última actualización, fallos recientes, reinicio pendiente,
# servicios y directivas. Solo lectura: ARSNET no instala, pausa ni reconfigura Windows Update.

# Fin de servicio publicado por Microsoft (tabla de ARSNET; verifícalo en learn.microsoft.com/lifecycle).
#   consumer: Home, Pro, Pro Education, Pro for Workstations   enterprise: Enterprise, Education, IoT Enterprise
$script:ArsWindowsLifecycle = @{
    19044 = @{ name = 'Windows 10 21H2'; consumer = '2023-06-13'; enterprise = '2024-06-11' }
    19045 = @{ name = 'Windows 10 22H2'; consumer = '2025-10-14'; enterprise = '2025-10-14' }
    22000 = @{ name = 'Windows 11 21H2'; consumer = '2023-10-10'; enterprise = '2024-10-08' }
    22621 = @{ name = 'Windows 11 22H2'; consumer = '2024-10-08'; enterprise = '2025-10-14' }
    22631 = @{ name = 'Windows 11 23H2'; consumer = '2025-11-11'; enterprise = '2026-11-10' }
    26100 = @{ name = 'Windows 11 24H2'; consumer = '2026-10-13'; enterprise = '2027-10-12' }
    26200 = @{ name = 'Windows 11 25H2'; consumer = '2027-10-12'; enterprise = '2028-10-10' }
}
$script:ArsWindowsLtsc = @{
    14393 = @{ name = 'Windows 10 Enterprise LTSB 2016'; end = '2026-10-13' }
    17763 = @{ name = 'Windows 10 Enterprise LTSC 2019'; end = '2029-01-09' }
    19044 = @{ name = 'Windows 10 Enterprise LTSC 2021'; end = '2027-01-12' }
    26100 = @{ name = 'Windows 11 Enterprise LTSC 2024'; end = '2029-10-09' }
}

# Pura: estado de soporte de una build y edición en una fecha dada.
function Get-ArsWindowsSupport([int]$Build, [string]$EditionId, [datetime]$Now) {
    $out = @{ known = $false; name = ''; end = $null; family = ''; status = 'INFO'; title = ''; detail = '' }
    $ed = [string]$EditionId
    $isLtsc = ($ed -match 'EnterpriseS')
    $entry = $null
    if ($isLtsc -and $script:ArsWindowsLtsc.ContainsKey($Build)) {
        $e = $script:ArsWindowsLtsc[$Build]
        $out.known = $true; $out.name = $e.name; $out.family = 'LTSC'; $out.end = [datetime]::ParseExact($e.end, 'yyyy-MM-dd', $null)
    } elseif ($script:ArsWindowsLifecycle.ContainsKey($Build)) {
        $e = $script:ArsWindowsLifecycle[$Build]
        $ent = ($ed -match '^(Enterprise|Education|IoTEnterprise|ServerRdsh)')
        $out.known = $true; $out.name = $e.name
        $out.family = $(if ($ent) { 'Enterprise/Education' } else { 'Home/Pro' })
        $out.end = [datetime]::ParseExact($(if ($ent) { $e.enterprise } else { $e.consumer }), 'yyyy-MM-dd', $null)
    } elseif ($Build -gt 0 -and $Build -lt 19044) {
        $out.known = $true; $out.name = "Windows 10 (build $Build)"; $out.family = 'todas'; $out.end = [datetime]'2022-06-14'
    }
    if (-not $out.known) {
        $out.title = "Build $Build no está en la tabla de ciclo de vida de ARSNET"
        $out.detail = 'Puede ser una versión más reciente o de Windows Insider. Comprueba el soporte en learn.microsoft.com/lifecycle.'
        return $out
    }
    $endTxt = $out.end.ToString('dd/MM/yyyy')
    $isWin10 = ($Build -lt 22000)
    if ($out.end -lt $Now) {
        $out.status = 'WARNING'
        $out.title = "$($out.name) ($($out.family)) ya no recibe actualizaciones de seguridad (desde $endTxt)"
        if ($isWin10 -and $out.family -ne 'LTSC') { $out.detail = 'Actualiza a Windows 11 si el hardware es compatible, o inscribe el equipo en Extended Security Updates (ESU). Sin parches, el equipo queda expuesto.' }
        else { $out.detail = 'Instala la versión más reciente desde Windows Update (feature update). Sin parches, el equipo queda expuesto.' }
    } elseif (($out.end - $Now).TotalDays -le 120) {
        $out.status = 'INFO'
        $out.title = "$($out.name) ($($out.family)): el soporte termina el $endTxt"
        $out.detail = 'Planifica la actualización a la versión siguiente antes de esa fecha.'
    } else {
        $out.status = 'PASS'
        $out.title = "$($out.name) ($($out.family)) con soporte hasta el $endTxt"
    }
    return $out
}

function ConvertTo-ArsHResultHex($Value) {
    if ($null -eq $Value -or [string]$Value -eq '') { return '' }
    $n = [int64]$Value
    if ($n -lt 0) { $n += 4294967296 }
    return ('0x{0:X8}' -f $n)
}

$script:ArsWuErrors = @{
    '0x800F0922' = 'No se pudo completar: conexión con los servidores, partición reservada del sistema pequeña o actualización de WinRE/.NET.'
    '0x80073712' = 'Faltan o están dañados archivos del component store: DISM RestoreHealth y SFC (Repair Center).'
    '0x800F081F' = 'Falta el origen de los archivos: DISM RestoreHealth y reintentar.'
    '0x800F0831' = 'Falta una actualización previa del component store: instala la última acumulativa o ejecuta DISM RestoreHealth.'
    '0x800F0988' = 'Error del component store: DISM /StartComponentCleanup (paso manual) y reintentar.'
    '0x80070643' = 'Error genérico del instalador (frecuente en .NET y en la actualización de WinRE con partición de recuperación pequeña).'
    '0x8024402C' = 'No se pudo conectar: proxy, DNS o firewall.'
    '0x80244022' = 'El servidor de actualizaciones no respondió (HTTP 503). Reintenta más tarde.'
    '0x80240034' = 'Falló la descarga. Reintenta; si se repite, sigue el procedimiento de Microsoft para restablecer Windows Update.'
    '0x80070005' = 'Acceso denegado: otra herramienta de seguridad o permisos.'
    '0x80070002' = 'No se encontraron archivos durante la instalación: reintenta tras DISM y SFC.'
    '0x8007000D' = 'Datos de la actualización no válidos o dañados: reintenta; DISM RestoreHealth.'
    '0x800705B4' = 'Tiempo de espera agotado.'
    '0x80070070' = 'Espacio en disco insuficiente.'
    '0xC1900101' = 'Actualización de versión revertida por un driver: actualiza drivers (almacenamiento, vídeo, red) y desconecta periféricos.'
    '0xC1900208' = 'Una aplicación incompatible bloquea la actualización de versión.'
    '0x80246017' = 'Descarga denegada por permisos o directiva.'
    '0x80072EE2' = 'Tiempo de espera de red agotado.'
    '0x80072EFD' = 'No se pudo conectar con el servidor (red, proxy o firewall).'
    '0x80072EFE' = 'La conexión se interrumpió (red, proxy o firewall).'
    '0x80072F8F' = 'Error de certificado: revisa la fecha y la hora del equipo.'
}

# Clave para reconocer la misma actualización en otra versión o mes: KB y título sin fecha, KB ni versión.
function Get-ArsWuKey([string]$Title) {
    $kb = [regex]::Match($Title, 'KB\d{6,8}', 'IgnoreCase')
    $t = $Title -replace '^\s*\d{4}-\d{2}\s+', '' -replace '\(?KB\d{6,8}\)?', '' -replace '\((Version|Versión)?\s*[\d.]+\)', '' -replace '\s+-\s+', ' ' -replace '\s+', ' '
    return @{ kb = $(if ($kb.Success) { $kb.Value.ToUpperInvariant() } else { '' }); title = $t.Trim().ToLowerInvariant() }
}

# Pura: fallos de instalación recientes que no se resolvieron después. Se da por resuelto si más tarde se instaló
# con éxito el mismo KB (p. ej. firmas de Defender de otra versión) o la misma actualización de otro mes.
# $History: entradas @{ date; title; resultCode; operation; hresult } (ResultCode 2/3 éxito, 4/5 fallo; Operation 1 instalación)
function Get-ArsWuFailures($History, [datetime]$Now, [int]$Days = 30) {
    $items = @($History | Where-Object { $_ -and [int]$_.operation -eq 1 })
    $since = $Now.AddDays(-$Days)
    $ok = @($items | Where-Object { @(2, 3) -contains [int]$_.resultCode } | ForEach-Object { $k = Get-ArsWuKey $_.title; @{ date = [datetime]$_.date; kb = $k.kb; title = $k.title } })
    $out = New-Object System.Collections.ArrayList
    foreach ($h in $items) {
        if (@(4, 5) -notcontains [int]$h.resultCode) { continue }
        if ([datetime]$h.date -lt $since) { continue }
        $k = Get-ArsWuKey $h.title
        $later = @($ok | Where-Object { $_.date -gt [datetime]$h.date -and (($k.kb -and $_.kb -eq $k.kb) -or ($k.title -and $_.title -eq $k.title)) })
        $hex = ConvertTo-ArsHResultHex $h.hresult
        [void]$out.Add(@{ date = $h.date; title = $h.title; hresult = $hex; resolved = ($later.Count -gt 0); hint = $script:ArsWuErrors[$hex] })
    }
    return , $out
}

# Pura: regla de días desde la última actualización instalada.
function Get-ArsUpdateAgeStatus($Days) {
    if ($null -eq $Days) { return 'NOT_AVAILABLE' }
    if ($Days -gt 90) { return 'FAIL' }
    if ($Days -gt 45) { return 'WARNING' }
    return 'PASS'
}

function Get-ArsWuHistory([int]$Max = 200) {
    $list = New-Object System.Collections.ArrayList
    try {
        $s = New-Object -ComObject Microsoft.Update.Session
        $q = $s.CreateUpdateSearcher()
        $n = $q.GetTotalHistoryCount()
        if ($n -gt 0) {
            foreach ($e in @($q.QueryHistory(0, [Math]::Min($n, $Max)))) {
                if (-not $e.Title) { continue }
                [void]$list.Add(@{ date = $e.Date.ToLocalTime(); title = [string]$e.Title; resultCode = [int]$e.ResultCode; operation = [int]$e.Operation; hresult = $e.HResult })
            }
        }
    } catch { return $null }
    return , $list
}

function Invoke-DiagWindowsUpdate($Params, $JobDir) {
    $r = New-ArsResult
    $now = Get-Date
    $os = Get-CimInstance Win32_OperatingSystem
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $build = [int]$os.BuildNumber
    $dv = $cv.DisplayVersion; if (-not $dv) { $dv = $cv.ReleaseId }
    $sup = Get-ArsWindowsSupport $build ([string]$cv.EditionID) $now
    Add-ArsFinding $r $sup.status $sup.title $sup.detail "$($os.Caption) $dv · build $build.$($cv.UBR) · EditionID $($cv.EditionID) · fechas según la tabla de ciclo de vida incluida en ARSNET"

    # Última actualización del sistema (paquetes instalados: independiente del idioma)
    $hotfixes = @()
    try { $hotfixes = @(Get-CimInstance Win32_QuickFixEngineering -ErrorAction Stop | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending) } catch { }
    $daysSince = $null
    if ($hotfixes.Count) {
        $last = $hotfixes[0]
        $daysSince = [int][Math]::Floor(($now - [datetime]$last.InstalledOn).TotalDays)
        $st = Get-ArsUpdateAgeStatus $daysSince
        $ev = "Último paquete: $($last.HotFixID) instalado el $(([datetime]$last.InstalledOn).ToString('dd/MM/yyyy')) ($daysSince días) · umbral WARNING > 45 días, FAIL > 90"
        $title = @{ PASS = 'Windows se actualizó recientemente'; WARNING = 'Windows lleva más de 45 días sin instalar actualizaciones'; FAIL = 'Windows lleva más de 90 días sin actualizarse' }[$st]
        Add-ArsFinding $r $st $title $(if ($st -ne 'PASS') { 'Abre Windows Update, busca actualizaciones e instálalas (con autorización del cliente). Si fallan, revisa los códigos de error de abajo.' } else { '' }) $ev
        $rows = @($hotfixes | Select-Object -First 12 | ForEach-Object { , @([string]$_.HotFixID, [string]$_.Description, ([datetime]$_.InstalledOn).ToString('dd/MM/yyyy')) })
        Add-ArsTable $r 'Paquetes instalados recientes (Get-HotFix)' @('KB', 'Tipo', 'Instalado') $rows
    } else {
        Add-ArsFinding $r 'NOT_AVAILABLE' 'No se pudo leer la lista de actualizaciones instaladas' '' 'Win32_QuickFixEngineering'
    }

    # Historial de Windows Update: fallos recientes
    $hist = Get-ArsWuHistory
    $pendingCount = $null
    if ($null -eq $hist) {
        Add-ArsFinding $r 'NOT_AVAILABLE' 'No se pudo leer el historial de Windows Update' 'El servicio Windows Update puede estar deshabilitado.' 'Microsoft.Update.Session'
    } else {
        $fails = Get-ArsWuFailures $hist $now 30
        $pending = @($fails | Where-Object { -not $_.resolved })
        $pendingCount = $pending.Count
        if ($pending.Count) {
            $codes = @($pending | ForEach-Object { $_.hresult } | Where-Object { $_ } | Select-Object -Unique) -join ', '
            Add-ArsFinding $r 'WARNING' "$($pending.Count) actualización(es) fallaron en 30 días y no se instalaron después" 'Revisa los códigos en la tabla. Los daños del component store se reparan en el Repair Center (DISM RestoreHealth y SFC); después reintenta desde Windows Update.' "Códigos: $codes"
        } elseif ($fails.Count) {
            Add-ArsFinding $r 'PASS' 'Los fallos recientes de Windows Update se resolvieron después' '' "$($fails.Count) fallo(s) en 30 días con instalación correcta posterior"
        } else {
            Add-ArsFinding $r 'PASS' 'Sin fallos de instalación en 30 días' '' "Historial de Windows Update: $($hist.Count) entradas leídas"
        }
        if ($fails.Count) {
            $rows = @($fails | ForEach-Object { , @(([datetime]$_.date).ToString('dd/MM/yyyy HH:mm'), $_.title, $_.hresult, $(if ($_.resolved) { 'PASS' } else { 'WARNING' }), $(if ($_.hint) { $_.hint } else { 'Busca el código en la documentación de Microsoft.' })) })
            Add-ArsTable $r 'Fallos de instalación (30 días)' @('Fecha', 'Actualización', 'Código', 'Estado', 'Orientación') $rows
        }
        $recent = @($hist | Where-Object { $_.operation -eq 1 } | Select-Object -First 15 | ForEach-Object { , @(([datetime]$_.date).ToString('dd/MM/yyyy HH:mm'), $_.title, @{ 0 = 'No iniciada'; 1 = 'En curso'; 2 = 'Correcta'; 3 = 'Correcta con errores'; 4 = 'Fallida'; 5 = 'Cancelada' }[[int]$_.resultCode]) })
        if ($recent.Count) { Add-ArsTable $r 'Historial reciente de Windows Update' @('Fecha', 'Actualización', 'Resultado') $recent }
    }

    # Reinicio pendiente
    $pr = Get-ArsPendingReboot
    if ($pr.pending) { Add-ArsFinding $r 'WARNING' 'Reinicio pendiente para terminar de instalar actualizaciones' 'Reinicia (Restart) antes de seguir reparando o instalando.' ('Origen: ' + ($pr.reasons -join ', ')) }
    else { Add-ArsFinding $r 'PASS' 'Sin reinicio pendiente de Windows Update/CBS' '' $(if ($pr.pendingFileRename) { 'Hay PendingFileRenameOperations (habitual tras instalar programas).' } else { '' }) }

    # Servicios necesarios (solo lectura)
    $svcRows = New-Object System.Collections.ArrayList
    $disabled = New-Object System.Collections.ArrayList
    foreach ($s in @(@('wuauserv', 'Windows Update'), @('bits', 'Background Intelligent Transfer Service'), @('cryptsvc', 'Cryptographic Services'), @('TrustedInstaller', 'Windows Modules Installer'), @('UsoSvc', 'Update Orchestrator Service'))) {
        try {
            $svc = Get-Service -Name $s[0] -ErrorAction Stop
            $startType = [string]$svc.StartType
            $st = $(if ($startType -eq 'Disabled') { 'FAIL' } else { 'PASS' })
            if ($st -eq 'FAIL') { [void]$disabled.Add($s[1]) }
            [void]$svcRows.Add(@($s[1], $s[0], [string]$svc.Status, $startType, $st))
        } catch { [void]$svcRows.Add(@($s[1], $s[0], 'No encontrado', '', 'WARNING')) }
    }
    Add-ArsTable $r 'Servicios de Windows Update' @('Servicio', 'Nombre', 'Estado actual', 'Inicio', 'Estado') $svcRows
    if ($disabled.Count) { Add-ArsFinding $r 'FAIL' "Servicios de actualización deshabilitados: $($disabled -join ', ')" 'Windows no podrá actualizarse. Suele deberse a herramientas de "optimización". ARSNET no los cambia: reactívalos en Services (Startup type: Manual) con autorización del cliente.' 'StartType = Disabled' }
    else { Add-ArsFinding $r 'PASS' 'Servicios de Windows Update no deshabilitados' '' 'Detenido con inicio Manual es normal: Windows los arranca cuando los necesita.' }

    # Directivas y pausa
    $pol = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    try {
        $p = Get-ItemProperty $pol -ErrorAction Stop
        if ($p.WUServer) { Add-ArsFinding $r 'INFO' 'Actualizaciones gestionadas por un servidor WSUS' 'Las actualizaciones las aprueba el departamento de TI.' "WUServer = $($p.WUServer)" }
        if ($p.TargetReleaseVersionInfo) { Add-ArsFinding $r 'INFO' "Versión de Windows fijada por directiva: $($p.TargetReleaseVersionInfo)" 'Windows no pasará a una versión posterior mientras exista la directiva.' 'TargetReleaseVersionInfo' }
    } catch { }
    try {
        $au = Get-ItemProperty "$pol\AU" -ErrorAction Stop
        if ([int]$au.NoAutoUpdate -eq 1) { Add-ArsFinding $r 'WARNING' 'Actualizaciones automáticas desactivadas por directiva' 'El equipo no se actualizará solo. Si no lo gestiona una empresa, suele ser obra de una herramienta de "optimización": coméntalo con el cliente.' 'AU\NoAutoUpdate = 1' }
    } catch { }
    try {
        $ux = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' -ErrorAction Stop
        $pause = $null
        foreach ($k in @('PauseUpdatesExpiryTime', 'PauseQualityUpdatesEndTime', 'PauseFeatureUpdatesEndTime')) {
            $v = [string]$ux.$k
            if ($v) { $d = ConvertTo-ArsDateTime $v; if ($d -and $d -gt $now -and (-not $pause -or $d -gt $pause)) { $pause = $d } }
        }
        if ($pause) { Add-ArsFinding $r 'WARNING' "Actualizaciones en pausa hasta el $($pause.ToString('dd/MM/yyyy'))" 'Reanúdalas en Settings > Windows Update si el cliente está de acuerdo.' 'UX\Settings' }
    } catch { }

    $worst = 'PASS'
    if (@($r.findings | Where-Object { $_.status -eq 'FAIL' }).Count) { $worst = 'FAIL' } elseif (@($r.findings | Where-Object { $_.status -eq 'WARNING' }).Count) { $worst = 'WARNING' }
    $hintText = $(if ($null -ne $daysSince) { "Última actualización hace $daysSince días" } else { 'Sin datos de actualizaciones' })
    if ($null -ne $pendingCount) { $hintText += " · $pendingCount fallida(s) sin resolver" }
    if ($pr.pending) { $hintText += ' · reinicio pendiente' }
    $r.metrics.daysSinceUpdate = $daysSince
    $r.metrics.build = "$build.$($cv.UBR)"
    $r.metrics.hints = [ordered]@{ updates = [ordered]@{ status = $worst; text = $hintText } }
    $r.summary = "$($os.Caption) $dv · $hintText"
    return $r
}

# ARSNET - Inicio de Windows (Run keys, carpetas Startup, tareas al iniciar sesión, servicios de terceros) con
# firma digital, e inventario de software. Solo lectura: deshabilitar o desinstalar es manual y con el cliente.

$script:ArsRunKeys = @(
    @{ path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; source = 'Run (usuario)'; approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
    @{ path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; source = 'Run (equipo)'; approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
    @{ path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; source = 'Run (equipo, 32 bits)'; approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' }
    @{ path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce'; source = 'RunOnce (usuario)'; approved = $null }
    @{ path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce'; source = 'RunOnce (equipo)'; approved = $null }
)

# StartupApproved: el primer byte impar indica "deshabilitado" (Task Manager > Startup apps). Sin valor = habilitado.
function Get-ArsStartupApprovedState($Bytes) {
    $b = @($Bytes)
    if ($b.Count -eq 0 -or $null -eq $b[0]) { return 'enabled' }
    if (([int]$b[0] -band 1) -eq 1) { return 'disabled' }
    return 'enabled'
}

function Get-ArsRegValues([string]$Path) {
    $out = @{}
    try {
        $p = Get-ItemProperty -LiteralPath $Path -ErrorAction Stop
        foreach ($prop in $p.PSObject.Properties) { if ($prop.Name -notmatch '^PS(Path|ParentPath|ChildName|Drive|Provider)$') { $out[$prop.Name] = $prop.Value } }
    } catch { }
    return $out
}

function Get-ArsSignatureInfo([string]$Path) {
    $o = @{ status = ''; signer = '' }
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $o }
    try {
        $s = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
        $o.status = [string]$s.Status
        if ($s.SignerCertificate) {
            # CN entre comillas si contiene comas: CN="Micro-Star Int'l Co., Ltd.", O=...
            $m = [regex]::Match([string]$s.SignerCertificate.Subject, 'CN=(?:"([^"]+)"|([^,]+))')
            if ($m.Success) { $o.signer = $(if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }).Trim() }
        }
    } catch { $o.status = 'UnknownError' }
    return $o
}

# Pura: revisión de una entrada de inicio (no decide por el técnico: marca lo que conviene mirar).
function Get-ArsStartupReview($E) {
    if ($E.enabled -eq $false) { return @{ status = 'INFO'; note = 'Deshabilitado' } }
    if ($E.path -and $E.exists -eq $false) { return @{ status = 'WARNING'; note = 'El archivo no existe: entrada huérfana de un programa desinstalado.' } }
    if ($E.host -and @('wscript', 'cscript', 'mshta', 'powershell', 'pwsh', 'cmd') -contains $E.host) { return @{ status = 'WARNING'; note = "Se inicia con un intérprete de scripts ($($E.host)): revisa qué ejecuta." } }
    if ($E.path -and $E.path -match '\\(Temp|Tmp)\\') { return @{ status = 'WARNING'; note = 'Se ejecuta desde una carpeta temporal (patrón habitual de malware).' } }
    switch ([string]$E.signature) {
        'Valid' { return @{ status = 'PASS'; note = '' } }
        'NotSigned' { return @{ status = 'WARNING'; note = 'Sin firma digital: comprueba el editor, la ubicación y la reputación del archivo.' } }
        'HashMismatch' { return @{ status = 'FAIL'; note = 'La firma no coincide: el archivo se modificó después de firmarse.' } }
        'NotTrusted' { return @{ status = 'WARNING'; note = 'Firma de un emisor no confiable.' } }
        '' { return @{ status = 'INFO'; note = 'No se pudo comprobar la firma.' } }
        default { return @{ status = 'INFO'; note = "Firma: $($E.signature)" } }
    }
}

function New-ArsStartupEntry([string]$Source, [string]$Name, [string]$Command, $Enabled, [switch]$NoSignature) {
    $cp = Get-ArsCommandPath $Command
    $exists = $null
    if ($cp.Path) { $exists = [bool](Test-Path -LiteralPath $cp.Path -PathType Leaf) }
    $sig = @{ status = ''; signer = '' }
    if (-not $NoSignature -and $exists) { $sig = Get-ArsSignatureInfo $cp.Path }
    $company = ''
    if ($exists -and -not $NoSignature) { try { $company = [string](Get-Item -LiteralPath $cp.Path -ErrorAction Stop).VersionInfo.CompanyName } catch { } }
    $e = [ordered]@{ source = $Source; name = $Name; command = $Command; enabled = $Enabled; path = $cp.Path; host = $cp.Host; exists = $exists; signature = $sig.status; signer = $sig.signer; company = $company.Trim() }
    $rv = Get-ArsStartupReview $e
    $e.status = $rv.status; $e.note = $rv.note
    return $e
}

function Get-ArsStartupEntries([switch]$NoSignature) {
    $list = New-Object System.Collections.ArrayList
    foreach ($k in $script:ArsRunKeys) {
        $vals = Get-ArsRegValues $k.path
        $appr = @{}
        if ($k.approved) { $appr = Get-ArsRegValues $k.approved }
        foreach ($name in $vals.Keys) {
            $cmd = [string]$vals[$name]
            if (-not $cmd) { continue }
            $enabled = $(if ($appr.ContainsKey($name)) { (Get-ArsStartupApprovedState $appr[$name]) -eq 'enabled' } else { $true })
            [void]$list.Add((New-ArsStartupEntry $k.source $name $cmd $enabled -NoSignature:$NoSignature))
        }
    }
    # Carpetas Startup (accesos directos)
    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { }
    foreach ($f in @(@([Environment]::GetFolderPath('Startup'), 'Carpeta Startup (usuario)', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'), @([Environment]::GetFolderPath('CommonStartup'), 'Carpeta Startup (todos)', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'))) {
        if (-not $f[0] -or -not (Test-Path -LiteralPath $f[0])) { continue }
        $appr = Get-ArsRegValues $f[2]
        foreach ($item in @(Get-ChildItem -LiteralPath $f[0] -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })) {
            $cmd = $item.FullName
            if ($item.Extension -eq '.lnk' -and $shell) {
                try { $sc = $shell.CreateShortcut($item.FullName); if ($sc.TargetPath) { $cmd = '"' + $sc.TargetPath + '" ' + $sc.Arguments } } catch { }
            }
            $enabled = $(if ($appr.ContainsKey($item.Name)) { (Get-ArsStartupApprovedState $appr[$item.Name]) -eq 'enabled' } else { $true })
            [void]$list.Add((New-ArsStartupEntry $f[1] $item.BaseName $cmd.Trim() $enabled -NoSignature:$NoSignature))
        }
    }
    # Tareas programadas al iniciar sesión o al arrancar (excepto las de Windows en \Microsoft\)
    try {
        foreach ($t in @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -notlike '\Microsoft\*' })) {
            $trig = @($t.Triggers | Where-Object { $_ -and @('MSFT_TaskLogonTrigger', 'MSFT_TaskBootTrigger') -contains $_.CimClass.CimClassName })
            if (-not $trig.Count) { continue }
            $act = @($t.Actions | Select-Object -First 1)
            $cmd = $(if ($act.Count -and $act[0].Execute) { ('"' + [Environment]::ExpandEnvironmentVariables([string]$act[0].Execute).Trim('"') + '" ' + [string]$act[0].Arguments).Trim() } else { '' })
            $e = $(if ($cmd) { New-ArsStartupEntry 'Tarea programada' ($t.TaskPath + $t.TaskName) $cmd ([string]$t.State -ne 'Disabled') -NoSignature:$NoSignature } else { [ordered]@{ source = 'Tarea programada'; name = ($t.TaskPath + $t.TaskName); command = '(acción COM)'; enabled = ([string]$t.State -ne 'Disabled'); path = $null; host = $null; exists = $null; signature = ''; signer = ''; company = ''; status = 'INFO'; note = 'Acción COM: revísala en Task Scheduler.' } })
            [void]$list.Add($e)
        }
    } catch { }
    return , $list
}

# Servicios de terceros con inicio automático (excluye los firmados por Microsoft).
function Get-ArsThirdPartyServices {
    $list = New-Object System.Collections.ArrayList
    try {
        foreach ($s in @(Get-CimInstance Win32_Service -Filter "StartMode='Auto'" -ErrorAction Stop)) {
            $pn = [string]$s.PathName
            if (-not $pn -or $pn -match '\\svchost\.exe') { continue }
            $cp = Get-ArsCommandPath $pn
            $exists = $(if ($cp.Path) { [bool](Test-Path -LiteralPath $cp.Path -PathType Leaf) } else { $false })
            $sig = Get-ArsSignatureInfo $cp.Path
            if ($sig.signer -match '^Microsoft (Windows|Corporation)') { continue }
            $e = [ordered]@{ name = [string]$s.Name; display = [string]$s.DisplayName; state = [string]$s.State; path = $cp.Path; exists = $exists; signature = $sig.status; signer = $sig.signer; enabled = $true; host = $cp.Host }
            $rv = Get-ArsStartupReview $e
            $e.status = $rv.status; $e.note = $rv.note
            [void]$list.Add($e)
        }
    } catch { }
    return , $list
}

function Invoke-DiagStartup($Params, $JobDir) {
    $r = New-ArsResult
    $entries = Get-ArsStartupEntries
    $enabled = @($entries | Where-Object { $_.enabled -ne $false })
    $review = @($enabled | Where-Object { @('WARNING', 'FAIL') -contains $_.status })
    $rows = New-Object System.Collections.ArrayList
    foreach ($e in @($entries | Sort-Object @{ Expression = { $_.enabled -eq $false } }, source, name)) {
        $sig = $(if ($e.signer) { "$($e.signature) · $($e.signer)" } else { $e.signature })
        [void]$rows.Add(@($e.source, $e.name, $(if ($e.enabled -eq $false) { 'No' } else { 'Sí' }), $e.command, $sig, $e.company, $e.status, $e.note))
    }
    Add-ArsTable $r "Programas al inicio ($($enabled.Count) activos de $($entries.Count))" @('Origen', 'Nombre', 'Activo', 'Comando', 'Firma', 'Editor', 'Estado', 'Observación') $rows

    $ev = "$($enabled.Count) elementos activos (Run keys, carpetas Startup y tareas al iniciar sesión) · umbral WARNING > 15"
    if ($enabled.Count -gt 15) { Add-ArsFinding $r 'WARNING' "Muchos programas al inicio: $($enabled.Count)" 'Retrasan el arranque y consumen memoria. Deshabilita con el cliente los que no necesite (Task Manager > Startup apps). Para tareas y servicios usa Autoruns.' $ev }
    else { Add-ArsFinding $r 'PASS' "Programas al inicio: $($enabled.Count) activos" '' $ev }
    foreach ($e in $review | Select-Object -First 12) {
        Add-ArsFinding $r $e.status "Revisar: $($e.name) ($($e.source))" $e.note $e.command
    }
    if (-not $review.Count) { Add-ArsFinding $r 'PASS' 'Elementos de inicio con firma válida y archivo presente' '' 'Firma Authenticode de cada ejecutable' }

    $svc = Get-ArsThirdPartyServices
    if ($svc.Count) {
        $rows = @($svc | Sort-Object display | ForEach-Object { , @($_.display, $_.name, $_.state, $_.path, $(if ($_.signer) { "$($_.signature) · $($_.signer)" } else { $_.signature }), $_.status, $_.note) })
        Add-ArsTable $r "Servicios de terceros con inicio automático ($($svc.Count))" @('Servicio', 'Nombre', 'Estado actual', 'Ejecutable', 'Firma', 'Estado', 'Observación') $rows
        foreach ($s in @($svc | Where-Object { @('WARNING', 'FAIL') -contains $_.status }) | Select-Object -First 8) {
            Add-ArsFinding $r $s.status "Revisar servicio: $($s.display)" $s.note $s.path
        }
    }
    Add-ArsFinding $r 'INFO' 'ARSNET no deshabilita elementos de inicio' 'Hazlo a mano con el cliente: Task Manager > Startup apps para programas; Autoruns (Sysinternals) para tareas y servicios. Anota en la sesión lo que cambies.' ''

    $st = $(if ($review.Count -or $enabled.Count -gt 15) { 'WARNING' } else { 'PASS' })
    $r.metrics.enabledCount = $enabled.Count
    $r.metrics.reviewCount = $review.Count
    $r.metrics.hints = [ordered]@{ startup = [ordered]@{ status = $st; text = "$($enabled.Count) activos al inicio · $($review.Count) para revisar (firma o archivo)" } }
    $r.summary = "$($enabled.Count) activos al inicio · $($review.Count) para revisar · $($svc.Count) servicios de terceros"
    return $r
}

# ------------------------------------------------------------ Inventario de software

$script:ArsPupPattern = 'registry\s*(cleaner|fixer|repair|mechanic)|driver\s*(booster|updater|easy|support|reviver|genius)|pc\s*(optimizer|cleaner|accelerate|speed\s*up|mechanic|booster)|speed\s*up\s*my\s*pc|advanced\s*systemcare|reimage|restoro|fortect|segurazo|bytefence|webcompanion|web\s*companion|mypc\s*backup|reg\s*clean|wise\s*registry|outbyte|systweak|pc\s*app\s*store|wave\s*browser|onelaunch|shift\s*browser'
$script:ArsRemotePattern = 'anydesk|teamviewer|rustdesk|ultraviewer|ultravnc|tightvnc|realvnc|vnc\s*(server|viewer)|screenconnect|connectwise\s*control|splashtop|logmein|gotoassist|remote\s*utilities|supremo|dwservice|chrome\s*remote\s*desktop|zoho\s*assist|ammyy|aeroadmin|atera|action1|netsupport'
$script:ArsEolPattern = 'adobe\s*flash\s*player|microsoft\s*silverlight|quicktime|java\(tm\)\s*6|java\s*6\s*update|java\s*7\s*update|adobe\s*reader\s*(x|xi|9)\b|microsoft\s*office\s*(2007|2010|2013)\b|office\s*(2007|2010|2013)\b'

# Pura: clasificación de un programa instalado.
function Get-ArsSoftwareFlags([string]$Name, [string]$Publisher) {
    $t = "$Name $Publisher"
    $flags = New-Object System.Collections.ArrayList
    if ($t -match $script:ArsPupPattern) { [void]$flags.Add('pup') }
    if ($t -match $script:ArsRemotePattern) { [void]$flags.Add('remote') }
    if ($Name -match $script:ArsEolPattern) { [void]$flags.Add('eol') }
    return , $flags
}

function Get-ArsInstalledSoftware {
    $list = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($src in @(
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'Equipo', '64 bits'),
            @('HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'Equipo', '32 bits'),
            @('HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'Usuario', ''))) {
        if (-not (Test-Path -LiteralPath $src[0])) { continue }
        foreach ($k in @(Get-ChildItem -LiteralPath $src[0] -ErrorAction SilentlyContinue)) {
            $p = $null
            try { $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction Stop } catch { continue }
            $name = [string]$p.DisplayName
            if (-not $name) { continue }
            if ([int]('0' + [string]$p.SystemComponent) -eq 1) { continue }
            if ($p.ParentKeyName -or @('Update', 'Hotfix', 'Security Update') -contains [string]$p.ReleaseType) { continue }
            $ver = [string]$p.DisplayVersion
            $key = "$name|$ver"
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            $date = $null
            $raw = [string]$p.InstallDate
            if ($raw -match '^\d{8}$') { try { $date = [datetime]::ParseExact($raw, 'yyyyMMdd', $null) } catch { } }
            $sizeMB = $null
            if ($p.EstimatedSize) { try { $sizeMB = [Math]::Round([double]$p.EstimatedSize / 1024, 1) } catch { } }
            [void]$list.Add([ordered]@{ name = $name.Trim(); version = $ver; publisher = ([string]$p.Publisher).Trim(); date = $date; sizeMB = $sizeMB; scope = $src[1]; arch = $src[2] })
        }
    }
    return , $list
}

function ConvertTo-ArsCsvField($Value) {
    $s = [string]$Value
    if ($s -match '[";,\r\n]') { return '"' + $s.Replace('"', '""') + '"' }
    return $s
}

function Invoke-DiagSoftware($Params, $JobDir) {
    $r = New-ArsResult
    $apps = @((Get-ArsInstalledSoftware) | Sort-Object { $_.name })
    $now = Get-Date
    $pup = New-Object System.Collections.ArrayList; $remote = New-Object System.Collections.ArrayList; $eol = New-Object System.Collections.ArrayList
    foreach ($a in $apps) {
        $f = Get-ArsSoftwareFlags $a.name $a.publisher
        if ($f -contains 'pup') { [void]$pup.Add($a) }
        if ($f -contains 'remote') { [void]$remote.Add($a) }
        if ($f -contains 'eol') { [void]$eol.Add($a) }
    }
    Add-ArsFinding $r 'INFO' "$($apps.Count) programas instalados" 'Lista completa abajo y en CSV (Archivos generados). Las apps de Microsoft Store no se incluyen.' 'Claves Uninstall de HKLM (64 y 32 bits) y HKCU'
    if ($pup.Count) { Add-ArsFinding $r 'WARNING' "Posible software de 'optimización' o no deseado: $($pup.Count)" 'Suelen prometer mejoras de rendimiento y a menudo añaden publicidad, servicios o cambios no deseados. ARSNET no los desinstala: decide con el cliente.' (($pup | ForEach-Object { $_.name }) -join ' · ') }
    if ($remote.Count) { Add-ArsFinding $r 'INFO' "Software de acceso remoto instalado: $($remote.Count)" 'Confirma con el cliente que lo reconoce y lo usa: las estafas de "soporte técnico" instalan este tipo de programas.' (($remote | ForEach-Object { $_.name }) -join ' · ') }
    if ($eol.Count) { Add-ArsFinding $r 'WARNING' "Software sin soporte del fabricante: $($eol.Count)" 'Ya no recibe parches de seguridad. Desinstálalo si no se usa, o actualízalo a una versión con soporte (con el cliente).' (($eol | ForEach-Object { $_.name }) -join ' · ') }
    $recent = @($apps | Where-Object { $_.date -and ($now - $_.date).TotalDays -le 14 } | Sort-Object { $_.date } -Descending)
    if ($recent.Count) {
        Add-ArsFinding $r 'INFO' "$($recent.Count) programa(s) instalados en los últimos 14 días" 'Útil si el problema empezó hace poco: pregunta al cliente si los reconoce.' (($recent | Select-Object -First 8 | ForEach-Object { "$($_.name) ($($_.date.ToString('dd/MM/yyyy')))" }) -join ' · ')
    }

    $rows = New-Object System.Collections.ArrayList
    foreach ($a in $apps) {
        $f = Get-ArsSoftwareFlags $a.name $a.publisher
        $note = @()
        if ($f -contains 'pup') { $note += 'Revisar (optimizador/PUP)' }
        if ($f -contains 'remote') { $note += 'Acceso remoto' }
        if ($f -contains 'eol') { $note += 'Sin soporte' }
        [void]$rows.Add(@($a.name, $a.version, $a.publisher, $(if ($a.date) { $a.date.ToString('dd/MM/yyyy') } else { '' }), $(if ($null -ne $a.sizeMB) { $a.sizeMB } else { '' }), "$($a.scope) $($a.arch)".Trim(), ($note -join ', ')))
    }
    Add-ArsTable $r "Programas instalados ($($apps.Count))" @('Nombre', 'Versión', 'Editor', 'Instalado', 'Tamaño (MB)', 'Ámbito', 'Nota') $rows

    # CSV para el técnico (UTF-8 con BOM para Excel; separador de lista de la configuración regional)
    $sep = [Globalization.CultureInfo]::CurrentCulture.TextInfo.ListSeparator
    if (-not $sep) { $sep = ';' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine((@('Nombre', 'Versión', 'Editor', 'Instalado', 'Tamaño (MB)', 'Ámbito') -join $sep))
    foreach ($a in $apps) {
        [void]$sb.AppendLine((@((ConvertTo-ArsCsvField $a.name), (ConvertTo-ArsCsvField $a.version), (ConvertTo-ArsCsvField $a.publisher), $(if ($a.date) { $a.date.ToString('yyyy-MM-dd') } else { '' }), [string]$a.sizeMB, (ConvertTo-ArsCsvField "$($a.scope) $($a.arch)".Trim())) -join $sep))
    }
    $csv = Join-Path $JobDir 'software.csv'
    [IO.File]::WriteAllText($csv, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
    Add-ArsFile $r 'Inventario de software (CSV)' "jobs/$(Split-Path -Leaf $JobDir)/software.csv"

    $r.metrics.count = $apps.Count
    $r.summary = "$($apps.Count) programas · $($pup.Count) para revisar · $($remote.Count) de acceso remoto · $($eol.Count) sin soporte"
    return $r
}

# ARSNET - Repair Center: pre-check y Restore Points (se ejecutan en el worker).
# DISM, SFC y CHKDSK son acciones 'exe' interpretadas por lib\Parsers.ps1.

$script:ArsRpTypes = @{ 0 = 'Application install'; 1 = 'Application uninstall'; 10 = 'Device driver install'; 12 = 'Modify settings'; 13 = 'Cancelled operation' }

# Estado de System Protection en el disco del sistema. Leer SPP\Clients requiere administrador.
function Get-ArsSystemProtectionState {
    $out = [ordered]@{ known = $false; enabled = $null; drives = @(); policyDisabled = $false; error = $null }
    try {
        $pol = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore' -ErrorAction Stop
        if ($pol.DisableSR -eq 1) { $out.policyDisabled = $true }
    } catch { }
    try {
        $k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SPP\Clients' -ErrorAction Stop
        $val = $k.'{09F7EDC5-294E-4180-AF6A-FB0E6A0E9513}'
        $drives = @(@($val) | ForEach-Object { if ([string]$_ -match '\(([A-Za-z])%3A\)') { $Matches[1].ToUpperInvariant() } })
        $out.known = $true
        $out.drives = $drives
        $out.enabled = ($drives -contains $env:SystemDrive.Substring(0, 1).ToUpperInvariant())
    } catch [System.Security.SecurityException] {
        $out.error = 'requires-admin'
    } catch [System.UnauthorizedAccessException] {
        $out.error = 'requires-admin'
    } catch [System.Management.Automation.ItemNotFoundException] {
        $out.known = $true; $out.enabled = $false
    } catch {
        $out.error = $_.Exception.Message
    }
    return $out
}

function Get-ArsRestorePoints {
    $list = @(Get-ComputerRestorePoint -ErrorAction Stop)
    $out = foreach ($p in $list) {
        $created = $null
        try { $created = $p.ConvertToDateTime($p.CreationTime) } catch { }
        [pscustomobject]@{ seq = [int]$p.SequenceNumber; description = [string]$p.Description; type = [int]$p.RestorePointType; created = $created }
    }
    return @($out | Sort-Object seq -Descending)
}

function Add-ArsRestorePointTable($R, $Points) {
    $rows = New-Object System.Collections.ArrayList
    foreach ($p in @($Points | Select-Object -First 10)) {
        $type = $script:ArsRpTypes[$p.type]; if (-not $type) { $type = [string]$p.type }
        [void]$rows.Add(@($p.seq, (ConvertTo-ArsIso $p.created), $p.description, $type))
    }
    Add-ArsTable $R 'Restore Points (más recientes primero)' @('#', 'Creado', 'Descripción', 'Tipo') $rows
}

function Invoke-DiagRepairPrecheck($Params, $JobDir) {
    $r = New-ArsResult
    # Privilegios
    if ($script:ArsIsAdmin) { Add-ArsFinding $r 'PASS' 'ARSNET se ejecuta como administrador' 'DISM, SFC, CHKDSK y Restore Point están disponibles.' '' }
    else { Add-ArsFinding $r 'REQUIRES_ADMIN' 'Sin privilegios de administrador' 'DISM, SFC, CHKDSK y los Restore Points requieren reiniciar ARSNET como administrador.' '' }

    # Reinicio pendiente
    $pr = Get-ArsPendingReboot
    if ($pr.pending) { Add-ArsFinding $r 'WARNING' 'Reinicio pendiente' 'Reinicia antes de DISM y SFC: con un reinicio pendiente pueden fallar o no aplicar las reparaciones. La sesión se conserva al volver a abrir ARSNET.' ('Origen: ' + ($pr.reasons -join ', ')) }
    else { Add-ArsFinding $r 'PASS' 'Sin reinicio pendiente' '' '' }

    # Espacio libre
    $ld = $null
    try { $ld = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'" -ErrorAction Stop } catch { }
    $freeGB = $null
    if ($ld) {
        $freeGB = Format-ArsGB $ld.FreeSpace
        $ev = "$($env:SystemDrive) libre: $freeGB GB"
        if ($freeGB -lt 5) { Add-ArsFinding $r 'FAIL' 'Espacio insuficiente para reparar' 'DISM RestoreHealth necesita espacio para descargar y preparar archivos. Libera espacio antes de continuar.' "$ev · umbral FAIL: < 5 GB" }
        elseif ($freeGB -lt 10) { Add-ArsFinding $r 'WARNING' 'Poco espacio libre para reparar' 'Conviene liberar espacio antes de DISM RestoreHealth.' "$ev · umbral WARNING: < 10 GB" }
        else { Add-ArsFinding $r 'PASS' 'Espacio libre suficiente para reparar' '' "$ev · umbral PASS: ≥ 10 GB" }
    }

    # Alimentación
    $onBattery = $false
    try {
        $bats = @(Get-CimInstance Win32_Battery -ErrorAction Stop)
        if ($bats.Count) {
            $discharging = @($bats | Where-Object { $_.BatteryStatus -eq 1 })
            $pct = ($bats | Select-Object -First 1).EstimatedChargeRemaining
            if ($discharging.Count) {
                $onBattery = $true
                Add-ArsFinding $r 'WARNING' "El portátil funciona con batería ($pct %)" 'Conecta el cargador: si DISM o SFC se interrumpen por falta de batería, la reparación puede quedar a medias.' "Win32_Battery.BatteryStatus = 1 (descargando)"
            } else {
                Add-ArsFinding $r 'PASS' 'Conectado a la corriente' '' "Batería $pct %"
            }
        }
    } catch { }

    # Servicios necesarios (solo lectura: ARSNET no cambia servicios)
    try {
        $ti = Get-CimInstance Win32_Service -Filter "Name='TrustedInstaller'" -ErrorAction Stop
        if ($ti.StartMode -eq 'Disabled') { Add-ArsFinding $r 'FAIL' 'Windows Modules Installer deshabilitado' 'SFC y DISM lo necesitan. Restablece su inicio a Manual en Services antes de reparar.' "TrustedInstaller: StartMode=$($ti.StartMode), State=$($ti.State)" }
        else { Add-ArsFinding $r 'PASS' 'Windows Modules Installer disponible' '' "TrustedInstaller: StartMode=$($ti.StartMode), State=$($ti.State)" }
    } catch { }
    try {
        $wu = Get-CimInstance Win32_Service -Filter "Name='wuauserv'" -ErrorAction Stop
        if ($wu.StartMode -eq 'Disabled') { Add-ArsFinding $r 'WARNING' 'Windows Update deshabilitado' 'DISM RestoreHealth no podrá descargar archivos de reparación; necesitarás un origen /Source (ISO de la misma build). ARSNET no cambia servicios.' "wuauserv: StartMode=$($wu.StartMode)" }
        else { Add-ArsFinding $r 'PASS' 'Servicio Windows Update disponible' '' "wuauserv: StartMode=$($wu.StartMode), State=$($wu.State)" }
    } catch { }

    # Directivas que afectan a RestoreHealth
    $pol = @()
    try {
        $sv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Servicing' -ErrorAction Stop
        if ($sv.LocalSourcePath) { $pol += "LocalSourcePath=$($sv.LocalSourcePath)" }
        if ($null -ne $sv.RepairContentServerSource) { $pol += "RepairContentServerSource=$($sv.RepairContentServerSource)" }
    } catch { }
    try {
        $wsus = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' -ErrorAction Stop
        if ($wsus.WUServer) { $pol += "WSUS=$($wsus.WUServer)" }
    } catch { }
    if ($pol.Count) { Add-ArsFinding $r 'INFO' 'Directivas de reparación o WSUS configuradas' 'En equipos gestionados, RestoreHealth puede fallar con 0x800f081f si la directiva no permite Windows Update como origen.' ($pol -join ' · ') }

    # System Protection
    $sp = Get-ArsSystemProtectionState
    if ($sp.policyDisabled) { Add-ArsFinding $r 'FAIL' 'System Restore deshabilitado por directiva (GPO)' 'No se pueden crear Restore Points. Consulta con el administrador de TI.' 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore\DisableSR = 1' }
    elseif ($sp.error -eq 'requires-admin') { Add-ArsFinding $r 'REQUIRES_ADMIN' 'Estado de System Protection' 'Leerlo requiere administrador.' '' }
    elseif ($sp.enabled) { Add-ArsFinding $r 'PASS' "System Protection activo en $($env:SystemDrive)" '' ('Unidades protegidas: ' + ($sp.drives -join ', ')) }
    elseif ($sp.known) { Add-ArsFinding $r 'WARNING' "System Protection desactivado en $($env:SystemDrive)" 'Sin System Protection no se pueden crear Restore Points. Actívalo en System Protection (Configure → Turn on system protection) si el cliente lo autoriza.' ('Unidades protegidas: ' + $(if ($sp.drives.Count) { $sp.drives -join ', ' } else { 'ninguna' })) }

    if ($script:ArsIsAdmin) {
        try {
            $pts = @(Get-ArsRestorePoints)
            if ($pts.Count) { Add-ArsFinding $r 'INFO' 'Último Restore Point' $pts[0].description ("#$($pts[0].seq) · $(ConvertTo-ArsIso $pts[0].created)") }
            else { Add-ArsFinding $r 'INFO' 'No hay Restore Points' 'Crea uno en el paso 1 antes de reparar.' '' }
        } catch { }
    }
    $r.metrics = [ordered]@{ pendingReboot = $pr.pending; freeGB = $freeGB; onBattery = $onBattery; systemProtection = $sp.enabled }
    # Estado global: un pre-check sin elevación nunca se presenta como "listo para reparar".
    $sts = @($r.findings | ForEach-Object { $_.status })
    if ($sts -contains 'FAIL') { $r.status = 'FAIL'; $r.summary = 'Hay condiciones que impiden reparar con seguridad. Resuélvelas antes de continuar.' }
    elseif ($sts -contains 'WARNING') { $r.status = 'WARNING'; $r.summary = 'Se puede reparar, pero revisa las advertencias antes de empezar.' }
    elseif (-not $script:ArsIsAdmin) { $r.status = 'REQUIRES_ADMIN'; $r.summary = 'Condiciones correctas, pero hay que reiniciar ARSNET como administrador para reparar.' }
    else { $r.status = 'PASS'; $r.summary = 'Listo para reparar.' }
    return $r
}

function Invoke-DiagRestorePointList($Params, $JobDir) {
    $r = New-ArsResult
    $sp = Get-ArsSystemProtectionState
    if ($sp.enabled) { Add-ArsFinding $r 'PASS' "System Protection activo en $($env:SystemDrive)" '' ('Unidades protegidas: ' + ($sp.drives -join ', ')) }
    elseif ($sp.known) { Add-ArsFinding $r 'WARNING' "System Protection desactivado en $($env:SystemDrive)" 'Actívalo en System Protection si el cliente lo autoriza.' '' }
    try {
        $pts = @(Get-ArsRestorePoints)
    } catch {
        Add-ArsFinding $r 'FAIL' 'No se pudieron leer los Restore Points' $_.Exception.Message ''
        return $r
    }
    if ($pts.Count -eq 0) {
        Add-ArsFinding $r 'WARNING' 'No hay Restore Points' 'Crea uno antes de reparar o modificar el sistema.' ''
    } else {
        $age = $null
        if ($pts[0].created) { $age = [Math]::Round(((Get-Date) - $pts[0].created).TotalDays, 1) }
        Add-ArsFinding $r 'INFO' "$($pts.Count) Restore Point(s); el más reciente tiene $age días" $pts[0].description ("#$($pts[0].seq) · $(ConvertTo-ArsIso $pts[0].created)")
        Add-ArsRestorePointTable $r $pts
    }
    return $r
}

function Invoke-DiagRestorePointCreate($Params, $JobDir) {
    $r = New-ArsResult
    $sp = Get-ArsSystemProtectionState
    if ($sp.policyDisabled) {
        Add-ArsFinding $r 'FAIL' 'System Restore deshabilitado por directiva (GPO)' 'No se puede crear el Restore Point. Consulta con el administrador de TI.' ''
        return $r
    }
    $before = @()
    try { $before = @(Get-ArsRestorePoints) } catch { }
    $maxSeq = $null
    if ($before.Count) { $maxSeq = ($before | Measure-Object seq -Maximum).Maximum }
    $desc = 'ARSNET Before Maintenance'
    if ($script:ArsJobInput -and $script:ArsJobInput.sessionId) { $desc += ' ' + $script:ArsJobInput.sessionId }
    Write-ArsProgress "[ARSNET] Creando Restore Point: $desc"
    $warn = $null; $err = $null
    try {
        Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS -WarningVariable warn -WarningAction SilentlyContinue -ErrorAction Stop
    } catch { $err = $_.Exception.Message }
    $after = @()
    try { $after = @(Get-ArsRestorePoints) } catch { }
    $new = @($after | Where-Object { $null -eq $maxSeq -or $_.seq -gt $maxSeq })
    $warnText = (@($warn) | ForEach-Object { [string]$_ }) -join ' '
    if ($warnText) { Write-ArsProgress "[ARSNET] Aviso de Windows: $warnText" }
    if ($err) { Write-ArsProgress "[ARSNET] Error: $err" }

    if ($new.Count -gt 0) {
        $p = $new[0]
        Add-ArsFinding $r 'PASS' 'Restore Point creado y verificado' 'El punto aparece en la lista de System Restore.' "#$($p.seq) · $(ConvertTo-ArsIso $p.created) · $($p.description)"
    } elseif ($after.Count -gt 0 -and $after[0].created -and ((Get-Date) - $after[0].created).TotalHours -lt 24) {
        $p = $after[0]
        Add-ArsFinding $r 'WARNING' 'Windows no creó un Restore Point nuevo' 'Ya existe uno de las últimas 24 h y Windows limita la creación a uno por día. Puedes usar ese punto como respaldo del sistema; ARSNET no cambia esa configuración.' ("Punto existente: #$($p.seq) · $(ConvertTo-ArsIso $p.created) · $($p.description)" + $(if ($warnText) { " · $warnText" } else { '' }))
    } elseif ($err) {
        if ($sp.known -and -not $sp.enabled) {
            Add-ArsFinding $r 'FAIL' "System Protection desactivado en $($env:SystemDrive)" 'Actívalo en System Protection (Configure → Turn on system protection) con autorización del cliente y vuelve a intentarlo.' $err
        } else {
            Add-ArsFinding $r 'FAIL' 'No se pudo crear el Restore Point' 'Comprueba que System Protection esté activo y que el servicio Volume Shadow Copy no esté deshabilitado.' $err
        }
    } else {
        Add-ArsFinding $r 'NOT_INTERPRETED' 'No se pudo verificar el Restore Point' 'Windows no informó error pero el punto no aparece en la lista. Revisa System Protection.' $warnText
        $r.status = 'NOT_INTERPRETED'
    }
    if ($after.Count) { Add-ArsRestorePointTable $r $after }
    Add-ArsFinding $r 'INFO' 'Un Restore Point no sustituye un backup' 'Protege la configuración del sistema, no los archivos del cliente.' ''
    return $r
}

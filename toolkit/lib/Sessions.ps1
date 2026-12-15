# ARSNET - sesiones de mantenimiento: ficha del equipo, autorización del cliente, Before/After,
# checklists y registro de acciones. Se cargan después de Api.ps1 (registran rutas en $script:ArsRoutes).
#
# Datos:  data\equipos\<EquipoId>\equipo.json
#         data\equipos\<EquipoId>\<SesionId>\session.json   (+ reporte HTML/PDF)
#         data\current-session.json                          (sesión abierta: sobrevive a reinicios y a la elevación)

$script:ArsSessionIdPattern = '^S\d{8}-\d{6}-[0-9a-f]{4}$'
$script:ArsEquipoIdPattern = '^[A-Za-z0-9][A-Za-z0-9_-]{1,39}$'

$script:ArsProfiles = [ordered]@{
    quick      = [ordered]@{ label = 'Quick Check'; duration = '5–10 min'; lists = @('quick', 'final')
        steps = @('snapshot:before', 'action:diag_security', 'action:diag_update', 'action:diag_events', 'list:quick', 'snapshot:after', 'list:final', 'report') }
    basic      = [ordered]@{ label = 'Basic Maintenance'; duration = '15–30 min'; lists = @('quick', 'maintenance', 'final')
        steps = @('snapshot:before', 'action:diag_security', 'action:diag_update', 'action:diag_events', 'action:diag_startup', 'action:cleanup_scan', 'action:cleanup_run?', 'list:quick', 'list:maintenance', 'snapshot:after', 'list:final', 'report') }
    full       = [ordered]@{ label = 'Full Maintenance'; duration = '45–90 min'; lists = @('quick', 'maintenance', 'physical', 'final')
        steps = @('snapshot:before', 'action:diag_events', 'action:diag_bsod', 'action:diag_security', 'action:diag_update', 'action:diag_network', 'action:diag_hardware', 'action:diag_battery', 'action:diag_startup', 'action:diag_software',
            'action:cleanup_scan', 'action:cleanup_run?', 'action:repair_precheck', 'action:restore_point_create', 'action:dism_checkhealth', 'action:sfc_scannow', 'list:quick', 'list:maintenance', 'list:physical', 'snapshot:after', 'list:final', 'report') }
    advanced   = [ordered]@{ label = 'Advanced Troubleshooting'; duration = 'variable'; lists = @('quick', 'maintenance', 'final')
        steps = @('snapshot:before', 'action:diag_events', 'action:diag_bsod', 'action:diag_hardware', 'action:diag_network', 'action:diag_startup', 'action:diag_slowpc', 'action:diag_temps?',
            'action:repair_precheck', 'action:restore_point_create?', 'action:dism_scanhealth?', 'action:dism_restorehealth?', 'action:sfc_scannow?', 'list:quick', 'list:maintenance', 'snapshot:after', 'list:final', 'report') }
    preventive = [ordered]@{ label = 'Preventive Maintenance'; duration = '30–60 min'; lists = @('quick', 'maintenance', 'physical', 'final')
        steps = @('snapshot:before', 'action:diag_security', 'action:diag_update', 'action:diag_hardware', 'action:diag_battery', 'action:diag_startup', 'action:cleanup_scan', 'action:cleanup_run?', 'action:restore_point_create?',
            'list:quick', 'list:maintenance', 'list:physical', 'snapshot:after', 'list:final', 'report') }
}
# Pasos del perfil: 'snapshot:before|after', 'action:<id de la allowlist>', 'list:<checklist>' o 'report'.
# Con '?' al final, el paso es opcional (no cuenta para completar el perfil).

$script:ArsChecklistStates = @('pending', 'done', 'issue', 'na')
$script:ArsSessionKeyMetrics = @('days', 'systemErrors', 'applicationErrors', 'bsodCount', 'daysSinceUpdate', 'enabledCount', 'eligibleBytes', 'freedBytes', 'freedFiles', 'freeDeltaBytes', 'perCategory', 'maxCPU', 'maxGPU', 'maxDisco')

# hint: evidencia automática que ARSNET muestra junto al ítem (el técnico decide el estado).
# action: herramienta de la allowlist que se puede abrir desde el ítem.
# diag: diagnóstico de la Fase 3 que se puede lanzar desde el ítem (su resultado alimenta el hint).
$script:ArsChecklists = [ordered]@{
    quick       = [ordered]@{
        title = 'Quick Verification'; description = 'Primera revisión del equipo (5–10 minutos).'
        items = @(
            [ordered]@{ id = 'q_taskmgr'; text = 'Revisar CPU, RAM y Disk en Task Manager'; action = 'open_taskmgr' }
            [ordered]@{ id = 'q_space'; text = 'Verificar el espacio libre del disco del sistema'; action = 'open_storage'; hint = 'space' }
            [ordered]@{ id = 'q_wu'; text = 'Revisar Windows Update y reinicios pendientes'; action = 'open_windowsupdate'; hint = 'reboot'; diag = 'diag_update' }
            [ordered]@{ id = 'q_av'; text = 'Verificar antivirus y Windows Security'; action = 'open_windows_security'; hint = 'antivirus'; diag = 'diag_security' }
            [ordered]@{ id = 'q_startup'; text = 'Revisar Startup Apps'; action = 'open_startupapps'; hint = 'startup'; diag = 'diag_startup' }
            [ordered]@{ id = 'q_smart'; text = 'Comprobar el estado SMART del disco'; hint = 'disks'; diag = 'diag_hardware' }
            [ordered]@{ id = 'q_temps'; text = 'Revisar temperaturas y ventiladores' }
            [ordered]@{ id = 'q_reliability'; text = 'Abrir Reliability Monitor'; action = 'open_reliability'; hint = 'reliability' }
            [ordered]@{ id = 'q_network'; text = 'Verificar la conectividad de red e Internet'; action = 'open_netconnections'; hint = 'network'; diag = 'diag_network' }
            [ordered]@{ id = 'q_events'; text = 'Revisar errores recientes en Event Viewer'; action = 'open_eventvwr'; hint = 'events'; diag = 'diag_events' }
        )
    }
    maintenance = [ordered]@{
        title = 'Maintenance Center'; description = 'Limpieza, procesos, inicio y reparación. Nada se borra sin revisarlo antes con el cliente.'
        items = @(
            [ordered]@{ id = 'm_backup'; text = 'Comprobar que existe un backup reciente de los datos del cliente'; note = 'Un Restore Point no sustituye un backup de archivos.' }
            [ordered]@{ id = 'm_restorepoint'; text = 'Crear un Restore Point antes de cambios (Repair Center, paso 1)' }
            [ordered]@{ id = 'm_storage'; text = 'Revisar Storage y Temporary Files antes de eliminarlos'; action = 'open_storage' }
            [ordered]@{ id = 'm_safecleanup'; text = 'Safe Cleanup: analizar y limpiar temporales con más de 24 h (categorías autorizadas)'; hint = 'cleanup'; diag = 'cleanup_scan' }
            [ordered]@{ id = 'm_cleanmgr'; text = 'Ejecutar Disk Cleanup revisando cada categoría'; action = 'open_cleanmgr' }
            [ordered]@{ id = 'm_storagesense'; text = 'Configurar Storage Sense'; action = 'open_storage' }
            [ordered]@{ id = 'm_apps'; text = 'Desinstalar aplicaciones no utilizadas (con autorización del cliente)'; action = 'open_appsfeatures' }
            [ordered]@{ id = 'm_userfolders'; text = 'Revisar Downloads, Desktop y Recycle Bin junto al cliente (no borrar sin permiso)' }
            [ordered]@{ id = 'm_browser'; text = 'Limpiar cachés desde la configuración del navegador' }
            [ordered]@{ id = 'm_processes'; text = 'Ordenar procesos por Memory y CPU y validar los de alto consumo'; action = 'open_taskmgr' }
            [ordered]@{ id = 'm_startup'; text = 'Deshabilitar solo aplicaciones de inicio no esenciales'; action = 'open_startupapps'; hint = 'startup' }
            [ordered]@{ id = 'm_services'; text = 'Revisar servicios de terceros con criterio (no deshabilitar servicios de Windows)'; action = 'open_services' }
            [ordered]@{ id = 'm_dismsfc'; text = 'Reparar Windows con DISM y SFC si corresponde (Repair Center)'; hint = 'repairs' }
            [ordered]@{ id = 'm_updates'; text = 'Instalar las actualizaciones de seguridad pendientes'; action = 'open_windowsupdate'; hint = 'updates'; diag = 'diag_update' }
            [ordered]@{ id = 'm_drivers'; text = 'Revisar Device Manager: dispositivos con advertencia'; action = 'open_devmgmt'; hint = 'devices'; diag = 'diag_hardware' }
        )
    }
    physical    = [ordered]@{
        title = 'Physical Cleaning'; description = 'Limpieza física del equipo.'
        notice = 'Precauciones: respeta la garantía y el procedimiento de apertura del fabricante · no apliques líquidos directamente · sujeta los ventiladores para que no giren con el aire comprimido · usa protección ESD al manipular componentes · no toques placas con las manos húmedas.'
        items = @(
            [ordered]@{ id = 'p_off'; text = 'Apagar el equipo' }
            [ordered]@{ id = 'p_unplug'; text = 'Desconectar la alimentación y los periféricos' }
            [ordered]@{ id = 'p_battery'; text = 'En portátiles, seguir las instrucciones del fabricante para la batería' }
            [ordered]@{ id = 'p_fans'; text = 'Limpiar ventiladores y rejillas con aire comprimido apropiado' }
            [ordered]@{ id = 'p_heatsink'; text = 'Retirar el polvo de disipadores y filtros' }
            [ordered]@{ id = 'p_surfaces'; text = 'Limpiar teclado, pantalla y carcasa con productos adecuados' }
            [ordered]@{ id = 'p_cables'; text = 'Revisar cables, conectores y ventiladores' }
            [ordered]@{ id = 'p_temps'; text = 'Encender y comprobar temperaturas' }
        )
    }
    final       = [ordered]@{
        title = 'Final Verification'; description = 'Verificación antes de entregar el equipo. Separa lo comprobado de lo no ejecutado.'
        items = @(
            [ordered]@{ id = 'f_boot'; text = 'Windows inicia correctamente' }
            [ordered]@{ id = 'f_events'; text = 'No hay errores críticos nuevos en Event Viewer'; action = 'open_eventvwr'; hint = 'events'; diag = 'diag_events' }
            [ordered]@{ id = 'f_cpuram'; text = 'CPU y RAM razonables en reposo'; action = 'open_taskmgr'; hint = 'cpuram' }
            [ordered]@{ id = 'f_space'; text = 'Almacenamiento con espacio suficiente'; hint = 'space' }
            [ordered]@{ id = 'f_dismsfc'; text = 'DISM/SFC sin problemas pendientes'; hint = 'repairs' }
            [ordered]@{ id = 'f_security'; text = 'Windows Security / antivirus activo'; action = 'open_windows_security'; hint = 'antivirus' }
            [ordered]@{ id = 'f_drivers'; text = 'Drivers y dispositivos correctos'; action = 'open_devmgmt'; hint = 'devices'; diag = 'diag_hardware' }
            [ordered]@{ id = 'f_temps'; text = 'Temperaturas dentro de los límites del fabricante' }
            [ordered]@{ id = 'f_network'; text = 'Internet y red funcionan'; hint = 'network'; diag = 'diag_network' }
            [ordered]@{ id = 'f_apps'; text = 'Las aplicaciones principales del cliente abren' }
        )
    }
    registry    = [ordered]@{
        title = 'Registry Maintenance'; description = 'Procedimiento para un cambio manual e investigado en el registro. No forma parte de ningún perfil: úsala solo si hace falta.'
        notice = 'ARSNET no limpia ni modifica el registro. Los "registry cleaners" no mejoran el rendimiento y pueden dejar Windows o programas inservibles. Modifica el registro solo con una causa identificada y una solución documentada por Microsoft o por el fabricante.'
        items = @(
            [ordered]@{ id = 'r_reason'; text = 'Documentar el síntoma, la clave afectada y la fuente de la solución (Microsoft o fabricante)' }
            [ordered]@{ id = 'r_alternative'; text = 'Descartar una alternativa sin registro (Settings, desinstalador del programa, Startup Apps, Autoruns)' }
            [ordered]@{ id = 'r_backup'; text = 'Comprobar que existe un backup de los datos del cliente' }
            [ordered]@{ id = 'r_restorepoint'; text = 'Crear un Restore Point antes del cambio (Repair Center, paso 1)' }
            [ordered]@{ id = 'r_export'; text = 'Exportar la clave antes de tocarla (File > Export > Selected branch) y guardar el .reg con la sesión'; action = 'open_regedit' }
            [ordered]@{ id = 'r_change'; text = 'Hacer un solo cambio y anotar clave, valor anterior y valor nuevo'; action = 'open_regedit' }
            [ordered]@{ id = 'r_verify'; text = 'Reiniciar o cerrar sesión si hace falta y verificar que el síntoma se resolvió' }
            [ordered]@{ id = 'r_rollback'; text = 'Si empeora, revertir: importar el .reg exportado o volver al Restore Point' }
        )
    }
}

# ------------------------------------------------------------ Almacenamiento

function Initialize-ArsSessions([string]$DataDir) {
    $script:ArsEquiposDir = Join-Path $DataDir 'equipos'
    $script:ArsCurrentSessionFile = Join-Path $DataDir 'current-session.json'
    if (-not (Test-Path -LiteralPath $script:ArsEquiposDir)) { New-Item -ItemType Directory -Path $script:ArsEquiposDir -Force | Out-Null }
    $script:ArsCurrentSessionId = $null
    $script:ArsCurrentSessionInfo = $null
    $script:ArsMachineSuggestion = $null
    try {
        $p = Read-ArsJsonFile $script:ArsCurrentSessionFile
        if ($p -and ([string]$p.id) -match $script:ArsSessionIdPattern) {
            $s = Read-ArsSession ([string]$p.id)
            if ($s -and $s.state -eq 'OPEN') {
                Set-ArsCurrentSession $s
                Write-ArsLog 'INFO' "Sesión $($s.id) ($($s.equipoId)) reanudada."
            } else {
                Remove-Item -LiteralPath $script:ArsCurrentSessionFile -Force -ErrorAction SilentlyContinue
            }
        }
    } catch {
        Write-ArsLog 'ERROR' "No se pudo reanudar la sesión: $($_.Exception.Message)"
    }
}

function Get-ArsSessionDir([string]$EquipoId, [string]$SessionId) {
    return (Join-Path (Join-Path $script:ArsEquiposDir $EquipoId) $SessionId)
}

function Get-ArsSessionRel($S, [string]$File) {
    return ('equipos/{0}/{1}/{2}' -f $S.equipoId, $S.id, $File)
}

function Find-ArsSessionDir([string]$SessionId) {
    if ($SessionId -notmatch $script:ArsSessionIdPattern) { return $null }
    foreach ($eq in @(Get-ChildItem -LiteralPath $script:ArsEquiposDir -Directory -ErrorAction SilentlyContinue)) {
        $d = Join-Path $eq.FullName $SessionId
        if (Test-Path -LiteralPath (Join-Path $d 'session.json')) { return $d }
    }
    return $null
}

function Read-ArsSession([string]$SessionId) {
    $d = Find-ArsSessionDir $SessionId
    if (-not $d) { return $null }
    return (Read-ArsJsonFile (Join-Path $d 'session.json'))
}

function Set-ArsCurrentSession($S) {
    if ($null -eq $S) {
        $script:ArsCurrentSessionId = $null
        $script:ArsCurrentSessionInfo = $null
        return
    }
    $script:ArsCurrentSessionId = [string]$S.id
    $script:ArsCurrentSessionInfo = [ordered]@{
        id = [string]$S.id; equipoId = [string]$S.equipoId; technician = [string]$S.technician
        profile = [string]$S.profile; openedAt = $S.openedAt; authorized = [bool]$S.authorization.granted
    }
}

function Save-ArsSession($S) {
    $S.updatedAt = Get-ArsNowIso
    Write-ArsJsonFile (Join-Path (Get-ArsSessionDir $S.equipoId $S.id) 'session.json') $S
    if ([string]$S.id -eq $script:ArsCurrentSessionId) { Set-ArsCurrentSession $S }
}

# Devuelve el texto del motivo por el que no se permite una acción M, o $null (hook usado por POST /api/run).
function Test-ArsSessionAllowsChanges {
    $info = $script:ArsCurrentSessionInfo
    if ($info -and -not $info.authorized) {
        Write-ArsAudit ([ordered]@{ event = 'action.blocked'; reason = 'session-not-authorized' })
        return 'La sesión abierta no tiene registrada la autorización del cliente para modificar el equipo. Regístrala en la pantalla Sesión antes de ejecutar reparaciones o cambios.'
    }
    return $null
}

# ------------------------------------------------------------ Equipo

function Test-ArsValidSerial([string]$Serial) {
    if (-not $Serial) { return $false }
    $s = $Serial.Trim()
    if ($s.Length -lt 4) { return $false }
    if ($s -match '(?i)to be filled|default string|system serial|o\.e\.m|^none$|^n/?a$|^0+$|^1234567890$|^x+$|chassis serial') { return $false }
    return $true
}

# Sugerencia de ID: nombre del equipo + final del serial de BIOS. Si el equipo ya está registrado, reutiliza su ID.
function Get-ArsMachineSuggestion {
    if ($script:ArsMachineSuggestion) { return $script:ArsMachineSuggestion }
    $name = [string]$env:COMPUTERNAME
    $serial = $null; $man = $null; $model = $null
    try { $serial = ([string](Get-CimInstance Win32_BIOS -ErrorAction Stop).SerialNumber).Trim() } catch { }
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        $man = ([string]$cs.Manufacturer).Trim(); $model = ([string]$cs.Model).Trim()
    } catch { }
    $validSerial = Test-ArsValidSerial $serial

    $base = ($name -replace '[^A-Za-z0-9_-]', '').ToUpperInvariant()
    if (-not $base) { $base = 'EQUIPO' }
    $id = $base
    if ($validSerial) {
        $tail = ($serial -replace '[^A-Za-z0-9]', '').ToUpperInvariant()
        if ($tail.Length -gt 8) { $tail = $tail.Substring($tail.Length - 8) }
        if ($tail) { $id = "$base-$tail" }
    }
    if ($id -notmatch '^[A-Za-z0-9]') { $id = 'PC-' + $id }
    if ($id.Length -gt 40) { $id = $id.Substring(0, 40) }
    if ($id.Length -lt 2) { $id = 'PC-' + $id }

    $known = $null
    foreach ($eq in @(Get-ChildItem -LiteralPath $script:ArsEquiposDir -Directory -ErrorAction SilentlyContinue)) {
        $e = $null
        try { $e = Read-ArsJsonFile (Join-Path $eq.FullName 'equipo.json') } catch { }
        if (-not $e) { continue }
        if ($validSerial -and [string]$e.biosSerial -eq $serial) { $known = $e; break }
        if (-not $known -and -not $validSerial -and [string]$e.computerName -eq $name) { $known = $e }
    }
    $sugg = [ordered]@{
        equipoId = $id; computerName = $name; biosSerial = $serial; serialValid = $validSerial
        manufacturer = $man; model = $model; known = $false; knownClient = $null; lastSeen = $null; sessions = 0
    }
    if ($known) {
        $sugg.equipoId = [string]$known.id
        $sugg.known = $true
        $sugg.knownClient = $known.clientName
        $sugg.lastSeen = $known.lastSeen
        $sugg.sessions = [int]$known.sessions
    }
    $script:ArsMachineSuggestion = $sugg
    return $sugg
}

function Update-ArsEquipoFile([string]$EquipoId, $Changes) {
    $dir = Join-Path $script:ArsEquiposDir $EquipoId
    $file = Join-Path $dir 'equipo.json'
    $e = Read-ArsJsonFile $file
    if (-not $e) {
        $e = [pscustomobject]([ordered]@{ id = $EquipoId; computerName = $null; biosSerial = $null; manufacturer = $null; model = $null; clientName = $null; firstSeen = (Get-ArsNowIso); lastSeen = $null; sessions = 0 })
    }
    foreach ($k in $Changes.Keys) {
        if ($null -ne $Changes[$k] -and [string]$Changes[$k] -ne '') { Set-ArsProp $e $k $Changes[$k] }
    }
    Write-ArsJsonFile $file $e
}

# ------------------------------------------------------------ Ciclo de vida de la sesión

function New-ArsSession($Body) {
    $equipoId = Get-ArsCleanText $Body.equipoId 40 -SingleLine
    if ($equipoId -notmatch $script:ArsEquipoIdPattern) {
        return @{ Ok = $false; Code = 'bad-equipo'; Error = 'ID de equipo no válido: de 2 a 40 caracteres (letras, números, guion y guion bajo), empezando por letra o número.' }
    }
    $tech = Get-ArsCleanText $Body.technician 60 -SingleLine
    if (-not $tech) { return @{ Ok = $false; Code = 'bad-technician'; Error = 'Indica el técnico responsable.' } }
    $profile = [string]$Body.profile
    if (-not $script:ArsProfiles.Contains($profile)) { return @{ Ok = $false; Code = 'bad-profile'; Error = 'Perfil de mantenimiento no válido.' } }
    $authorized = ($Body.authorized -is [bool] -and $Body.authorized)

    $now = Get-Date
    $id = 'S' + $now.ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $dir = Get-ArsSessionDir $equipoId $id
    New-Item -ItemType Directory -Path $dir -Force | Out-Null

    $nowIso = Get-ArsNowIso
    $auth = [ordered]@{ granted = $authorized; at = $null; note = '' }
    if ($authorized) { $auth.at = $nowIso; $auth.note = 'Registrada al abrir la sesión.' }
    $lists = [ordered]@{}
    foreach ($k in $script:ArsChecklists.Keys) { $lists[$k] = [ordered]@{} }

    $s = [ordered]@{
        id = $id; equipoId = $equipoId; state = 'OPEN'; toolkitVersion = $script:ArsVersion
        openedAt = $nowIso; closedAt = $null; updatedAt = $nowIso
        technician = $tech; profile = $profile
        reason = (Get-ArsCleanText $Body.reason 500)
        clientName = (Get-ArsCleanText $Body.clientName 100 -SingleLine)
        clientContact = (Get-ArsCleanText $Body.clientContact 100 -SingleLine)
        notes = ''
        authorization = $auth
        openedBy = [ordered]@{ user = "$env:USERDOMAIN\$env:USERNAME"; computer = $env:COMPUTERNAME; elevated = [bool]$script:ArsIsAdmin }
        machine = $null; before = $null; after = $null
        checklists = $lists
        actions = @(); tools = @(); report = $null
    }
    Write-ArsJsonFile (Join-Path $dir 'session.json') $s
    $s = Read-ArsJsonFile (Join-Path $dir 'session.json')

    $sugg = Get-ArsMachineSuggestion
    $prev = Read-ArsJsonFile (Join-Path (Join-Path $script:ArsEquiposDir $equipoId) 'equipo.json')
    $count = 1
    if ($prev) { $count = 1 + [int]$prev.sessions }
    Update-ArsEquipoFile $equipoId ([ordered]@{
        computerName = $sugg.computerName; biosSerial = $sugg.biosSerial; manufacturer = $sugg.manufacturer; model = $sugg.model
        clientName = $s.clientName; lastSeen = $nowIso; sessions = $count
    })
    $script:ArsMachineSuggestion = $null

    Set-ArsCurrentSession $s
    Write-ArsJsonFile $script:ArsCurrentSessionFile ([ordered]@{ id = $id; equipoId = $equipoId; openedAt = $nowIso })
    Write-ArsAudit ([ordered]@{ event = 'session.open'; sessionId = $id; equipoId = $equipoId; technician = $tech; profile = $profile; authorized = $authorized })
    Write-ArsLog 'INFO' "Sesión $id abierta para $equipoId (técnico: $tech)."
    return @{ Ok = $true; Session = $s }
}

function Start-ArsSessionSnapshot($S, [string]$Which) {
    $action = $script:ArsActionIndex['system_snapshot']
    $running = @(Get-ArsRunningJobs | Where-Object { $_.action -eq 'system_snapshot' })
    if ($running.Count -gt 0) {
        # Ya hay un snapshot en curso (por ejemplo, del Dashboard): se adopta como Before/After.
        $job = $running[0]
    } else {
        $deny = Test-ArsJobAdmission $action
        if ($deny) { return @{ Ok = $false; Code = $deny.Code; Error = $deny.Message } }
        $job = Start-ArsJob $action ([ordered]@{}) ([string]$S.id)
        $script:ArsLastSnapshotJobId = $job.id
    }
    $snap = [ordered]@{ jobId = $job.id; state = 'RUNNING'; startedAt = $job.startedAt; finishedAt = $null; capturedAt = $null; status = $null; summary = $null; metrics = $null; findings = @() }
    Set-ArsProp $S $Which $snap
    if ($job.state -ne 'RUNNING') { Set-ArsSessionSnapshot $S $Which $job }
    Save-ArsSession $S
    Write-ArsAudit ([ordered]@{ event = 'session.snapshot'; sessionId = $S.id; which = $Which; jobId = $job.id })
    return @{ Ok = $true; Job = $job }
}

function Set-ArsSessionSnapshot($S, [string]$Which, $Job) {
    $r = $Job.result
    $snap = [ordered]@{
        jobId = $Job.id; state = $Job.state; startedAt = $Job.startedAt; finishedAt = $Job.finishedAt
        capturedAt = $null; status = $null; summary = $null; metrics = $null; findings = @()
    }
    if ($r) {
        $snap.status = $r.status
        $snap.summary = $r.summary
        $snap.findings = @($r.findings | Where-Object { $null -ne $_ })
        if ($r.metrics -and $r.metrics.osName) {
            $snap.metrics = $r.metrics
            $snap.capturedAt = $r.metrics.capturedAt
        }
    }
    Set-ArsProp $S $Which $snap
    if ($Which -eq 'before' -and $snap.metrics) {
        $m = $snap.metrics
        Set-ArsProp $S 'machine' ([ordered]@{
            computerName = $m.computerName; manufacturer = $m.manufacturer; model = $m.model; biosSerial = $m.biosSerial
            osName = $m.osName; osDisplayVersion = $m.osDisplayVersion; osBuild = $m.osBuild; osArch = $m.osArch
            cpuName = $m.cpuName; cpuCores = $m.cpuCores; cpuLogical = $m.cpuLogical; ramTotalGB = $m.ramTotalGB
            sysDrive = $m.sysDrive; sysDriveSizeGB = $m.sysDriveSizeGB; isLaptop = $m.isLaptop
        })
    }
}

function Limit-ArsText($Text, [int]$Max) {
    $t = [string]$Text
    if ($t.Length -gt $Max) { return $t.Substring(0, $Max) + '…' }
    return $t
}

$script:ArsSeverityOrder = @{ FAIL = 0; ERROR = 0; WARNING = 1; REQUIRES_ADMIN = 2; TIMEOUT = 2; PASS = 3; NOT_AVAILABLE = 4; INFO = 5 }

# Hallazgos que se guardan en la sesión: los más graves primero (conservando el orden original entre iguales).
function Select-ArsSessionFindings($Findings, [int]$Max = 8) {
    $i = 0
    $indexed = foreach ($f in @($Findings | Where-Object { $null -ne $_ })) {
        $rank = $script:ArsSeverityOrder[[string]$f.status]
        if ($null -eq $rank) { $rank = 6 }
        [pscustomobject]@{ f = $f; rank = $rank; i = $i++ }
    }
    return @($indexed | Sort-Object rank, i | Select-Object -First $Max | ForEach-Object { $_.f })
}

function Add-ArsSessionAction($S, $Job) {
    $r = $Job.result
    $findings = New-Object System.Collections.ArrayList
    if ($r -and $r.findings) {
        foreach ($f in (Select-ArsSessionFindings $r.findings 8)) {
            [void]$findings.Add([ordered]@{ status = $f.status; title = $f.title; detail = (Limit-ArsText $f.detail 500); evidence = (Limit-ArsText $f.evidence 400) })
        }
    }
    $status = $null; $summary = $null; $hints = $null
    if ($r) {
        $status = $r.status; $summary = $r.summary
        if ($r.metrics -and $r.metrics.hints) { $hints = $r.metrics.hints }
    }
    $entry = [ordered]@{
        jobId = $Job.id; action = $Job.action; title = $Job.title; mode = $Job.mode; category = $Job.category
        state = $Job.state; resultStatus = $status; summary = $summary; startedAt = $Job.startedAt; finishedAt = $Job.finishedAt
        durationSec = $Job.durationSec; exitCode = $Job.exitCode; elevated = $Job.elevated; findings = $findings
    }
    if ($hints) { $entry.hints = $hints }
    # Métricas clave para el historial del equipo (gráficas, limpieza, temperaturas). Solo una lista cerrada.
    if ($r -and $r.metrics) {
        $km = [ordered]@{}
        foreach ($k in $script:ArsSessionKeyMetrics) {
            $v = $(if ($r.metrics -is [System.Collections.IDictionary]) { if ($r.metrics.Contains($k)) { $r.metrics[$k] } else { $null } } else { $r.metrics.$k })
            if ($null -ne $v) { $km[$k] = $v }
        }
        if ($km.Count) { $entry.metrics = $km }
    }
    Add-ArsListItem $S 'actions' $entry
}

# Hook llamado por Jobs.ps1 al terminar cualquier job.
function Invoke-ArsJobCompletedHook($Job) {
    $ids = New-Object System.Collections.ArrayList
    if ($Job.sessionId) { [void]$ids.Add([string]$Job.sessionId) }
    if ($Job.action -eq 'system_snapshot' -and $script:ArsCurrentSessionId -and -not $ids.Contains($script:ArsCurrentSessionId)) { [void]$ids.Add($script:ArsCurrentSessionId) }
    foreach ($sid in $ids) {
        $s = Read-ArsSession $sid
        if (-not $s) { continue }
        $changed = $false
        foreach ($w in @('before', 'after')) {
            if ($s.$w -and [string]$s.$w.jobId -eq [string]$Job.id) { Set-ArsSessionSnapshot $s $w $Job; $changed = $true }
        }
        if (-not $changed -and $sid -eq [string]$Job.sessionId) {
            if ($Job.action -eq 'report_pdf') {
                if ($s.report) {
                    $pdfOk = ($Job.result -and $Job.result.status -eq 'PASS')
                    Set-ArsProp $s.report 'pdfStatus' $(if ($Job.result) { $Job.result.status } else { $Job.state })
                    Set-ArsProp $s.report 'pdfSummary' $(if ($Job.result) { $Job.result.summary } else { '' })
                    if ($pdfOk) { Set-ArsProp $s.report 'pdf' ([string]$s.report.html -replace '\.html$', '.pdf') }
                    $changed = $true
                }
            } elseif ($Job.action -ne 'system_snapshot') {
                Add-ArsSessionAction $s $Job
                $changed = $true
            }
        }
        if ($changed) { Save-ArsSession $s }
    }
}

function Add-ArsSessionTool([string]$ActionId, [string]$Title) {
    if (-not $script:ArsCurrentSessionId) { return }
    $s = Read-ArsSession $script:ArsCurrentSessionId
    if (-not $s) { return }
    Add-ArsListItem $s 'tools' ([ordered]@{ action = $ActionId; title = $Title; at = (Get-ArsNowIso) })
    Save-ArsSession $s
}

function Close-ArsSession($S) {
    $S.state = 'CLOSED'
    $S.closedAt = Get-ArsNowIso
    Save-ArsSession $S
    Set-ArsCurrentSession $null
    Remove-Item -LiteralPath $script:ArsCurrentSessionFile -Force -ErrorAction SilentlyContinue
    Write-ArsAudit ([ordered]@{ event = 'session.close'; sessionId = $S.id; equipoId = $S.equipoId; hasAfter = [bool]($S.after -and $S.after.metrics) })
    Write-ArsLog 'INFO' "Sesión $($S.id) cerrada."
}

# ------------------------------------------------------------ Before / After

function Format-ArsYesNo($Value) { if ($Value) { return 'Sí' } return 'No' }

# Compara dos snapshots. Cada fila indica si la medición es comparable; nunca se declara mejora
# con lecturas puntuales (CPU, RAM) ni con métricas que Windows recalcula a su ritmo (Reliability).
function Get-ArsSessionComparison($S) {
    if (-not ($S.before -and $S.before.metrics -and $S.after -and $S.after.metrics)) { return $null }
    $b = $S.before.metrics; $a = $S.after.metrics
    $rebooted = ([string]$a.lastBoot -ne [string]$b.lastBoot)
    $rows = New-Object System.Collections.ArrayList
    function Add-Row($Label, $Before, $After, $Change, [bool]$Comparable, $Note, $Status) {
        [void]$rows.Add([ordered]@{ label = $Label; before = [string]$Before; after = [string]$After; change = [string]$Change; comparable = $Comparable; note = $Note; status = $Status })
    }

    $delta = [Math]::Round([double]$a.sysDriveFreeGB - [double]$b.sysDriveFreeGB, 1)
    $deltaTxt = $(if ($delta -gt 0) { "+$delta GB" } else { "$delta GB" })
    if ($delta -ge 0.5) { $note = "Se liberaron $delta GB."; $st = 'PASS' }
    elseif ($delta -le -0.5) { $note = "Se usaron $([Math]::Abs($delta)) GB (actualizaciones, puntos de restauración o archivos temporales de las reparaciones)."; $st = 'INFO' }
    else { $note = 'Sin cambio significativo (menos de 0,5 GB).'; $st = 'INFO' }
    Add-Row "Espacio libre ($($b.sysDrive))" "$($b.sysDriveFreeGB) GB ($($b.sysDriveFreePct) %)" "$($a.sysDriveFreeGB) GB ($($a.sysDriveFreePct) %)" $deltaTxt $true $note $st

    $ds = [int]$a.startupCount - [int]$b.startupCount
    $note = 'Sin cambios.'; $st = 'INFO'
    if ($ds -lt 0) { $note = "$([Math]::Abs($ds)) elemento(s) menos al inicio."; $st = 'PASS' } elseif ($ds -gt 0) { $note = "$ds elemento(s) más al inicio."; $st = 'WARNING' }
    Add-Row 'Startup Items' $b.startupCount $a.startupCount $(if ($ds -gt 0) { "+$ds" } else { "$ds" }) $true $note $st

    $pb = [bool]$b.pendingReboot.pending; $pa = [bool]$a.pendingReboot.pending
    $note = 'Sin cambios.'; $st = $(if ($pa) { 'WARNING' } else { 'PASS' })
    if ($pb -and -not $pa) { $note = 'Resuelto durante la sesión.' } elseif (-not $pb -and $pa) { $note = 'Las reparaciones o actualizaciones requieren reiniciar el equipo.' }
    Add-Row 'Reinicio pendiente' (Format-ArsYesNo $pb) (Format-ArsYesNo $pa) '' $true $note $st

    $avB = $(if ($b.antivirus.active) { "$($b.antivirus.active) ($(if ($b.antivirus.activeUpToDate) { 'al día' } else { 'desactualizado' }))" } else { 'Ninguno activo' })
    $avA = $(if ($a.antivirus.active) { "$($a.antivirus.active) ($(if ($a.antivirus.activeUpToDate) { 'al día' } else { 'desactualizado' }))" } else { 'Ninguno activo' })
    $st = $(if ($a.antivirus.active -and $a.antivirus.activeUpToDate) { 'PASS' } elseif ($a.antivirus.active) { 'WARNING' } else { 'FAIL' })
    Add-Row 'Antivirus' $avB $avA '' $true 'Según Windows Security Center.' $st

    $fwB = $(if ($b.firewall.allEnabled) { 'Activo' } elseif ($null -eq $b.firewall.allEnabled) { '—' } else { 'Algún perfil desactivado' })
    $fwA = $(if ($a.firewall.allEnabled) { 'Activo' } elseif ($null -eq $a.firewall.allEnabled) { '—' } else { 'Algún perfil desactivado' })
    Add-Row 'Windows Firewall' $fwB $fwA '' $true '' $(if ($a.firewall.allEnabled) { 'PASS' } else { 'INFO' })

    $cnt = { param($snap, $st) @($snap.findings | Where-Object { $_ -and $_.status -eq $st }).Count }
    $fb = & $cnt $S.before 'FAIL'; $wb = & $cnt $S.before 'WARNING'
    $fa = & $cnt $S.after 'FAIL'; $wa = & $cnt $S.after 'WARNING'
    Add-Row 'Hallazgos FAIL / WARNING' "$fb / $wb" "$fa / $wa" '' $true 'Mismas reglas en ambos snapshots.' $(if ($fa) { 'FAIL' } elseif ($wa) { 'WARNING' } else { 'PASS' })

    $rb = $(if ($b.reliability) { $b.reliability.value } else { '—' }); $ra = $(if ($a.reliability) { $a.reliability.value } else { '—' })
    Add-Row 'Reliability Index' $rb $ra '' $false 'Windows lo recalcula cada hora con el historial de días anteriores: no refleja de inmediato las reparaciones.' 'INFO'

    $cond = $(if ($rebooted) { 'Lectura puntual tras un reinicio: no comparable con la inicial.' } else { 'Lectura puntual: depende de las aplicaciones abiertas en ese momento.' })
    Add-Row 'RAM en uso' "$($b.ramUsedPct) %" "$($a.ramUsedPct) %" '' $false $cond 'INFO'
    Add-Row 'CPU' "$($b.cpuLoadPct) %" "$($a.cpuLoadPct) %" '' $false $cond 'INFO'
    Add-Row 'Último arranque' (Format-ArsDate $b.lastBoot) (Format-ArsDate $a.lastBoot) '' $true $(if ($rebooted) { 'El equipo se reinició durante la sesión.' } else { 'Sin reinicio durante la sesión.' }) 'INFO'

    $summary = $(if ($delta -ge 0.5) { "Se liberaron $delta GB en $($a.sysDrive). " } else { '' }) + 'RAM, CPU y Reliability Index se muestran como referencia: no se usan para afirmar mejoras.'
    return [ordered]@{ rebooted = $rebooted; freedGB = $delta; summary = $summary; rows = $rows }
}

# Evidencia automática para los ítems de checklist (el técnico decide el estado).
function Get-ArsChecklistHints($S) {
    $h = [ordered]@{}
    $snap = $null; $src = ''
    if ($S.after -and $S.after.metrics) { $snap = $S.after; $src = 'After' }
    elseif ($S.before -and $S.before.metrics) { $snap = $S.before; $src = 'Before' }
    if ($snap) {
        $m = $snap.metrics
        $st = 'PASS'
        if ($m.sysDriveFreePct -lt 10 -or $m.sysDriveFreeGB -lt 10) { $st = 'FAIL' } elseif ($m.sysDriveFreePct -lt 15 -or $m.sysDriveFreeGB -lt 20) { $st = 'WARNING' }
        $h.space = [ordered]@{ status = $st; text = "$src`: $($m.sysDrive) $($m.sysDriveFreeGB) GB libres ($($m.sysDriveFreePct) %)" }
        if ($m.antivirus.active) { $h.antivirus = [ordered]@{ status = $(if ($m.antivirus.activeUpToDate) { 'PASS' } else { 'WARNING' }); text = "$src`: $($m.antivirus.active)" } }
        elseif ($m.antivirus.available) { $h.antivirus = [ordered]@{ status = 'FAIL'; text = "$src`: ningún antivirus activo" } }
        if ($m.reliability) { $h.reliability = [ordered]@{ status = $(if ($m.reliability.value -lt 4) { 'FAIL' } elseif ($m.reliability.value -lt 7) { 'WARNING' } else { 'PASS' }); text = "$src`: índice $($m.reliability.value) / 10" } }
        $h.reboot = [ordered]@{ status = $(if ($m.pendingReboot.pending) { 'WARNING' } else { 'PASS' }); text = "$src`: reinicio pendiente $(Format-ArsYesNo $m.pendingReboot.pending)" }
        $h.startup = [ordered]@{ status = $(if ($m.startupCount -gt 20) { 'WARNING' } else { 'INFO' }); text = "$src`: $($m.startupCount) elementos al inicio" }
    }
    if ($S.after -and $S.after.metrics) {
        $m = $S.after.metrics
        $st = 'PASS'
        if ($m.cpuLoadPct -ge 85 -or $m.ramUsedPct -ge 90) { $st = 'WARNING' }
        $h.cpuram = [ordered]@{ status = $st; text = "After: CPU $($m.cpuLoadPct) %, RAM $($m.ramUsedPct) % (lectura puntual)" }
    }
    # Hints de los diagnósticos de la sesión (Fase 3): el más reciente de cada clave. Sustituyen al del snapshot
    # solo si son posteriores a él (el snapshot After puede ser más reciente que el diagnóstico).
    $snapAt = $null
    if ($snap -and $snap.metrics) { $snapAt = ConvertTo-ArsDateTime $snap.metrics.capturedAt }
    $fromSnap = @($h.Keys)
    foreach ($a in @($S.actions | Where-Object { $_ -and $_.state -eq 'COMPLETED' -and $_.hints })) {
        $at = ConvertTo-ArsDateTime $a.finishedAt
        $props = $(if ($a.hints -is [System.Collections.IDictionary]) { @($a.hints.Keys) } else { @($a.hints.PSObject.Properties | ForEach-Object { $_.Name }) })
        foreach ($k in $props) {
            $v = $(if ($a.hints -is [System.Collections.IDictionary]) { $a.hints[$k] } else { $a.hints.$k })
            if (-not $v -or -not $v.status) { continue }
            if ($fromSnap -contains $k -and $snapAt -and $at -and $at -lt $snapAt) { continue }
            $h[$k] = [ordered]@{ status = [string]$v.status; text = "$($a.title): $($v.text)" }
        }
    }

    $rep = @($S.actions | Where-Object { $_ -and @('dism_checkhealth', 'dism_scanhealth', 'dism_restorehealth', 'sfc_scannow') -contains $_.action -and $_.state -eq 'COMPLETED' })
    if ($rep.Count) {
        $lastSfc = @($rep | Where-Object { $_.action -eq 'sfc_scannow' } | Select-Object -Last 1)
        $lastDism = @($rep | Where-Object { $_.action -ne 'sfc_scannow' } | Select-Object -Last 1)
        $parts = @(); $st = 'PASS'
        foreach ($x in @($lastDism + $lastSfc)) {
            if (-not $x) { continue }
            $parts += "$($x.title): $($x.resultStatus)"
            if ($x.resultStatus -eq 'FAIL' -or $x.resultStatus -eq 'ERROR') { $st = 'FAIL' }
            elseif ($x.resultStatus -ne 'PASS' -and $st -ne 'FAIL') { $st = 'WARNING' }
        }
        $h.repairs = [ordered]@{ status = $st; text = ($parts -join ' · ') }
    } else {
        $h.repairs = [ordered]@{ status = 'NOT_TESTED'; text = 'Sin DISM/SFC en esta sesión' }
    }
    return $h
}

function Get-ArsChecklistProgress($S) {
    $out = [ordered]@{}
    foreach ($k in $script:ArsChecklists.Keys) {
        $c = [ordered]@{ total = 0; done = 0; issue = 0; na = 0; pending = 0 }
        foreach ($it in $script:ArsChecklists[$k].items) {
            $c.total++
            $st = 'pending'
            $v = $null
            if ($S.checklists -and $S.checklists.$k) { $v = $S.checklists.$k.($it.id) }
            if ($v -and $v.state) { $st = [string]$v.state }
            $c[$st] = 1 + [int]$c[$st]
        }
        $out[$k] = $c
    }
    return $out
}

# Checklists relevantes de una sesión: las del perfil y cualquier otra con algún ítem registrado.
function Get-ArsSessionListKeys($S, $Progress) {
    if (-not $Progress) { $Progress = Get-ArsChecklistProgress $S }
    $prof = @()
    if ($script:ArsProfiles.Contains([string]$S.profile)) { $prof = @($script:ArsProfiles[[string]$S.profile].lists) }
    return @($script:ArsChecklists.Keys | Where-Object { $prof -contains $_ -or $Progress[$_].pending -lt $Progress[$_].total })
}

function Get-ArsSessionSummary($S) {
    $p = Get-ArsChecklistProgress $S
    $done = 0; $total = 0
    foreach ($k in (Get-ArsSessionListKeys $S $p)) { $done += $p[$k].done + $p[$k].na + $p[$k].issue; $total += $p[$k].total }
    return [ordered]@{
        id = $S.id; equipoId = $S.equipoId; state = $S.state; technician = $S.technician; profile = $S.profile
        reason = $S.reason; clientName = $S.clientName; openedAt = $S.openedAt; closedAt = $S.closedAt
        authorized = [bool]$S.authorization.granted
        beforeStatus = $(if ($S.before) { $S.before.status } else { $null })
        afterStatus = $(if ($S.after) { $S.after.status } else { $null })
        actions = @($S.actions | Where-Object { $_ }).Count
        checklistDone = $done; checklistTotal = $total
        reportHtml = $(if ($S.report) { $S.report.html } else { $null })
        reportPdf = $(if ($S.report) { $S.report.pdf } else { $null })
        computerName = $(if ($S.machine) { $S.machine.computerName } else { $S.openedBy.computer })
    }
}

# Guía del perfil (Fase 4): estado de cada paso calculado con lo que ya hay en la sesión.
function Get-ArsProfileGuide($S, $Progress) {
    $p = $null
    if ($script:ArsProfiles.Contains([string]$S.profile)) { $p = $script:ArsProfiles[[string]$S.profile] }
    if (-not $p -or -not $p.steps) { return $null }
    if (-not $Progress) { $Progress = Get-ArsChecklistProgress $S }
    $acts = @($S.actions | Where-Object { $_ })
    $running = @()
    if (Get-Command 'Get-ArsRunningJobs' -ErrorAction SilentlyContinue) { $running = @(Get-ArsRunningJobs) }
    $steps = New-Object System.Collections.ArrayList
    $done = 0; $required = 0; $next = $null
    foreach ($raw in @($p.steps)) {
        $optional = $raw.EndsWith('?')
        $spec = $raw.TrimEnd('?')
        $kind = ($spec -split ':', 2)[0]
        $ref = $(if ($spec.Contains(':')) { ($spec -split ':', 2)[1] } else { '' })
        $skip = $false
        $st = [ordered]@{ id = $spec; kind = $kind; ref = $ref; optional = $optional; title = $spec; state = 'pending'; detail = ''; resultStatus = $null; mode = $null; auto = $false; requiresAdmin = $false; jobId = $null }
        switch ($kind) {
            'snapshot' {
                $snap = $S.$ref
                $st.title = 'Snapshot ' + $(if ($ref -eq 'before') { 'Before' } else { 'After' })
                if ($snap -and $snap.metrics) { $st.state = 'done'; $st.resultStatus = $snap.status; $st.detail = 'Capturado ' + (Format-ArsDate $snap.metrics.capturedAt) }
                elseif ($snap -and $snap.state -eq 'RUNNING') { $st.state = 'running'; $st.detail = 'En curso' }
            }
            'action' {
                $a = $script:ArsActionIndex[$ref]
                if (-not $a) { $skip = $true; break }
                $st.title = $a.title; $st.mode = $a.mode; $st.requiresAdmin = [bool]$a.requiresAdmin
                $st.auto = ($a.mode -eq 'R' -and $a.kind -eq 'worker' -and -not $a.confirm)
                $last = @($acts | Where-Object { $_.action -eq $ref }) | Select-Object -Last 1
                $run = @($running | Where-Object { $_.action -eq $ref }) | Select-Object -First 1
                if ($run) { $st.state = 'running'; $st.detail = 'En curso'; $st.jobId = $run.id }
                elseif ($last -and $last.state -eq 'COMPLETED') { $st.state = 'done'; $st.resultStatus = $last.resultStatus; $st.detail = [string]$last.summary; $st.jobId = $last.jobId }
                elseif ($last) { $st.detail = "Último intento: $($last.state)"; $st.resultStatus = $last.state; $st.jobId = $last.jobId }
            }
            'list' {
                $l = $script:ArsChecklists[$ref]
                if (-not $l) { $skip = $true; break }
                $st.title = 'Checklist ' + $l.title
                $pr = $Progress[$ref]
                $st.detail = "$($pr.total - $pr.pending) de $($pr.total) ítems revisados"
                if ($pr.pending -eq 0) { $st.state = 'done' }
            }
            'report' {
                $st.title = 'Reporte HTML + PDF'
                if ($S.report -and $S.report.html) { $st.state = 'done'; $st.detail = 'Generado ' + (Format-ArsDate $S.report.generatedAt) }
            }
            default { $skip = $true }
        }
        # (continue/break dentro de switch solo salen del switch: se usa $skip)
        if ($skip) { continue }
        if (-not $optional) {
            $required++
            if ($st.state -eq 'done') { $done++ } elseif (-not $next) { $next = $spec }
        }
        [void]$steps.Add($st)
    }
    return [ordered]@{ profile = [string]$S.profile; label = $p.label; duration = $p.duration; steps = $steps; done = $done; total = $required; next = $next }
}

function Get-ArsSessionPayload($S) {
    $progress = Get-ArsChecklistProgress $S
    return [ordered]@{
        ok = $true; session = $S
        comparison = (Get-ArsSessionComparison $S)
        hints = (Get-ArsChecklistHints $S)
        progress = $progress
        guide = (Get-ArsProfileGuide $S $progress)
        current = ([string]$S.id -eq $script:ArsCurrentSessionId)
    }
}

# ------------------------------------------------------------ Rutas

$script:ArsRoutes['GET /api/checklists'] = {
    param($Client, $Req, $Body)
    $profiles = New-Object System.Collections.ArrayList
    foreach ($k in $script:ArsProfiles.Keys) { [void]$profiles.Add([ordered]@{ id = $k; label = $script:ArsProfiles[$k].label; duration = $script:ArsProfiles[$k].duration; lists = $script:ArsProfiles[$k].lists; steps = $script:ArsProfiles[$k].steps }) }
    $lists = New-Object System.Collections.ArrayList
    foreach ($k in $script:ArsChecklists.Keys) {
        $l = $script:ArsChecklists[$k]
        [void]$lists.Add([ordered]@{ id = $k; title = $l.title; description = $l.description; notice = $l.notice; items = $l.items })
    }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; lists = $lists; profiles = $profiles; states = $script:ArsChecklistStates })
}

$script:ArsRoutes['GET /api/session'] = {
    param($Client, $Req, $Body)
    $s = $null
    if ($script:ArsCurrentSessionId) { $s = Read-ArsSession $script:ArsCurrentSessionId }
    if ($s) {
        $p = Get-ArsSessionPayload $s
    } else {
        if ($script:ArsCurrentSessionId) { Set-ArsCurrentSession $null }
        $p = [ordered]@{ ok = $true; session = $null; suggestion = (Get-ArsMachineSuggestion); technicianDefault = [string]$script:ArsConfig.technicianDefault }
    }
    Send-ArsJson $Client 200 $p
}

$script:ArsRoutes['GET /api/session/get'] = {
    param($Client, $Req, $Body)
    $s = Read-ArsSession ([string]$Req.Query['id'])
    if (-not $s) { Send-ArsError $Client 404 'Sesión no encontrada.' 'not-found'; return }
    Send-ArsJson $Client 200 (Get-ArsSessionPayload $s)
}

$script:ArsRoutes['GET /api/sessions'] = {
    param($Client, $Req, $Body)
    $list = New-Object System.Collections.ArrayList
    $files = @(Get-ChildItem -LiteralPath $script:ArsEquiposDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $script:ArsSessionIdPattern }
        } | Sort-Object Name -Descending | Select-Object -First 300)
    foreach ($d in $files) {
        try {
            $s = Read-ArsJsonFile (Join-Path $d.FullName 'session.json')
            if ($s) { [void]$list.Add((Get-ArsSessionSummary $s)) }
        } catch { }
    }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; sessions = $list; currentId = $script:ArsCurrentSessionId })
}

$script:ArsRoutes['POST /api/session/open'] = {
    param($Client, $Req, $Body)
    if ($script:ArsCurrentSessionId) { Send-ArsError $Client 409 'Ya hay una sesión abierta. Ciérrala antes de abrir otra.' 'session-open'; return }
    $res = New-ArsSession $Body
    if (-not $res.Ok) { Send-ArsError $Client 400 $res.Error $res.Code; return }
    $s = $res.Session
    $snap = Start-ArsSessionSnapshot $s 'before'
    $s = Read-ArsSession $s.id
    $p = Get-ArsSessionPayload $s
    $p.snapshotError = $(if ($snap.Ok) { $null } else { $snap.Error })
    Send-ArsJson $Client 200 $p
}

function Get-ArsCurrentSessionOrError($Client) {
    $s = $null
    if ($script:ArsCurrentSessionId) { $s = Read-ArsSession $script:ArsCurrentSessionId }
    if (-not $s) { Send-ArsError $Client 409 'No hay una sesión abierta.' 'no-session' }
    return $s
}

$script:ArsRoutes['POST /api/session/update'] = {
    param($Client, $Req, $Body)
    $s = Get-ArsCurrentSessionOrError $Client
    if (-not $s) { return }
    $fields = @{ notes = 4000; reason = 500; clientName = 100; clientContact = 100 }
    $changed = @()
    foreach ($k in $fields.Keys) {
        if ($Body.PSObject.Properties.Name -contains $k) {
            $v = $(if ($k -eq 'notes' -or $k -eq 'reason') { Get-ArsCleanText $Body.$k $fields[$k] } else { Get-ArsCleanText $Body.$k $fields[$k] -SingleLine })
            Set-ArsProp $s $k $v
            $changed += $k
        }
    }
    foreach ($k in $Body.PSObject.Properties.Name) {
        if (-not $fields.ContainsKey($k)) { Send-ArsError $Client 400 "Campo no permitido: $k" 'bad-field'; return }
    }
    Save-ArsSession $s
    Write-ArsAudit ([ordered]@{ event = 'session.update'; sessionId = $s.id; fields = $changed })
    Send-ArsJson $Client 200 (Get-ArsSessionPayload $s)
}

$script:ArsRoutes['POST /api/session/authorize'] = {
    param($Client, $Req, $Body)
    $s = Get-ArsCurrentSessionOrError $Client
    if (-not $s) { return }
    if (-not (Test-ArsConfirmed $Body)) { Send-ArsError $Client 409 'Confirma que el cliente autorizó modificar el equipo.' 'confirm-required'; return }
    $note = Get-ArsCleanText $Body.note 300 -SingleLine
    Set-ArsProp $s 'authorization' ([ordered]@{ granted = $true; at = (Get-ArsNowIso); note = $note })
    Save-ArsSession $s
    Write-ArsAudit ([ordered]@{ event = 'session.authorize'; sessionId = $s.id; note = $note })
    Send-ArsJson $Client 200 (Get-ArsSessionPayload $s)
}

$script:ArsRoutes['POST /api/session/checklist'] = {
    param($Client, $Req, $Body)
    $s = Get-ArsCurrentSessionOrError $Client
    if (-not $s) { return }
    $list = [string]$Body.list; $item = [string]$Body.item; $state = [string]$Body.state
    if (-not $script:ArsChecklists.Contains($list)) { Send-ArsError $Client 400 'Checklist desconocida.' 'bad-list'; return }
    if (@($script:ArsChecklists[$list].items | Where-Object { $_.id -eq $item }).Count -ne 1) { Send-ArsError $Client 400 'Ítem desconocido.' 'bad-item'; return }
    if ($script:ArsChecklistStates -notcontains $state) { Send-ArsError $Client 400 'Estado no válido.' 'bad-state'; return }
    $note = Get-ArsCleanText $Body.note 500 -SingleLine
    if ($null -eq $s.checklists) { Set-ArsProp $s 'checklists' ([pscustomobject]@{}) }
    if ($null -eq $s.checklists.$list) { Set-ArsProp $s.checklists $list ([pscustomobject]@{}) }
    Set-ArsProp $s.checklists.$list $item ([ordered]@{ state = $state; note = $note; at = (Get-ArsNowIso) })
    Save-ArsSession $s
    Write-ArsAudit ([ordered]@{ event = 'session.checklist'; sessionId = $s.id; list = $list; item = $item; state = $state })
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; progress = (Get-ArsChecklistProgress $s); hints = (Get-ArsChecklistHints $s) })
}

$script:ArsRoutes['POST /api/session/snapshot'] = {
    param($Client, $Req, $Body)
    $s = Get-ArsCurrentSessionOrError $Client
    if (-not $s) { return }
    $which = [string]$Body.which
    if (@('before', 'after') -notcontains $which) { Send-ArsError $Client 400 'Indica before o after.' 'bad-which'; return }
    if ($s.$which -and $s.$which.state -eq 'RUNNING') { Send-ArsError $Client 409 'Ese snapshot ya está en curso.' 'already-running'; return }
    if ($which -eq 'after' -and -not ($s.before -and $s.before.metrics)) { Send-ArsError $Client 409 'Primero debe completarse el snapshot Before.' 'no-before'; return }
    $res = Start-ArsSessionSnapshot $s $which
    if (-not $res.Ok) { Send-ArsError $Client 409 $res.Error $res.Code; return }
    Send-ArsJson $Client 200 (Get-ArsSessionPayload (Read-ArsSession $s.id))
}

$script:ArsRoutes['POST /api/session/close'] = {
    param($Client, $Req, $Body)
    $s = Get-ArsCurrentSessionOrError $Client
    if (-not $s) { return }
    if (-not (Test-ArsConfirmed $Body)) { Send-ArsError $Client 409 'Confirma el cierre de la sesión.' 'confirm-required'; return }
    $running = @(Get-ArsRunningJobs | Where-Object { [string]$_.sessionId -eq [string]$s.id })
    if ($running.Count -gt 0) { Send-ArsError $Client 409 "Hay acciones de esta sesión en curso ($($running[0].title)). Espera a que terminen." 'jobs-running'; return }
    Close-ArsSession $s
    Send-ArsJson $Client 200 (Get-ArsSessionPayload (Read-ArsSession $s.id))
}

$script:ArsRoutes['POST /api/session/report'] = {
    param($Client, $Req, $Body)
    $id = [string]$Body.id
    if (-not $id) { $id = $script:ArsCurrentSessionId }
    $s = Read-ArsSession $id
    if (-not $s) { Send-ArsError $Client 404 'Sesión no encontrada.' 'not-found'; return }
    $rep = New-ArsSessionReport $s
    Set-ArsProp $s 'report' ([ordered]@{ html = $rep.Html; pdf = $null; generatedAt = (Get-ArsNowIso); pdfJobId = $null; pdfStatus = 'RUNNING'; pdfSummary = '' })
    $pdfAction = $script:ArsActionIndex['report_pdf']
    $deny = Test-ArsJobAdmission $pdfAction
    $job = $null
    if ($deny) {
        $s.report.pdfStatus = 'NOT_TESTED'
        $s.report.pdfSummary = $deny.Message
    } else {
        $job = Start-ArsJob $pdfAction ([ordered]@{ equipo = [string]$s.equipoId; session = [string]$s.id; file = $rep.Base }) ([string]$s.id)
        $s.report.pdfJobId = $job.id
    }
    Save-ArsSession $s
    Write-ArsAudit ([ordered]@{ event = 'session.report'; sessionId = $s.id; html = $rep.Html; pdfJob = $(if ($job) { $job.id } else { $null }) })
    $p = Get-ArsSessionPayload $s
    $p.pdfJob = $(if ($job) { Get-ArsJobSummary $job } else { $null })
    Send-ArsJson $Client 200 $p
}

$script:ArsRoutes['POST /api/session/open-folder'] = {
    param($Client, $Req, $Body)
    $id = [string]$Body.id
    if (-not $id) { $id = $script:ArsCurrentSessionId }
    $dir = Find-ArsSessionDir $id
    if (-not $dir) { Send-ArsError $Client 404 'Sesión no encontrada.' 'not-found'; return }
    Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"' + $dir + '"')
    Write-ArsAudit ([ordered]@{ event = 'session.open-folder'; sessionId = $id })
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true })
}

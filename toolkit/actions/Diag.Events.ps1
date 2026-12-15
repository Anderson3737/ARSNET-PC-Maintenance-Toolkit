# ARSNET - Event Log Analyzer y BSOD. Solo lectura.
# Se interpreta por proveedor + Event ID + datos estructurados del evento, nunca por el texto (depende del idioma).

# Detectores: cada uno explica en español qué significa el evento y qué revisar.
#   maxLevel: ignora eventos menos graves (1 crítico, 2 error, 3 advertencia, 4 información)
#   failLevel: eventos con nivel <= failLevel elevan el hallazgo a FAIL
#   minCount: por debajo de este número de eventos el hallazgo es INFO
$script:ArsEventDetectors = @(
    [ordered]@{ id = 'kernel-power'; area = 'Apagados'; log = 'System'; providers = @('Microsoft-Windows-Kernel-Power'); ids = @(41); status = 'FAIL'
        title = 'Apagados o reinicios inesperados (Kernel-Power 41)'
        detail = 'Windows se reinició sin un apagado limpio: corte de energía, botón de encendido mantenido, pantalla azul o bloqueo total. Si coincide con un BugCheck fue una pantalla azul; si no, revisa la alimentación (cargador, fuente, batería), las temperaturas y los drivers.' }
    [ordered]@{ id = 'dirty-shutdown'; area = 'Apagados'; log = 'System'; providers = @('EventLog'); ids = @(6008); status = 'WARNING'
        title = 'El apagado anterior fue inesperado (EventLog 6008)'
        detail = 'Al arrancar, Windows registra que el apagado anterior no terminó. Suele acompañar a Kernel-Power 41.' }
    [ordered]@{ id = 'bugcheck'; area = 'BSOD'; log = 'System'; providers = @('Microsoft-Windows-WER-SystemErrorReporting'); ids = @(1001); status = 'FAIL'
        title = 'Pantallas azules (BugCheck 1001)'
        detail = 'Windows se recuperó de un error grave (BSOD). Ejecuta el diagnóstico BSOD para ver el código de detención y los minidumps.' }
    [ordered]@{ id = 'disk-bad-block'; area = 'Disco'; log = 'System'; providers = @('disk'); ids = @(7); status = 'FAIL'
        title = 'Bloques defectuosos en un disco (disk 7)'
        detail = 'El disco informó sectores dañados. Haz backup cuanto antes, revisa SMART (Hardware, como administrador) y valora reemplazar el disco.' }
    [ordered]@{ id = 'disk-paging'; area = 'Disco'; log = 'System'; providers = @('disk'); ids = @(51); status = 'WARNING'
        title = 'Errores de E/S durante la paginación (disk 51)'
        detail = 'Error al leer o escribir en una operación de paginación. Puede ser el disco, el cable o el puerto, o el controlador de almacenamiento.' }
    [ordered]@{ id = 'disk-retry'; area = 'Disco'; log = 'System'; providers = @('disk', 'storahci', 'stornvme', 'iaStorA', 'iaStorAC', 'iaStorAVC'); ids = @(153, 129); status = 'WARNING'
        title = 'Operaciones de disco reintentadas o reinicios del dispositivo (153/129)'
        detail = 'El disco tardó en responder y Windows reintentó la operación o reinició el dispositivo. Frecuente en discos que se degradan, cables o conectores flojos y drivers o firmware de almacenamiento antiguos.' }
    [ordered]@{ id = 'ntfs'; area = 'Disco'; log = 'System'; providers = @('Ntfs', 'Microsoft-Windows-Ntfs'); ids = @(55, 98, 137, 140); maxLevel = 3; status = 'WARNING'
        title = 'Inconsistencias del sistema de archivos NTFS (Ntfs 55/98/137/140)'
        detail = 'Windows encontró errores en el sistema de archivos. Ejecuta CHKDSK /scan (Repair Center) y, si lo indica, una reparación sin conexión. En memorias USB suele deberse a retirarlas sin expulsar.' }
    [ordered]@{ id = 'whea'; area = 'Hardware'; log = 'System'; providers = @('Microsoft-Windows-WHEA-Logger'); ids = $null; failLevel = 2; status = 'WARNING'
        title = 'Errores de hardware informados por WHEA'
        detail = 'El procesador, la memoria, PCIe o el chipset informaron errores. Los corregidos (advertencias) apuntan a inestabilidad (overclock, temperatura, RAM, BIOS); los fatales suelen terminar en BSOD 0x124.' }
    [ordered]@{ id = 'display-tdr'; area = 'Vídeo'; log = 'System'; providers = @('Display'); ids = @(4101); status = 'WARNING'
        title = 'El driver de vídeo dejó de responder y se recuperó (Display 4101)'
        detail = 'Se ve como pantalla negra o parpadeo momentáneo. Actualiza el driver de la GPU desde la web del fabricante y revisa las temperaturas.' }
    [ordered]@{ id = 'low-memory'; area = 'Memoria'; log = 'System'; providers = @('Microsoft-Windows-Resource-Exhaustion-Detector'); ids = @(2004); status = 'WARNING'
        title = 'Windows se quedó sin memoria virtual (Resource-Exhaustion-Detector 2004)'
        detail = 'Las aplicaciones consumieron casi toda la memoria disponible. Identifica qué proceso crece (Task Manager > Memory) y revisa el archivo de paginación.' }
    [ordered]@{ id = 'wu-fail'; area = 'Windows Update'; log = 'System'; providers = @('Microsoft-Windows-WindowsUpdateClient'); ids = @(20); status = 'WARNING'
        title = 'Fallos de instalación de Windows Update (WindowsUpdateClient 20)'
        detail = 'Una o más actualizaciones no se instalaron. El diagnóstico de Windows Update muestra los códigos de error y si se instalaron después.' }
    [ordered]@{ id = 'service'; area = 'Servicios'; log = 'System'; providers = @('Service Control Manager'); ids = @(7000, 7001, 7009, 7011, 7022, 7023, 7024, 7026, 7031, 7034); status = 'WARNING'; minCount = 3
        title = 'Servicios que no arrancaron o se detuvieron inesperadamente (Service Control Manager)'
        detail = 'Si el servicio es de un programa desinstalado o de terceros, suele bastar con actualizar o reinstalar ese programa. No deshabilites servicios de Windows.' }
    [ordered]@{ id = 'app-crash'; area = 'Aplicaciones'; log = 'Application'; providers = @('Application Error'); ids = @(1000); status = 'WARNING'; minCount = 5
        title = 'Aplicaciones que se cerraron por un error (Application Error 1000)'
        detail = 'Actualiza o reinstala las aplicaciones que se repiten. Si fallan muchas aplicaciones distintas, sospecha de la RAM, el disco o los archivos de sistema (DISM y SFC).' }
    [ordered]@{ id = 'app-hang'; area = 'Aplicaciones'; log = 'Application'; providers = @('Application Hang'); ids = @(1002); status = 'WARNING'; minCount = 5
        title = 'Aplicaciones que dejaron de responder (Application Hang 1002)'
        detail = 'Bloqueos de aplicaciones. Si coinciden con disco al 100 % o poca RAM, revisa el diagnóstico PC lento.' }
)

# Eventos frecuentes que casi nunca indican un problema real (se marcan en la tabla, no generan hallazgos).
$script:ArsEventNoise = @{
    'Microsoft-Windows-DistributedCOM|10016' = 'Habitual: permisos DCOM de componentes de Windows. Microsoft indica que se puede ignorar.'
    'Microsoft-Windows-DistributedCOM|10010' = 'Habitual: un servidor DCOM tardó en registrarse. Normalmente inofensivo.'
    'Schannel|36887'                         = 'Habitual: alerta TLS recibida de un servidor remoto.'
    'Schannel|36874'                         = 'Habitual: un cliente propuso un cifrado TLS no admitido.'
    'Microsoft-Windows-Time-Service|129'     = 'No se pudo contactar con el servidor de hora (sin red en ese momento).'
    'Microsoft-Windows-Time-Service|134'     = 'No se pudo resolver el servidor de hora (sin red en ese momento).'
}

$script:ArsEventAreasChecked = @('Apagados', 'BSOD', 'Disco', 'Hardware')

function Get-ArsEventMessage($Rec, [int]$Max = 180) {
    $msg = $null
    if ($Rec.PSObject.Properties['Message'] -and $Rec.Message) { $msg = [string]$Rec.Message }
    elseif ($Rec.Source) { try { $msg = [string]$Rec.Source.Message } catch { } }
    if (-not $msg) { return '(sin descripción: el proveedor no está registrado en este equipo)' }
    $first = ($msg -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
    $first = [string]$first
    if ($first.Length -gt $Max) { $first = $first.Substring(0, $Max) + '…' }
    return $first.Trim()
}

function Format-ArsEventDate($Time) {
    if ($null -eq $Time) { return '' }
    return ([datetime]$Time).ToString('dd/MM/yyyy HH:mm')
}

function Get-ArsBugCheckCodeFromNumber($Value) {
    $n = [uint64]0
    if (-not [uint64]::TryParse([string]$Value, [ref]$n) -or $n -eq 0) { return $null }
    return ('0x{0:X8}' -f $n)
}

# "0x0000009f (0x0000000000000003, 0x...)" -> @{ Code = '0x0000009F'; Params = '...' }
function ConvertFrom-ArsBugCheckText([string]$Text) {
    if (-not $Text) { return $null }
    $m = [regex]::Match($Text, '0x([0-9a-fA-F]{1,16})')
    if (-not $m.Success) { return $null }
    $n = [Convert]::ToUInt64($m.Groups[1].Value, 16)
    if ($n -eq 0) { return $null }
    $params = ''
    $pm = [regex]::Match($Text, '\(([^)]*)\)')
    if ($pm.Success) { $params = $pm.Groups[1].Value.Trim() }
    return @{ Code = ('0x{0:X8}' -f $n); Params = $params }
}

$script:ArsBugChecks = @{
    '0x0000000A' = @('IRQL_NOT_LESS_OR_EQUAL', 'Un driver accedió a memoria no válida. Suele ser un driver defectuoso o RAM inestable.')
    '0x00000019' = @('BAD_POOL_HEADER', 'Corrupción del pool de memoria: driver o RAM.')
    '0x0000001A' = @('MEMORY_MANAGEMENT', 'Error de gestión de memoria: prueba la RAM (Windows Memory Diagnostic) y revisa los drivers.')
    '0x0000001E' = @('KMODE_EXCEPTION_NOT_HANDLED', 'Excepción no controlada en modo kernel: normalmente un driver.')
    '0x00000024' = @('NTFS_FILE_SYSTEM', 'Problema en el sistema de archivos NTFS: CHKDSK y salud del disco.')
    '0x0000003B' = @('SYSTEM_SERVICE_EXCEPTION', 'Excepción en un servicio del sistema: drivers (vídeo, antivirus) o archivos de sistema.')
    '0x0000004E' = @('PFN_LIST_CORRUPT', 'Corrupción de la lista de páginas de memoria: RAM o driver.')
    '0x00000050' = @('PAGE_FAULT_IN_NONPAGED_AREA', 'Acceso a memoria no válida: RAM, driver o antivirus.')
    '0x0000007A' = @('KERNEL_DATA_INPAGE_ERROR', 'No se pudo leer del disco una página del kernel: disco, cable o archivo de paginación.')
    '0x0000007B' = @('INACCESSIBLE_BOOT_DEVICE', 'Windows no accede al disco de arranque: modo SATA/RAID/VMD en la BIOS, driver de almacenamiento o disco.')
    '0x0000007E' = @('SYSTEM_THREAD_EXCEPTION_NOT_HANDLED', 'Un hilo del sistema generó una excepción: normalmente un driver.')
    '0x0000007F' = @('UNEXPECTED_KERNEL_MODE_TRAP', 'Trampa del procesador: hardware (RAM, CPU, overclock) o driver.')
    '0x0000009C' = @('MACHINE_CHECK_EXCEPTION', 'Error de hardware del procesador: temperatura, voltajes o componente.')
    '0x0000009F' = @('DRIVER_POWER_STATE_FAILURE', 'Un driver no gestionó bien la suspensión o la reanudación: chipset, red o vídeo.')
    '0x000000A0' = @('INTERNAL_POWER_ERROR', 'Error interno de gestión de energía.')
    '0x000000BE' = @('ATTEMPTED_WRITE_TO_READONLY_MEMORY', 'Un driver escribió en memoria de solo lectura.')
    '0x000000C2' = @('BAD_POOL_CALLER', 'Un driver usó mal la memoria del sistema.')
    '0x000000C5' = @('DRIVER_CORRUPTED_EXPOOL', 'Un driver corrompió la memoria del sistema.')
    '0x000000D1' = @('DRIVER_IRQL_NOT_LESS_OR_EQUAL', 'Un driver accedió a memoria no válida (frecuente en drivers de red, vídeo o antivirus).')
    '0x000000E2' = @('MANUALLY_INITIATED_CRASH', 'Provocado manualmente (combinación de teclado o NMI). No es una avería.')
    '0x000000ED' = @('UNMOUNTABLE_BOOT_VOLUME', 'No se pudo montar el volumen de arranque: disco o sistema de archivos.')
    '0x000000EF' = @('CRITICAL_PROCESS_DIED', 'Terminó un proceso crítico de Windows: archivos de sistema (DISM/SFC), disco o malware.')
    '0x000000F4' = @('CRITICAL_OBJECT_TERMINATION', 'Terminó un proceso crítico: a menudo el disco dejó de responder.')
    '0x000000FC' = @('ATTEMPTED_EXECUTE_OF_NOEXECUTE_MEMORY', 'Un driver intentó ejecutar código desde memoria no ejecutable.')
    '0x00000101' = @('CLOCK_WATCHDOG_TIMEOUT', 'Un núcleo del procesador dejó de responder: CPU, overclock, BIOS o temperatura.')
    '0x00000109' = @('CRITICAL_STRUCTURE_CORRUPTION', 'Se modificó una estructura crítica del kernel: driver, RAM o software que altera el kernel.')
    '0x00000116' = @('VIDEO_TDR_FAILURE', 'El driver de vídeo no se recuperó tras bloquearse: driver de la GPU, temperatura o la propia GPU.')
    '0x00000117' = @('VIDEO_TDR_TIMEOUT_DETECTED', 'El driver de vídeo dejó de responder.')
    '0x00000119' = @('VIDEO_SCHEDULER_INTERNAL_ERROR', 'Error del planificador de vídeo: driver de la GPU.')
    '0x00000124' = @('WHEA_UNCORRECTABLE_ERROR', 'Error de hardware no corregible (CPU, RAM, PCIe): temperatura, overclock, voltajes o componente defectuoso.')
    '0x0000012B' = @('FAULTY_HARDWARE_CORRUPTED_PAGE', 'Memoria con fallo de hardware: prueba la RAM.')
    '0x00000133' = @('DPC_WATCHDOG_VIOLATION', 'Un driver tardó demasiado en responder: frecuente con firmware o drivers de SSD y almacenamiento.')
    '0x00000139' = @('KERNEL_SECURITY_CHECK_FAILURE', 'Corrupción de una estructura del kernel: driver o RAM.')
    '0x0000013A' = @('KERNEL_MODE_HEAP_CORRUPTION', 'Corrupción del heap del kernel: normalmente un driver.')
    '0x0000014F' = @('PDC_WATCHDOG_TIMEOUT', 'Un componente no respondió al entrar o salir de Modern Standby: drivers o firmware.')
    '0x00000154' = @('UNEXPECTED_STORE_EXCEPTION', 'Error en el almacén de memoria comprimida: disco o RAM.')
}

function Get-ArsBugCheckInfo([string]$Code) {
    if ($script:ArsBugChecks.ContainsKey($Code)) { return @{ Name = $script:ArsBugChecks[$Code][0]; Hint = $script:ArsBugChecks[$Code][1] } }
    return @{ Name = 'Código no incluido en la tabla de ARSNET'; Hint = 'Búscalo en la documentación de Microsoft (Bug Check Code Reference).' }
}

# Estado de un detector según el número y la gravedad de sus eventos.
function Get-ArsDetectorStatus($Detector, $Records) {
    $n = @($Records).Count
    if ($n -eq 0) { return $null }
    if ($Detector.minCount -and $n -lt [int]$Detector.minCount) { return 'INFO' }
    if ($Detector.failLevel) {
        if (@($Records | Where-Object { $_.Level -ge 1 -and $_.Level -le [int]$Detector.failLevel }).Count) { return 'FAIL' }
    }
    return $Detector.status
}

# Evidencia adicional por detector (datos estructurados del evento).
function Get-ArsDetectorEvidence($Detector, $Records) {
    $recs = @($Records)
    switch ($Detector.id) {
        'kernel-power' {
            $withBc = 0; $button = 0
            foreach ($r in $recs) {
                $bc = $null
                if ($r.Data -and $r.Data['BugcheckCode']) { $bc = $r.Data['BugcheckCode'] } elseif ($r.Props.Count) { $bc = $r.Props[0] }
                if (Get-ArsBugCheckCodeFromNumber $bc) { $withBc++ }
                if ($r.Data -and $r.Data['PowerButtonTimestamp'] -and [string]$r.Data['PowerButtonTimestamp'] -ne '0') { $button++ }
            }
            $txt = "$withBc con código BugCheck (pantalla azul) · $($recs.Count - $withBc) sin BugCheck (corte de energía, botón mantenido o bloqueo total)"
            if ($button) { $txt += " · $button con el botón de encendido pulsado" }
            return $txt
        }
        'bugcheck' {
            $codes = @($recs | ForEach-Object { $x = ConvertFrom-ArsBugCheckText ($_.Props | Select-Object -First 1); if ($x) { $x.Code } } | Group-Object | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) ($((Get-ArsBugCheckInfo $_.Name).Name)) ×$($_.Count)" })
            if ($codes.Count) { return 'Códigos: ' + ($codes -join ', ') }
            return ''
        }
        { @('app-crash', 'app-hang', 'service') -contains $_ } {
            # Nombre del programa o servicio: en SCM 7009/7011 el primer dato es el tiempo de espera; 7026 trae una lista.
            $names = foreach ($x in $recs) {
                $i = $(if ($Detector.id -eq 'service' -and @(7009, 7011) -contains [int]$x.Id) { 1 } else { 0 })
                $v = $(if ($x.Props.Count -gt $i) { [string]$x.Props[$i] } else { '?' })
                foreach ($part in ($v -split '[\r\n]+')) { $p = $part.Trim(); if ($p) { $p } }
            }
            $top = @($names | Group-Object | Sort-Object Count -Descending | Select-Object -First 6 | ForEach-Object { "$($_.Name) ×$($_.Count)" })
            if ($top.Count) { return ($top -join ', ') }
            return ''
        }
        'whea' {
            $fatal = @($recs | Where-Object { $_.Level -ge 1 -and $_.Level -le 2 }).Count
            return "$fatal graves · $($recs.Count - $fatal) corregidos (advertencia)"
        }
        default { return '' }
    }
}

# Análisis puro (sin acceso al sistema): detectores, cronología por día y errores agrupados.
# $DetectorRecords: hashtable id -> registros; $Generic: registros de nivel crítico/error de System y Application.
function Get-ArsEventAnalysis([int]$Days, $DetectorRecords, $Generic) {
    $r = New-ArsResult
    $areaHits = @{}
    $detRows = New-Object System.Collections.ArrayList
    $byDay = @{}
    $worst = $null
    $order = @{ FAIL = 3; WARNING = 2; INFO = 1 }
    $parts = New-Object System.Collections.ArrayList
    foreach ($d in $script:ArsEventDetectors) {
        $recs = @($DetectorRecords[$d.id] | Where-Object { $_ })
        $st = Get-ArsDetectorStatus $d $recs
        if (-not $st) { continue }
        $areaHits[$d.area] = $true
        $sorted = @($recs | Sort-Object Time)
        $first = $sorted[0].Time; $last = $sorted[$sorted.Count - 1].Time
        $ev = "$($recs.Count) en $Days días · primera $(Format-ArsEventDate $first) · última $(Format-ArsEventDate $last)"
        $extra = Get-ArsDetectorEvidence $d $recs
        if ($extra) { $ev += " · $extra" }
        Add-ArsFinding $r $st "$($d.title): $($recs.Count)" $d.detail $ev
        [void]$detRows.Add(@($d.area, $d.title, $st, $recs.Count, (Format-ArsEventDate $first), (Format-ArsEventDate $last), $extra))
        if ($null -eq $worst -or $order[$st] -gt $order[$worst]) { $worst = $st }
        if (@('INFO') -notcontains $st) { [void]$parts.Add("$($d.area): $($recs.Count)") }
        foreach ($x in $recs) {
            $day = ([datetime]$x.Time).ToString('yyyy-MM-dd')
            if (-not $byDay.ContainsKey($day)) { $byDay[$day] = @{} }
            $byDay[$day][$d.area] = 1 + [int]$byDay[$day][$d.area]
        }
    }
    foreach ($a in $script:ArsEventAreasChecked) {
        if (-not $areaHits[$a]) {
            $t = @{ Apagados = 'Sin apagados inesperados'; BSOD = 'Sin pantallas azules (BugCheck)'; Disco = 'Sin errores de disco ni de NTFS'; Hardware = 'Sin errores de hardware (WHEA)' }[$a]
            Add-ArsFinding $r 'PASS' "$t en $Days días" '' 'Detectores por proveedor y Event ID en el registro System.'
        }
    }

    # Errores y críticos agrupados por Provider + ID
    $gen = @($Generic | Where-Object { $_ })
    $groups = @{}
    foreach ($g in $gen) {
        $k = "$($g.Log)|$($g.Provider)|$($g.Id)"
        if (-not $groups.ContainsKey($k)) { $groups[$k] = @{ log = $g.Log; provider = $g.Provider; id = $g.Id; level = $g.Level; n = 0; first = $g.Time; last = $g.Time; lastRec = $g } }
        $x = $groups[$k]
        $x.n++
        if ($g.Level -ge 1 -and ($x.level -eq 0 -or $g.Level -lt $x.level)) { $x.level = $g.Level }
        if ($g.Time -lt $x.first) { $x.first = $g.Time }
        if ($g.Time -gt $x.last) { $x.last = $g.Time; $x.lastRec = $g }
    }
    $sys = @($gen | Where-Object { $_.Log -eq 'System' }).Count
    $app = @($gen | Where-Object { $_.Log -eq 'Application' }).Count
    Add-ArsFinding $r 'INFO' "Errores y eventos críticos en $Days días: $sys en System, $app en Application ($($groups.Count) tipos distintos)" 'Windows registra muchos errores inofensivos. ARSNET destaca los que tienen un significado conocido (arriba); el resto se lista agrupado para revisarlo si coincide con el síntoma del cliente.' ''

    if ($detRows.Count) { Add-ArsTable $r 'Detectores con eventos' @('Área', 'Detector', 'Estado', 'Eventos', 'Primera', 'Última', 'Detalle') $detRows }

    if ($byDay.Count) {
        $areas = @('Apagados', 'BSOD', 'Disco', 'Hardware', 'Vídeo', 'Memoria', 'Windows Update', 'Servicios', 'Aplicaciones')
        $rows = New-Object System.Collections.ArrayList
        foreach ($day in @($byDay.Keys | Sort-Object -Descending | Select-Object -First 31)) {
            $row = @(([datetime]::ParseExact($day, 'yyyy-MM-dd', $null)).ToString('dd/MM/yyyy'))
            foreach ($a in $areas) { $v = $byDay[$day][$a]; $row += $(if ($v) { [int]$v } else { '' }) }
            [void]$rows.Add($row)
        }
        Add-ArsTable $r 'Cronología por día (para correlacionar con lo que cuenta el cliente)' (@('Día') + $areas) $rows
    }

    if ($groups.Count) {
        $rows = New-Object System.Collections.ArrayList
        foreach ($x in @($groups.Values | Sort-Object @{ Expression = { $_.n }; Descending = $true }, @{ Expression = { $_.last }; Descending = $true } | Select-Object -First 40)) {
            $lvl = @{ 1 = 'Crítico'; 2 = 'Error' }[[int]$x.level]
            if (-not $lvl) { $lvl = 'Error' }
            $note = $script:ArsEventNoise["$($x.provider)|$($x.id)"]
            [void]$rows.Add(@($x.log, $x.provider, $x.id, $lvl, $x.n, (Format-ArsEventDate $x.first), (Format-ArsEventDate $x.last), (Get-ArsEventMessage $x.lastRec), $note))
        }
        Add-ArsTable $r 'Errores y críticos agrupados por Provider + Event ID (los 40 más frecuentes)' @('Log', 'Provider', 'ID', 'Nivel', 'Veces', 'Primera', 'Última', 'Mensaje (último)', 'Nota') $rows
    }

    $hintStatus = $(if ($worst -and $worst -ne 'INFO') { $worst } else { 'PASS' })
    $hintText = $(if ($parts.Count) { "Últimos $Days días: " + ($parts -join ' · ') } else { "Sin eventos relevantes en $Days días" })
    $r.metrics.days = $Days
    $r.metrics.systemErrors = $sys
    $r.metrics.applicationErrors = $app
    $r.metrics.hints = [ordered]@{ events = [ordered]@{ status = $hintStatus; text = $hintText } }
    $r.summary = $(if ($parts.Count) { "$Days días · " + ($parts -join ' · ') } else { "$Days días · sin eventos relevantes · $sys errores en System, $app en Application" })
    return $r
}

function Invoke-DiagEventLog($Params, $JobDir) {
    $days = 7
    if ($Params -and $Params.days) { $days = [int]$Params.days }
    $since = (Get-Date).AddDays(-$days)
    $det = @{}
    foreach ($d in $script:ArsEventDetectors) {
        $list = New-Object System.Collections.ArrayList
        foreach ($p in $d.providers) {
            $f = @{ LogName = $d.log; ProviderName = $p; StartTime = $since }
            if ($d.ids) { $f.Id = $d.ids }
            foreach ($e in (Get-ArsWinEvents $f 500)) {
                if ($d.maxLevel -and $e.Level -gt [int]$d.maxLevel) { continue }
                [void]$list.Add((ConvertTo-ArsEventRecord $e -WithData:($d.id -eq 'kernel-power')))
            }
        }
        $det[$d.id] = $list
    }
    $generic = New-Object System.Collections.ArrayList
    foreach ($log in @('System', 'Application')) {
        foreach ($e in (Get-ArsWinEvents @{ LogName = $log; Level = 1, 2; StartTime = $since } 3000)) { [void]$generic.Add((ConvertTo-ArsEventRecord $e)) }
    }
    Write-ArsProgress "[ARSNET] Eventos leídos: $($generic.Count) errores/críticos; detectores: $((@($det.Values | ForEach-Object { $_.Count }) | Measure-Object -Sum).Sum)"
    return (Get-ArsEventAnalysis $days $det $generic)
}

# ------------------------------------------------------------ BSOD

function Get-ArsCrashDumpConfig {
    $out = [ordered]@{ enabled = $null; type = 'Desconocido'; minidumpDir = (Join-Path $env:SystemRoot 'Minidump'); dumpFile = (Join-Path $env:SystemRoot 'MEMORY.DMP'); autoReboot = $null }
    try {
        $c = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl' -ErrorAction Stop
        $out.enabled = [int]$c.CrashDumpEnabled
        $out.type = @{ 0 = 'Ninguno'; 1 = 'Complete memory dump'; 2 = 'Kernel memory dump'; 3 = 'Small memory dump (minidump)'; 7 = 'Automatic memory dump' }[[int]$c.CrashDumpEnabled]
        if (-not $out.type) { $out.type = "Tipo $($c.CrashDumpEnabled)" }
        if ($c.MinidumpDir) { $out.minidumpDir = [Environment]::ExpandEnvironmentVariables([string]$c.MinidumpDir) }
        if ($c.DumpFile) { $out.dumpFile = [Environment]::ExpandEnvironmentVariables([string]$c.DumpFile) }
        if ($null -ne $c.AutoReboot) { $out.autoReboot = [bool]$c.AutoReboot }
    } catch { }
    return $out
}

# Análisis puro de BSOD: eventos BugCheck (1001), Kernel-Power 41 con código y minidumps.
function Get-ArsBsodAnalysis($BugEvents, $KpEvents, $Dumps, $DumpConfig, [bool]$DumpsDenied, [int]$Days = 90) {
    $r = New-ArsResult
    $crashes = New-Object System.Collections.ArrayList
    foreach ($e in @($BugEvents | Where-Object { $_ })) {
        $bc = ConvertFrom-ArsBugCheckText ($e.Props | Select-Object -First 1)
        $dump = $(if ($e.Props.Count -gt 1) { [string]$e.Props[1] } else { '' })
        [void]$crashes.Add(@{ time = $e.Time; code = $(if ($bc) { $bc.Code } else { '?' }); params = $(if ($bc) { $bc.Params } else { '' }); dump = $dump; source = 'BugCheck 1001' })
    }
    # Kernel-Power 41 con código BugCheck que no tenga ya un evento 1001 cercano (si el volcado no se pudo escribir).
    foreach ($e in @($KpEvents | Where-Object { $_ })) {
        $raw = $null
        if ($e.Data -and $e.Data['BugcheckCode']) { $raw = $e.Data['BugcheckCode'] } elseif ($e.Props.Count) { $raw = $e.Props[0] }
        $code = Get-ArsBugCheckCodeFromNumber $raw
        if (-not $code) { continue }
        $near = @($crashes | Where-Object { [Math]::Abs((([datetime]$_.time) - ([datetime]$e.Time)).TotalMinutes) -le 15 })
        if ($near.Count) { continue }
        [void]$crashes.Add(@{ time = $e.Time; code = $code; params = ''; dump = ''; source = 'Kernel-Power 41' })
    }
    $dumpList = @($Dumps | Where-Object { $_ })

    # Configuración de volcados
    if ($null -ne $DumpConfig.enabled -and $DumpConfig.enabled -eq 0) {
        Add-ArsFinding $r 'WARNING' 'Windows no guarda volcados de memoria' 'Sin volcados no se puede analizar una pantalla azul. Actívalo en System Properties > Advanced > Startup and Recovery (Small memory dump o Automatic memory dump).' 'CrashControl\CrashDumpEnabled = 0'
    } else {
        Add-ArsFinding $r 'INFO' "Volcado de memoria configurado: $($DumpConfig.type)" '' "Minidumps en $($DumpConfig.minidumpDir)"
    }

    if ($crashes.Count -eq 0) {
        Add-ArsFinding $r 'PASS' "Sin pantallas azules registradas en $Days días" '' 'Eventos BugCheck 1001 y Kernel-Power 41 con código de detención.'
    } else {
        $top = @($crashes | Group-Object { $_.code } | Sort-Object Count -Descending)
        $ev = ($top | ForEach-Object { "$($_.Name) $((Get-ArsBugCheckInfo $_.Name).Name) ×$($_.Count)" }) -join ' · '
        $detail = 'ARSNET no determina la causa raíz: abre el minidump con WinDbg (Microsoft Store) o BlueScreenView para ver el driver implicado y actualízalo (o el BIOS). Si los códigos cambian mucho entre sí, sospecha de la RAM, la temperatura o la alimentación (Windows Memory Diagnostic).'
        Add-ArsFinding $r 'FAIL' "$($crashes.Count) pantalla(s) azul(es) en $Days días" $detail $ev
        if ($top[0].Count -ge 2) {
            $info = Get-ArsBugCheckInfo $top[0].Name
            Add-ArsFinding $r 'WARNING' "Código repetido: $($top[0].Name) $($info.Name) (×$($top[0].Count))" $info.Hint 'Orientativo: el mismo código puede tener causas distintas; confírmalo con el minidump.'
        }
    }
    if ($DumpsDenied) {
        Add-ArsFinding $r 'REQUIRES_ADMIN' 'No se pudo listar la carpeta de minidumps' 'Ejecuta ARSNET como administrador para ver los archivos .dmp.' $DumpConfig.minidumpDir
    } elseif ($dumpList.Count) {
        Add-ArsFinding $r 'INFO' "$($dumpList.Count) minidump(s) disponibles para analizar" 'Cópialos a otro equipo o ábrelos con WinDbg / BlueScreenView. Contienen datos de memoria: trátalos como información del cliente.' $DumpConfig.minidumpDir
    }

    if ($crashes.Count) {
        $rows = New-Object System.Collections.ArrayList
        foreach ($c in @($crashes | Sort-Object { $_.time } -Descending)) {
            $info = Get-ArsBugCheckInfo $c.code
            $dumpName = ''
            if ($c.dump) { $dumpName = [IO.Path]::GetFileName($c.dump) }
            if (-not $dumpName) {
                $m = @($dumpList | Where-Object { [Math]::Abs((([datetime]$_.time) - ([datetime]$c.time)).TotalMinutes) -le 15 } | Select-Object -First 1)
                if ($m.Count) { $dumpName = $m[0].name }
            }
            [void]$rows.Add(@((Format-ArsEventDate $c.time), $c.code, $info.Name, $info.Hint, $c.params, $dumpName, $c.source))
        }
        Add-ArsTable $r 'Pantallas azules (interpretación orientativa, no causa raíz)' @('Fecha', 'Código', 'Nombre', 'Orientación', 'Parámetros', 'Minidump', 'Origen') $rows
    }
    if ($dumpList.Count) {
        $rows = New-Object System.Collections.ArrayList
        foreach ($d in @($dumpList | Sort-Object { $_.time } -Descending | Select-Object -First 30)) {
            $assoc = @($crashes | Where-Object { ($_.dump -and [IO.Path]::GetFileName($_.dump) -eq $d.name) -or [Math]::Abs((([datetime]$_.time) - ([datetime]$d.time)).TotalMinutes) -le 15 } | Select-Object -First 1)
            [void]$rows.Add(@($d.name, (Format-ArsEventDate $d.time), [Math]::Round([double]$d.sizeKB), $(if ($assoc.Count) { $assoc[0].code } else { '' })))
        }
        Add-ArsTable $r 'Minidumps' @('Archivo', 'Fecha', 'Tamaño (KB)', 'BSOD asociado') $rows
    }
    $r.metrics.bsodCount = $crashes.Count
    $r.metrics.minidumps = $dumpList.Count
    $r.metrics.dumpType = $DumpConfig.type
    $r.summary = $(if ($crashes.Count) { "$($crashes.Count) BSOD en $Days días · $($dumpList.Count) minidumps" } else { "Sin BSOD en $Days días · $($dumpList.Count) minidumps" })
    return $r
}

function Invoke-DiagBsod($Params, $JobDir) {
    $days = 90
    $since = (Get-Date).AddDays(-$days)
    $bug = @(Get-ArsWinEvents @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; StartTime = $since } 200 | ForEach-Object { ConvertTo-ArsEventRecord $_ })
    $kp = @(Get-ArsWinEvents @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $since } 200 | ForEach-Object { ConvertTo-ArsEventRecord $_ -WithData })
    $cfg = Get-ArsCrashDumpConfig
    $dumps = New-Object System.Collections.ArrayList
    $denied = $false
    if (Test-Path -LiteralPath $cfg.minidumpDir) {
        try {
            foreach ($f in @(Get-ChildItem -LiteralPath $cfg.minidumpDir -Filter '*.dmp' -File -ErrorAction Stop)) {
                [void]$dumps.Add(@{ name = $f.Name; time = $f.LastWriteTime; sizeKB = $f.Length / 1KB })
            }
        } catch [System.UnauthorizedAccessException] { $denied = $true }
        catch { if ($_.Exception -is [System.UnauthorizedAccessException] -or [string]$_.FullyQualifiedErrorId -like '*UnauthorizedAccess*') { $denied = $true } }
    }
    $r = Get-ArsBsodAnalysis $bug $kp $dumps $cfg $denied $days
    try {
        if (Test-Path -LiteralPath $cfg.dumpFile) {
            $m = Get-Item -LiteralPath $cfg.dumpFile -ErrorAction Stop
            Add-ArsFinding $r 'INFO' "Volcado completo presente: $([IO.Path]::GetFileName($cfg.dumpFile))" 'Ocupa espacio en disco. Se puede borrar con Disk Cleanup (System error memory dump files) una vez analizado.' "$(Format-ArsEventDate $m.LastWriteTime) · $([Math]::Round($m.Length / 1GB, 2)) GB"
        }
    } catch { }
    return $r
}

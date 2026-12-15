# ARSNET - asistente "PC lento" por síntoma (general, CPU, RAM, disco, arranque, temperatura). Solo lectura:
# mide durante unos segundos, muestra los procesos que más consumen y explica qué revisar. No cierra procesos.

$script:ArsKnownProcesses = @{
    'msmpeng'                = 'Microsoft Defender analizando. Suele ser temporal; si es constante, revisa las exclusiones y los análisis programados (nunca lo desactives).'
    'mssense'                = 'Microsoft Defender for Endpoint (equipo de empresa).'
    'searchindexer'          = 'Windows Search indexando archivos. Es normal tras copiar muchos archivos o una actualización; baja al terminar.'
    'searchhost'             = 'Búsqueda de Windows (interfaz).'
    'tiworker'               = 'Windows Modules Installer: instalando o preparando actualizaciones. Espera a que termine y reinicia.'
    'trustedinstaller'       = 'Windows Modules Installer (actualizaciones). Espera a que termine.'
    'wuauclt'                = 'Windows Update.'
    'usocoreworker'          = 'Windows Update (Update Orchestrator).'
    'compattelrunner'        = 'Telemetría de compatibilidad de Windows: tarea programada temporal.'
    'svchost'                = 'Host de servicios de Windows: identifica el servicio en Task Manager > Details > Go to service(s), o en Resource Monitor.'
    'system'                 = 'Kernel y drivers. Uso alto continuado suele indicar un driver o un disco con problemas: revisa Device Manager y el estado del disco.'
    'memory compression'     = 'Compresión de memoria de Windows: indica que falta RAM para la carga actual.'
    'dwm'                    = 'Desktop Window Manager (gráficos del escritorio). Si es alto, revisa el driver de vídeo.'
    'audiodg'                = 'Audio de Windows: mejoras de audio o driver de sonido.'
    'wmiprvse'               = 'WMI: algún programa (o ARSNET durante el diagnóstico) consulta información del sistema.'
    'antimalware service executable' = 'Microsoft Defender analizando.'
    'onedrive'               = 'OneDrive sincronizando archivos.'
    'msedgewebview2'         = 'Componente web de Edge usado por otras aplicaciones (Teams, Widgets, Outlook…).'
    'explorer'               = 'Explorador de Windows. Si consume mucho, revisa extensiones del menú contextual o unidades de red caídas.'
}

# Muestra de procesos: pid, nombre, segundos de CPU, memoria privada/working set y bytes de E/S acumulados.
function Get-ArsProcessSample {
    $io = @{}
    try {
        foreach ($w in @(Get-CimInstance Win32_Process -Property ProcessId, ReadTransferCount, WriteTransferCount, OtherTransferCount -ErrorAction Stop)) {
            $io[[int]$w.ProcessId] = [double]$w.ReadTransferCount + [double]$w.WriteTransferCount
        }
    } catch { }
    $list = New-Object System.Collections.ArrayList
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        if ($p.Id -eq 0 -or $p.Id -eq $PID) { continue }
        $cpu = $null; try { $cpu = $p.CPU } catch { }
        [void]$list.Add(@{ pid = $p.Id; name = [string]$p.ProcessName; cpu = $cpu; ws = [double]$p.WorkingSet64; priv = [double]$p.PrivateMemorySize64; io = $io[[int]$p.Id] })
    }
    return @{ at = Get-Date; items = $list }
}

# Pura: compara dos muestras y agrega por nombre de proceso. CPU % sobre la capacidad total del equipo.
function Get-ArsProcessUsage($Before, $After, [double]$Seconds, [int]$Logical) {
    if ($Seconds -le 0) { $Seconds = 1 }
    if ($Logical -le 0) { $Logical = 1 }
    $prev = @{}
    foreach ($b in @($Before)) { $prev[[int]$b.pid] = $b }
    $agg = @{}
    foreach ($a in @($After)) {
        $key = ([string]$a.name).ToLowerInvariant()
        if (-not $agg.ContainsKey($key)) { $agg[$key] = @{ name = [string]$a.name; count = 0; cpuSec = 0.0; ws = 0.0; priv = 0.0; ioBytes = 0.0 } }
        $g = $agg[$key]
        $g.count++
        $g.ws += [double]$a.ws
        $g.priv += [double]$a.priv
        $b = $prev[[int]$a.pid]
        if ($b) {
            if ($null -ne $a.cpu -and $null -ne $b.cpu) { $d = [double]$a.cpu - [double]$b.cpu; if ($d -gt 0) { $g.cpuSec += $d } }
            if ($null -ne $a.io -and $null -ne $b.io) { $d = [double]$a.io - [double]$b.io; if ($d -gt 0) { $g.ioBytes += $d } }
        }
    }
    $out = New-Object System.Collections.ArrayList
    foreach ($g in $agg.Values) {
        [void]$out.Add([pscustomobject]@{
                name   = $g.name
                count  = $g.count
                cpuPct = [Math]::Round(100 * $g.cpuSec / $Seconds / $Logical, 1)
                memMB  = [Math]::Round($g.ws / 1MB)
                privMB = [Math]::Round($g.priv / 1MB)
                ioMBs  = [Math]::Round($g.ioBytes / $Seconds / 1MB, 2)
            })
    }
    return , $out
}

function Get-ArsProcessNote([string]$Name) {
    $n = $Name.ToLowerInvariant()
    if ($script:ArsKnownProcesses.ContainsKey($n)) { return $script:ArsKnownProcesses[$n] }
    if ($n -eq 'powershell') { return 'Incluye a ARSNET mientras diagnostica.' }
    return ''
}

function Get-ArsPerfAverage([string]$Class, [string]$Filter, [string[]]$Props, [int]$Samples = 3, [int]$DelayMs = 700) {
    $acc = @{}
    $n = 0
    for ($i = 0; $i -lt $Samples; $i++) {
        try {
            $o = @(Get-CimInstance -ClassName $Class -Filter $Filter -ErrorAction Stop)[0]
            if ($o) { foreach ($p in $Props) { $acc[$p] = [double]$acc[$p] + [double]$o.$p }; $n++ }
        } catch { }
        if ($i -lt $Samples - 1) { Start-Sleep -Milliseconds $DelayMs }
    }
    if ($n -eq 0) { return $null }
    $res = @{}
    foreach ($p in $Props) { $res[$p] = [double]$acc[$p] / $n }
    return $res
}

# Pura: reglas de rendimiento a partir de las mediciones. Devuelve hallazgos @(status, title, detail, evidence).
function Get-ArsSlowPcFindings($M, [string]$Symptom) {
    $f = New-Object System.Collections.ArrayList
    function Add-F($s, $t, $d, $e) { [void]$f.Add(@($s, $t, $d, $e)) }
    $all = ($Symptom -eq 'general')

    # CPU
    if ($all -or @('cpu', 'heat') -contains $Symptom) {
        if ($null -ne $M.cpuLoad) {
            $ev = "Uso medio de CPU $($M.cpuLoad) % durante la medición · umbral WARNING ≥ 80 %"
            if ($M.cpuLoad -ge 80) { Add-F 'WARNING' "CPU muy ocupada: $($M.cpuLoad) %" 'Revisa los procesos con más CPU en la tabla. Si es un proceso de Windows (actualizaciones, indexación, Defender), suele ser temporal.' $ev }
            else { Add-F 'PASS' "Uso de CPU: $($M.cpuLoad) %" '' $ev }
        }
        if ($null -ne $M.cpuFreqPct) {
            $ev = "Frecuencia actual $([Math]::Round($M.cpuFreqPct)) % de la máxima · uso $($M.cpuLoad) % · umbral < 60 % con carga ≥ 50 %"
            if ($M.cpuFreqPct -lt 60 -and $M.cpuLoad -ge 50) { Add-F 'WARNING' 'La CPU funciona por debajo de su frecuencia con carga' 'Posible limitación térmica (polvo, ventilador, pasta térmica) o por energía (modo ahorro, cargador de baja potencia). Revisa la limpieza física y el plan de energía.' $ev }
            elseif ($Symptom -eq 'heat') { Add-F 'INFO' "Frecuencia de la CPU: $([Math]::Round($M.cpuFreqPct)) % de la máxima" 'Sin carga es normal que baje para ahorrar energía.' $ev }
        }
        $top = @($M.processes | Sort-Object cpuPct -Descending | Select-Object -First 1)
        if ($top.Count -and $top[0].cpuPct -ge 25) {
            $note = Get-ArsProcessNote $top[0].name
            Add-F 'WARNING' "Proceso con mucha CPU: $($top[0].name) ($($top[0].cpuPct) %)" $(if ($note) { $note } else { 'Comprueba qué es (editor, ubicación) y si el cliente lo necesita. ARSNET no cierra procesos.' }) "Porcentaje sobre el total del equipo ($($M.logical) procesadores lógicos) · umbral ≥ 25 %"
        }
    }

    # Memoria
    if ($all -or $Symptom -eq 'ram') {
        if ($null -ne $M.ramUsedPct) {
            $ev = "RAM en uso $($M.ramUsedPct) % de $($M.ramTotalGB) GB · umbral WARNING ≥ 90 %"
            if ($M.ramUsedPct -ge 90) { Add-F 'WARNING' "Memoria casi llena: $($M.ramUsedPct) %" 'Windows usa el disco como memoria y todo se ralentiza. Cierra programas que no se usen, revisa los programas al inicio y, si es habitual, valora ampliar la RAM.' $ev }
            elseif ($M.ramUsedPct -ge 80) { Add-F 'INFO' "Memoria en uso: $($M.ramUsedPct) %" 'Uso alto pero tolerable.' $ev }
            else { Add-F 'PASS' "Memoria en uso: $($M.ramUsedPct) %" '' $ev }
        }
        if ($null -ne $M.commitPct -and $M.commitPct -ge 90) { Add-F 'WARNING' "Memoria comprometida al $([Math]::Round($M.commitPct)) % del límite" 'El sistema está cerca de quedarse sin memoria virtual: pueden fallar programas. Revisa el archivo de paginación (gestionado por el sistema) y la RAM.' "Committed $($M.commitGB) GB de $($M.commitLimitGB) GB" }
        if ($M.ramTotalGB -and $M.ramTotalGB -lt 7.5) { Add-F 'WARNING' "Solo $($M.ramTotalGB) GB de RAM" 'Para Windows 10/11 con navegador y ofimática se recomiendan al menos 8 GB.' 'umbral < 8 GB' }
        if ($M.pagefileNone) { Add-F 'WARNING' 'No hay archivo de paginación' 'Sin pagefile, Windows puede cerrar programas al llenarse la RAM. Configúralo como "System managed size" con el cliente.' 'Win32_PageFileUsage vacío' }
        $top = @($M.processes | Sort-Object memMB -Descending | Select-Object -First 1)
        if ($top.Count -and $M.ramTotalGB -and $top[0].memMB -ge ($M.ramTotalGB * 1024 * 0.3)) {
            $note = Get-ArsProcessNote $top[0].name
            Add-F 'INFO' "Proceso con mucha memoria: $($top[0].name) ($([Math]::Round($top[0].memMB / 1024, 1)) GB)" $(if ($note) { $note } else { 'Navegadores con muchas pestañas o programas abiertos mucho tiempo acumulan memoria: ciérralos y vuelve a abrirlos.' }) "$($top[0].count) instancia(s) · umbral ≥ 30 % de la RAM"
        }
    }

    # Disco
    if ($all -or $Symptom -eq 'disk' -or $Symptom -eq 'boot') {
        if ($null -ne $M.diskActivePct) {
            $lat = $(if ($null -ne $M.diskLatencyMs) { " · latencia media $($M.diskLatencyMs) ms" } else { '' })
            $ev = "Disco activo $($M.diskActivePct) %$lat · umbral WARNING ≥ 90 % o latencia ≥ 50 ms"
            if ($M.diskActivePct -ge 90 -or ($null -ne $M.diskLatencyMs -and $M.diskLatencyMs -ge 50)) { Add-F 'WARNING' "Disco saturado: $($M.diskActivePct) % de actividad" 'Mira los procesos con más disco. En HDD es frecuente (actualizaciones, antivirus, indexación); un SSD lo resuelve. Revisa también el estado SMART en Hardware.' $ev }
            else { Add-F 'PASS' "Actividad de disco: $($M.diskActivePct) %" '' $ev }
        }
        if ($M.systemMedia -eq 'HDD') { Add-F 'WARNING' 'Windows está en un disco duro mecánico (HDD)' 'Es la causa más habitual de lentitud en Windows 10/11. Cambiar a SSD es la mejora más notable.' 'MediaType HDD (Get-PhysicalDisk)' }
        if ($null -ne $M.sysFreePct -and $M.sysFreePct -lt 10) { Add-F 'WARNING' "Poco espacio libre en $($M.sysDrive): $($M.sysFreePct) %" 'Con menos del 10 % libre, Windows se ralentiza y las actualizaciones fallan. Libera espacio (Disk Cleanup, Storage Sense, archivos del cliente).' 'umbral < 10 %' }
    }

    # Arranque
    if ($all -or $Symptom -eq 'boot') {
        if ($null -ne $M.startupEnabled) {
            $ev = "$($M.startupEnabled) programas activos al inicio · umbral WARNING > 15"
            if ($M.startupEnabled -gt 15) { Add-F 'WARNING' "Muchos programas al inicio: $($M.startupEnabled)" 'Ejecuta el diagnóstico de Startup y deshabilita con el cliente los que no necesite (Task Manager > Startup apps).' $ev }
            else { Add-F 'PASS' "Programas al inicio: $($M.startupEnabled)" '' $ev }
        }
        if ($null -ne $M.bootMs) {
            $s = [Math]::Round($M.bootMs / 1000)
            $ev = "Último arranque medido por Windows: $s s (evento 100 de Diagnostics-Performance) · umbral WARNING > 90 s"
            if ($s -gt 90) { Add-F 'WARNING' "Arranque lento: $s s" 'Revisa programas al inicio, servicios de terceros y el tipo de disco.' $ev }
            else { Add-F 'INFO' "Duración del arranque: $s s" '' $ev }
        }
        if ($M.fastStartup -eq $true) { Add-F 'INFO' 'Fast Startup activado' 'Al apagar no se reinicia el kernel: los problemas pueden persistir entre apagados. Para pruebas usa Restart. Desactívalo solo si da problemas (Control Panel > Power Options).' 'HiberbootEnabled = 1' }
    }
    if ($all -or @('boot', 'ram', 'cpu') -contains $Symptom) {
        if ($null -ne $M.uptimeDays -and $M.uptimeDays -ge 7) { Add-F 'INFO' "El equipo lleva $([Math]::Floor($M.uptimeDays)) días sin reiniciar" 'Reiniciar (Restart, no Shut down con Fast Startup) libera memoria y completa actualizaciones.' 'umbral ≥ 7 días' }
    }

    # Energía / temperatura
    if ($all -or @('heat', 'cpu') -contains $Symptom) {
        if ($M.powerPlan -and $M.powerPlan -match 'saver|ahorro') { Add-F 'INFO' "Plan de energía: $($M.powerPlan)" 'Limita el rendimiento. Usa Balanced salvo que el cliente prefiera autonomía.' 'powercfg /getactivescheme' }
        if ($M.onBattery -eq $true) { Add-F 'INFO' 'El portátil funciona con batería' 'Windows reduce el rendimiento con batería. Repite la prueba con el cargador conectado.' '' }
        if ($null -ne $M.acpiTempC) {
            $ev = "Zona térmica ACPI: $($M.acpiTempC) °C (lectura del firmware, aproximada) · umbral WARNING ≥ 85 °C"
            if ($M.acpiTempC -ge 85) { Add-F 'WARNING' "Temperatura alta: $($M.acpiTempC) °C" 'Limpia ventiladores y rejillas, revisa la pasta térmica y usa el equipo sobre superficie dura.' $ev }
            else { Add-F 'INFO' "Temperatura ACPI: $($M.acpiTempC) °C" '' $ev }
        }
    }
    if ($Symptom -eq 'heat') {
        Add-F 'INFO' 'Temperaturas de CPU/GPU no disponibles sin herramienta' 'Usa el software del fabricante o HWiNFO para ver las temperaturas reales. Revisa el checklist de limpieza física (precauciones ESD).' ''
    }
    return , $f
}

function Get-ArsSlowPcNextSteps([string]$Symptom) {
    $s = New-Object System.Collections.ArrayList
    function Add-S($t, $a) { [void]$s.Add([ordered]@{ text = $t; action = $a }) }
    switch ($Symptom) {
        'cpu' { Add-S 'Revisa los programas al inicio y servicios de terceros' 'diag_startup'; Add-S 'Comprueba el antivirus y posibles amenazas' 'diag_security' }
        'ram' { Add-S 'Revisa los programas al inicio' 'diag_startup'; Add-S 'Revisa el software instalado (optimizadores, programas no deseados)' 'diag_software'; Add-S 'Revisa la RAM instalada y las ranuras' 'diag_hardware' }
        'disk' { Add-S 'Revisa el estado del disco (SMART) y el tipo de disco' 'diag_hardware'; Add-S 'Busca errores de disco en los eventos' 'diag_events' }
        'boot' { Add-S 'Revisa los programas al inicio con firma' 'diag_startup'; Add-S 'Busca servicios que fallan al arrancar' 'diag_events'; Add-S 'Comprueba actualizaciones pendientes' 'diag_update' }
        'heat' { Add-S 'Revisa el estado de la batería y el plan de energía' 'diag_battery'; Add-S 'Busca errores de hardware (WHEA) y apagados inesperados' 'diag_events' }
        default { Add-S 'Analiza los registros de eventos' 'diag_events'; Add-S 'Revisa los programas al inicio' 'diag_startup'; Add-S 'Comprueba la seguridad (antivirus, amenazas)' 'diag_security'; Add-S 'Comprueba Windows Update' 'diag_update' }
    }
    return , $s
}

function Invoke-DiagSlowPc($Params, $JobDir) {
    $symptom = 'general'
    if ($Params -and $Params.symptom) { $symptom = [string]$Params.symptom }
    $labels = @{ general = 'Lentitud general'; cpu = 'CPU alta'; ram = 'Memoria llena'; disk = 'Disco al 100 %'; boot = 'Inicio lento'; heat = 'Sobrecalentamiento' }
    $r = New-ArsResult
    Write-ArsProgress "[ARSNET] Síntoma: $($labels[$symptom]). Midiendo durante unos segundos…"

    $os = Get-CimInstance Win32_OperatingSystem
    $cpu = @(Get-CimInstance Win32_Processor)
    $logical = [int](($cpu | Measure-Object NumberOfLogicalProcessors -Sum).Sum)

    $s0 = Get-ArsProcessSample
    $cpuLoad = Get-ArsCpuLoad 4
    $perfProc = Get-ArsPerfAverage 'Win32_PerfFormattedData_Counters_ProcessorInformation' "Name='_Total'" @('PercentofMaximumFrequency') 2 400
    $disk = Get-ArsPerfAverage 'Win32_PerfFormattedData_PerfDisk_PhysicalDisk' "Name='_Total'" @('PercentIdleTime', 'AvgDisksecPerTransfer', 'CurrentDiskQueueLength') 3 500
    $s1 = Get-ArsProcessSample
    $seconds = ($s1.at - $s0.at).TotalSeconds
    $procs = Get-ArsProcessUsage $s0.items $s1.items $seconds $logical

    $mem = $null; try { $mem = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -ErrorAction Stop } catch { }
    $pf = @(); try { $pf = @(Get-CimInstance Win32_PageFileUsage -ErrorAction Stop) } catch { }
    $ld = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    $sysMedia = $null
    try {
        $num = Get-ArsSystemDiskNumber
        if ($null -ne $num) { $sysMedia = [string](@(Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$num })[0].MediaType) }
    } catch { }
    $plan = Get-ArsActivePowerPlan
    $onBattery = $null
    try { $b = @(Get-CimInstance Win32_Battery -ErrorAction Stop); if ($b.Count) { $onBattery = ([int]$b[0].BatteryStatus -eq 1) } } catch { }
    $acpi = $null
    if ($script:ArsIsAdmin) {
        try { $z = @(Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop | Where-Object { $_.CurrentTemperature -gt 2732 }); if ($z.Count) { $acpi = [Math]::Round((($z | Measure-Object CurrentTemperature -Maximum).Maximum - 2732) / 10, 1) } } catch { }
    }
    $fast = $null
    try { $fast = ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -ErrorAction Stop).HiberbootEnabled -eq 1) } catch { }
    $startupEnabled = $null; $bootMs = $null
    if (@('general', 'boot') -contains $symptom) {
        try { $startupEnabled = @((Get-ArsStartupEntries -NoSignature) | Where-Object { $_.enabled -ne $false }).Count } catch { }
        try {
            $ev = @(Get-ArsWinEvents @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } 1)
            if ($ev.Count) { $rec = ConvertTo-ArsEventRecord $ev[0] -WithData; if ($rec.Data -and $rec.Data['BootTime']) { $bootMs = [double]$rec.Data['BootTime'] } }
        } catch { }
    }

    $ramTotalGB = [Math]::Round([double]$os.TotalVisibleMemorySize / 1MB, 1)
    $m = @{
        logical       = $logical
        cpuLoad       = $cpuLoad
        cpuFreqPct    = $(if ($perfProc) { $perfProc.PercentofMaximumFrequency } else { $null })
        ramTotalGB    = $ramTotalGB
        ramUsedPct    = [Math]::Round(100 * (1 - [double]$os.FreePhysicalMemory / [double]$os.TotalVisibleMemorySize), 1)
        commitPct     = $(if ($mem) { [double]$mem.PercentCommittedBytesInUse } else { $null })
        commitGB      = $(if ($mem) { [Math]::Round([double]$mem.CommittedBytes / 1GB, 1) } else { $null })
        commitLimitGB = $(if ($mem) { [Math]::Round([double]$mem.CommitLimit / 1GB, 1) } else { $null })
        pagefileNone  = ($pf.Count -eq 0)
        diskActivePct = $(if ($disk) { [Math]::Round([Math]::Max(0, 100 - $disk.PercentIdleTime), 1) } else { $null })
        diskLatencyMs = $(if ($disk) { [Math]::Round($disk.AvgDisksecPerTransfer * 1000, 1) } else { $null })
        systemMedia   = $sysMedia
        sysDrive      = $env:SystemDrive
        sysFreePct    = $(if ($ld.Size) { [Math]::Round(100 * [double]$ld.FreeSpace / [double]$ld.Size, 1) } else { $null })
        startupEnabled = $startupEnabled
        bootMs        = $bootMs
        fastStartup   = $fast
        uptimeDays    = [Math]::Round(((Get-Date) - $os.LastBootUpTime).TotalDays, 1)
        powerPlan     = $(if ($plan) { $plan.name } else { $null })
        onBattery     = $onBattery
        acpiTempC     = $acpi
        processes     = $procs
    }
    foreach ($x in (Get-ArsSlowPcFindings $m $symptom)) { Add-ArsFinding $r $x[0] $x[1] $x[2] $x[3] }

    $mk = { param($list) @($list | ForEach-Object { , @($_.name, $_.count, $_.cpuPct, $_.memMB, $_.ioMBs, (Get-ArsProcessNote $_.name)) }) }
    $cols = @('Proceso', 'Instancias', 'CPU %', 'Memoria (MB)', 'Disco (MB/s)', 'Nota')
    $order = @{ general = @('cpu', 'mem', 'io'); cpu = @('cpu', 'mem'); heat = @('cpu'); ram = @('mem', 'cpu'); disk = @('io', 'cpu'); boot = @('cpu', 'io') }[$symptom]
    foreach ($k in $order) {
        switch ($k) {
            'cpu' { Add-ArsTable $r 'Procesos con más CPU' $cols (& $mk @($procs | Sort-Object cpuPct -Descending | Select-Object -First 10)) }
            'mem' { Add-ArsTable $r 'Procesos con más memoria' $cols (& $mk @($procs | Sort-Object memMB -Descending | Select-Object -First 10)) }
            'io' { Add-ArsTable $r 'Procesos con más disco' $cols (& $mk @($procs | Sort-Object ioMBs -Descending | Select-Object -First 10)) }
        }
    }
    $info = New-Object System.Collections.ArrayList
    [void]$info.Add(@('Síntoma', $labels[$symptom]))
    [void]$info.Add(@('Medición', "$([Math]::Round($seconds, 1)) s"))
    [void]$info.Add(@('CPU', "$cpuLoad % · frecuencia $(if ($null -ne $m.cpuFreqPct) { "$([Math]::Round($m.cpuFreqPct)) %" } else { '—' }) de la máxima · $logical procesadores lógicos"))
    [void]$info.Add(@('Memoria', "$($m.ramUsedPct) % de $ramTotalGB GB$(if ($null -ne $m.commitPct) { " · commit $([Math]::Round($m.commitPct)) %" })"))
    [void]$info.Add(@('Disco', "$(if ($null -ne $m.diskActivePct) { "$($m.diskActivePct) % activo · $($m.diskLatencyMs) ms" } else { '—' }) · $(if ($sysMedia) { $sysMedia } else { 'tipo desconocido' })"))
    [void]$info.Add(@('Plan de energía', $(if ($m.powerPlan) { $m.powerPlan } else { '—' })))
    [void]$info.Add(@('Sin reiniciar', "$($m.uptimeDays) días"))
    Add-ArsTable $r 'Mediciones' @('Elemento', 'Valor') $info
    Add-ArsFinding $r 'INFO' 'ARSNET no cierra procesos ni cambia la configuración' 'Las mediciones son de este momento: si la lentitud es intermitente, repite la prueba cuando ocurra.' ''

    $r.metrics.symptom = $symptom
    $r.metrics.nextSteps = Get-ArsSlowPcNextSteps $symptom
    $r.metrics.cpuLoad = $cpuLoad
    $r.metrics.ramUsedPct = $m.ramUsedPct
    $r.metrics.diskActivePct = $m.diskActivePct
    $r.summary = "$($labels[$symptom]) · CPU $cpuLoad % · RAM $($m.ramUsedPct) % · disco $(if ($null -ne $m.diskActivePct) { "$($m.diskActivePct) %" } else { '—' })"
    return $r
}

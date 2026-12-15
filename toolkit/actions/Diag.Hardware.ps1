# ARSNET - Hardware (equipo, CPU, RAM, GPU, discos, volúmenes, Device Manager) y batería. Solo lectura.
# SMART detallado (temperatura, desgaste, errores) requiere administrador. Las temperaturas de CPU/GPU no se leen
# sin herramientas externas: diag_temps (al final) usa el WMI de LibreHardwareMonitor/OpenHardwareMonitor (tools\).

$script:ArsMemoryTypes = @{ 20 = 'DDR'; 21 = 'DDR2'; 22 = 'DDR2 FB-DIMM'; 24 = 'DDR3'; 26 = 'DDR4'; 27 = 'LPDDR'; 28 = 'LPDDR2'; 29 = 'LPDDR3'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }

$script:ArsPnpErrors = @{
    1 = 'No está configurado correctamente'; 3 = 'El driver puede estar dañado o falta memoria'; 10 = 'El dispositivo no puede iniciar'
    12 = 'No hay recursos suficientes libres'; 14 = 'Requiere reiniciar el equipo'; 18 = 'Hay que reinstalar el driver'
    19 = 'Configuración del registro dañada'; 21 = 'Windows está quitando el dispositivo'; 22 = 'Deshabilitado'
    24 = 'No está presente o no funciona correctamente'; 28 = 'Drivers no instalados'; 29 = 'Deshabilitado por el firmware'
    31 = 'No funciona correctamente (Windows no puede cargar el driver)'; 32 = 'El servicio del driver está deshabilitado'
    37 = 'El driver falló al inicializarse'; 38 = 'El driver no se puede cargar (ya hay una instancia anterior)'
    39 = 'El driver no se puede cargar (dañado o falta)'; 40 = 'Información del servicio del driver incorrecta'
    41 = 'El driver se cargó pero no encuentra el hardware'; 43 = 'Windows lo detuvo porque informó problemas'
    44 = 'Una aplicación o servicio lo apagó'; 45 = 'No está conectado'; 47 = 'Preparado para extracción segura'
    48 = 'Driver bloqueado por problemas conocidos'; 49 = 'El registro del sistema es demasiado grande'; 52 = 'No se pudo verificar la firma digital del driver'
}

# Pura: estado de un dispositivo con error en Device Manager.
function Get-ArsPnpErrorStatus([int]$Code) {
    if ($Code -eq 0) { return 'PASS' }
    if (@(22, 45, 47) -contains $Code) { return 'INFO' }
    return 'WARNING'
}

# Pura: reglas SMART (Get-StorageReliabilityCounter). Wear = % de vida consumida.
function Get-ArsDiskSmartFindings($Counter) {
    $out = New-Object System.Collections.ArrayList
    if ($null -eq $Counter) { return , $out }
    if ($null -ne $Counter.Wear -and [int]$Counter.Wear -ge 95) { [void]$out.Add(@('FAIL', "Desgaste del SSD: $($Counter.Wear) %", 'El SSD está al final de su vida útil: haz backup y planifica el reemplazo.', 'umbral FAIL ≥ 95 %')) }
    elseif ($null -ne $Counter.Wear -and [int]$Counter.Wear -ge 80) { [void]$out.Add(@('WARNING', "Desgaste del SSD: $($Counter.Wear) %", 'Vigila el SSD y mantén backups al día.', 'umbral WARNING ≥ 80 %')) }
    $unc = [int64]0
    foreach ($k in @('ReadErrorsUncorrected', 'WriteErrorsUncorrected')) { if ($null -ne $Counter.$k) { $unc += [int64]$Counter.$k } }
    if ($unc -gt 0) { [void]$out.Add(@('WARNING', "Errores no corregidos en el disco: $unc", 'Haz backup y vigila el disco; si aumentan, reemplázalo.', 'ReadErrorsUncorrected + WriteErrorsUncorrected > 0')) }
    if ($null -ne $Counter.Temperature -and [int]$Counter.Temperature -gt 0) {
        $t = [int]$Counter.Temperature
        if ($t -ge 70) { [void]$out.Add(@('WARNING', "Temperatura del disco: $t °C", 'Temperatura alta: revisa la ventilación y la limpieza.', 'umbral WARNING ≥ 70 °C (lectura puntual)')) }
    }
    return , $out
}

# Pura: salud de batería = capacidad completa / capacidad de diseño.
function Get-ArsBatteryHealth($Design, $Full) {
    $d = 0.0; $f = 0.0
    if (-not [double]::TryParse([string]$Design, [ref]$d) -or -not [double]::TryParse([string]$Full, [ref]$f) -or $d -le 0 -or $f -le 0) {
        return @{ status = 'NOT_AVAILABLE'; pct = $null; text = 'La batería no informa su capacidad de diseño o de carga completa.' }
    }
    $pct = [Math]::Round(100 * $f / $d, 1)
    $ev = "Carga completa $([Math]::Round($f)) mWh de $([Math]::Round($d)) mWh de diseño = $pct % · umbral PASS ≥ 80 %, WARNING 60–80 %, FAIL < 60 %"
    if ($pct -ge 80) { return @{ status = 'PASS'; pct = $pct; text = $ev } }
    if ($pct -ge 60) { return @{ status = 'WARNING'; pct = $pct; text = $ev } }
    return @{ status = 'FAIL'; pct = $pct; text = $ev }
}

function Get-ArsSystemDiskNumber {
    try { return [int](Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop | Select-Object -First 1).DiskNumber } catch { return $null }
}

function Invoke-DiagHardware($Params, $JobDir) {
    $r = New-ArsResult
    $cs = Get-CimInstance Win32_ComputerSystem
    $bios = $null; try { $bios = Get-CimInstance Win32_BIOS -ErrorAction Stop } catch { }
    $base = $null; try { $base = Get-CimInstance Win32_BaseBoard -ErrorAction Stop } catch { }
    $cpu = @(Get-CimInstance Win32_Processor)
    $fw = [Environment]::GetEnvironmentVariable('firmware_type')

    $sys = New-Object System.Collections.ArrayList
    [void]$sys.Add(@('Fabricante / modelo', "$($cs.Manufacturer) $($cs.Model)"))
    if ($base) { [void]$sys.Add(@('Placa base', "$($base.Manufacturer) $($base.Product)")) }
    if ($bios) {
        [void]$sys.Add(@('Serial (BIOS)', ([string]$bios.SerialNumber).Trim()))
        [void]$sys.Add(@('BIOS / UEFI', "$($bios.SMBIOSBIOSVersion) · $(if ($bios.ReleaseDate) { ([datetime]$bios.ReleaseDate).ToString('dd/MM/yyyy') } else { '—' }) · $fw"))
    }
    [void]$sys.Add(@('Procesador', "$(([string]$cpu[0].Name).Trim()) · $(($cpu | Measure-Object NumberOfCores -Sum).Sum) núcleos / $(($cpu | Measure-Object NumberOfLogicalProcessors -Sum).Sum) hilos · $($cpu[0].MaxClockSpeed) MHz"))
    [void]$sys.Add(@('Virtualización (firmware)', $(if ($cpu[0].VirtualizationFirmwareEnabled) { 'Activada' } else { 'Desactivada o no informada' })))
    if ($bios -and $bios.ReleaseDate) {
        $age = ((Get-Date) - [datetime]$bios.ReleaseDate).TotalDays / 365
        if ($age -ge 3) { Add-ArsFinding $r 'INFO' "BIOS/UEFI de hace $([Math]::Floor($age)) años" 'Revisa en la web del fabricante si hay una versión más reciente (corrige estabilidad y seguridad). Actualiza solo con el cargador conectado y la clave de BitLocker a mano.' "$($bios.SMBIOSBIOSVersion) · $(([datetime]$bios.ReleaseDate).ToString('dd/MM/yyyy')) · referencia ≥ 3 años" }
    }

    # RAM
    $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $arr = @(Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Where-Object { $_.Use -eq 3 -or $null -eq $_.Use })
    $slots = [int](($arr | Measure-Object MemoryDevices -Sum).Sum)
    $totalGB = [Math]::Round((($mods | Measure-Object Capacity -Sum).Sum) / 1GB, 1)
    if ($mods.Count) {
        $rows = New-Object System.Collections.ArrayList
        foreach ($m in $mods) {
            $type = $script:ArsMemoryTypes[[int]$m.SMBIOSMemoryType]
            if (-not $type) { $type = "Tipo $($m.SMBIOSMemoryType)" }
            [void]$rows.Add(@([string]$m.DeviceLocator, "$([Math]::Round($m.Capacity / 1GB, 1)) GB", $type, $m.Speed, $m.ConfiguredClockSpeed, ([string]$m.Manufacturer).Trim(), ([string]$m.PartNumber).Trim()))
        }
        Add-ArsTable $r "Memoria RAM: $totalGB GB en $($mods.Count) módulo(s)$(if ($slots) { " · $slots ranura(s)" })" @('Ranura', 'Capacidad', 'Tipo', 'Velocidad (MT/s)', 'Configurada', 'Fabricante', 'Part number') $rows
        [void]$sys.Add(@('Memoria RAM', "$totalGB GB · $($mods.Count) módulo(s)$(if ($slots) { " de $slots ranura(s)" })"))
        if ($mods.Count -eq 1 -and $slots -ge 2) { Add-ArsFinding $r 'INFO' 'Un solo módulo de RAM' 'Funciona en single channel. Dos módulos iguales (dual channel) mejoran el rendimiento, sobre todo con gráficos integrados.' "1 módulo · $slots ranuras" }
        $slow = @($mods | Where-Object { $_.Speed -and $_.ConfiguredClockSpeed -and [int]$_.ConfiguredClockSpeed -lt ([int]$_.Speed * 0.9) })
        if ($slow.Count) { Add-ArsFinding $r 'INFO' 'La RAM funciona por debajo de su velocidad nominal' 'En equipos de sobremesa, revisa el perfil XMP/EXPO en la UEFI (con el cliente). En portátiles suele ser lo previsto por el fabricante.' "Nominal $($slow[0].Speed) · configurada $($slow[0].ConfiguredClockSpeed)" }
        if ($totalGB -gt 0 -and $totalGB -lt 7.5) { Add-ArsFinding $r 'WARNING' "Solo $totalGB GB de RAM" 'Windows 10/11 con navegador y ofimática necesita al menos 8 GB para ir con soltura. Valora ampliar si hay ranuras libres o la placa lo permite.' 'umbral WARNING < 8 GB' }
    }

    # GPU
    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)
    if ($gpus.Count) {
        $rows = New-Object System.Collections.ArrayList
        foreach ($g in $gpus) {
            $drvDate = $(if ($g.DriverDate) { ([datetime]$g.DriverDate).ToString('dd/MM/yyyy') } else { '' })
            [void]$rows.Add(@([string]$g.Name, [string]$g.DriverVersion, $drvDate, $(if ($g.CurrentHorizontalResolution) { "$($g.CurrentHorizontalResolution)×$($g.CurrentVerticalResolution)" } else { '' }), [string]$g.Status))
            if ([string]$g.Name -match 'Microsoft Basic Display') { Add-ArsFinding $r 'WARNING' 'GPU sin driver del fabricante (Microsoft Basic Display Adapter)' 'Instala el driver de vídeo desde la web del fabricante del equipo o de la GPU. No uses programas de "actualización de drivers".' [string]$g.Name }
            elseif ($g.DriverDate -and ((Get-Date) - [datetime]$g.DriverDate).TotalDays -gt 730) { Add-ArsFinding $r 'INFO' "Driver de vídeo de hace más de 2 años: $($g.Name)" 'Si hay problemas de imagen o de estabilidad, actualízalo desde el fabricante.' "Versión $($g.DriverVersion) · $drvDate" }
        }
        Add-ArsTable $r 'Tarjetas gráficas' @('GPU', 'Driver', 'Fecha del driver', 'Resolución', 'Estado') $rows
    }

    # Discos físicos
    $sysDisk = Get-ArsSystemDiskNumber
    $diskHint = $null
    try {
        $pds = @(Get-PhysicalDisk -ErrorAction Stop)
        $rows = New-Object System.Collections.ArrayList
        $smartDenied = $false
        foreach ($d in $pds) {
            $isSys = ($null -ne $sysDisk -and [string]$d.DeviceId -eq [string]$sysDisk)
            $health = [string]$d.HealthStatus
            $rc = $null
            if ($script:ArsIsAdmin) { try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { } } else { $smartDenied = $true }
            $st = $(if ($health -eq 'Healthy') { 'PASS' } elseif ($health -eq 'Warning') { 'WARNING' } elseif ($health) { 'FAIL' } else { 'INFO' })
            $label = "$($d.FriendlyName) ($($d.MediaType), $($d.BusType), $([Math]::Round($d.Size / 1GB)) GB)"
            if ($st -eq 'FAIL' -or $st -eq 'WARNING') { Add-ArsFinding $r $st "Disco con estado $health`: $($d.FriendlyName)" 'Windows (SMART) predice un fallo o un problema. Haz backup de inmediato y planifica el reemplazo.' "$label · OperationalStatus $($d.OperationalStatus)" }
            foreach ($sf in (Get-ArsDiskSmartFindings $rc)) { Add-ArsFinding $r $sf[0] "$($sf[1]) · $($d.FriendlyName)" $sf[2] $sf[3] }
            if ($isSys -and [string]$d.MediaType -eq 'HDD') { Add-ArsFinding $r 'WARNING' 'Windows está instalado en un disco duro mecánico (HDD)' 'Es la causa de lentitud más habitual en Windows 10/11. Cambiar a un SSD es la mejora más notable (clonando el disco, con autorización del cliente).' $label }
            [void]$rows.Add(@([string]$d.DeviceId, [string]$d.FriendlyName, [string]$d.MediaType, [string]$d.BusType, "$([Math]::Round($d.Size / 1GB)) GB", $(if ($isSys) { 'Sí' } else { '' }), $(if ($rc -and $rc.Temperature) { "$($rc.Temperature) °C" } else { '' }), $(if ($rc -and $null -ne $rc.Wear) { "$($rc.Wear) %" } else { '' }), $(if ($rc -and $rc.PowerOnHours) { $rc.PowerOnHours } else { '' }), $st))
            if ($isSys) { $diskHint = [ordered]@{ status = $st; text = "$($d.FriendlyName) ($($d.MediaType)): $health$(if ($rc -and $null -ne $rc.Wear) { " · desgaste $($rc.Wear) %" })" } }
        }
        Add-ArsTable $r 'Discos físicos' @('Nº', 'Modelo', 'Tipo', 'Bus', 'Tamaño', 'Sistema', 'Temperatura', 'Desgaste', 'Horas encendido', 'Estado') $rows
        if (-not @($r.findings | Where-Object { $_.title -like 'Disco con estado*' }).Count) { Add-ArsFinding $r 'PASS' 'Discos en estado Healthy según Windows (SMART)' '' (($pds | ForEach-Object { "$($_.FriendlyName): $($_.HealthStatus)" }) -join ' · ') }
        if ($smartDenied) { Add-ArsFinding $r 'REQUIRES_ADMIN' 'Detalle SMART (temperatura, desgaste, errores): requiere administrador' 'El estado general sí está disponible. Ejecuta ARSNET como administrador para ver los contadores.' 'Get-StorageReliabilityCounter' }
    } catch {
        $dd = @(Get-CimInstance Win32_DiskDrive -ErrorAction SilentlyContinue)
        $rows = @($dd | ForEach-Object { , @([string]$_.Index, [string]$_.Model, [string]$_.InterfaceType, "$([Math]::Round($_.Size / 1GB)) GB", [string]$_.Status) })
        Add-ArsTable $r 'Discos físicos (Win32_DiskDrive)' @('Nº', 'Modelo', 'Interfaz', 'Tamaño', 'Estado') $rows
        foreach ($d in @($dd | Where-Object { $_.Status -and $_.Status -ne 'OK' })) { Add-ArsFinding $r 'FAIL' "Disco con estado $($d.Status): $($d.Model)" 'Haz backup de inmediato.' 'Win32_DiskDrive.Status' }
    }

    # Volúmenes
    try {
        $vols = @(Get-Volume -ErrorAction Stop | Where-Object { $_.DriveLetter } | Sort-Object DriveLetter)
        $rows = New-Object System.Collections.ArrayList
        foreach ($v in $vols) {
            $pct = $(if ($v.Size) { [Math]::Round(100 * $v.SizeRemaining / $v.Size, 1) } else { $null })
            $st = $(if ([string]$v.HealthStatus -eq 'Healthy') { 'PASS' } else { 'WARNING' })
            if ($st -eq 'WARNING' -and $v.Size) { Add-ArsFinding $r 'WARNING' "El volumen $($v.DriveLetter): necesita revisión ($($v.HealthStatus))" 'Ejecuta CHKDSK /scan sobre esa unidad (Repair Center).' "FileSystem $($v.FileSystem)" }
            [void]$rows.Add(@("$($v.DriveLetter):", [string]$v.FileSystemLabel, [string]$v.FileSystem, [string]$v.DriveType, $(if ($v.Size) { "$([Math]::Round($v.Size / 1GB, 1)) GB" } else { '' }), $(if ($v.Size) { "$([Math]::Round($v.SizeRemaining / 1GB, 1)) GB ($pct %)" } else { '' }), $st))
        }
        Add-ArsTable $r 'Volúmenes' @('Unidad', 'Etiqueta', 'Sistema de archivos', 'Tipo', 'Tamaño', 'Libre', 'Estado') $rows
    } catch { }

    # Device Manager: dispositivos con error
    $devHint = $null
    try {
        $bad = @(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' -ErrorAction Stop)
        if ($bad.Count) {
            $rows = New-Object System.Collections.ArrayList
            foreach ($d in $bad) {
                $code = [int]$d.ConfigManagerErrorCode
                $txt = $script:ArsPnpErrors[$code]; if (-not $txt) { $txt = 'Error del dispositivo' }
                [void]$rows.Add(@([string]$d.Name, [string]$d.PNPClass, $code, $txt, (Get-ArsPnpErrorStatus $code)))
            }
            Add-ArsTable $r 'Dispositivos con error (Device Manager)' @('Dispositivo', 'Clase', 'Código', 'Significado', 'Estado') $rows
            $real = @($bad | Where-Object { (Get-ArsPnpErrorStatus ([int]$_.ConfigManagerErrorCode)) -eq 'WARNING' })
            if ($real.Count) {
                Add-ArsFinding $r 'WARNING' "$($real.Count) dispositivo(s) con error en Device Manager" 'Instala o reinstala el driver desde la web del fabricante del equipo (no con programas de "actualización de drivers"). Código 43/10: prueba también otro puerto o cable.' (($real | Select-Object -First 5 | ForEach-Object { "$($_.Name) (código $($_.ConfigManagerErrorCode))" }) -join ' · ')
                $devHint = [ordered]@{ status = 'WARNING'; text = "$($real.Count) dispositivo(s) con error: " + (($real | Select-Object -First 2 | ForEach-Object { "$($_.Name) (código $($_.ConfigManagerErrorCode))" }) -join ', ') }
            } else {
                Add-ArsFinding $r 'INFO' "$($bad.Count) dispositivo(s) deshabilitados o desconectados" 'Normalmente es intencionado; confírmalo con el cliente.' (($bad | Select-Object -First 5 | ForEach-Object { $_.Name }) -join ' · ')
            }
        }
        if (-not $devHint) {
            if (-not $bad.Count) { Add-ArsFinding $r 'PASS' 'Device Manager sin dispositivos con error' '' 'Win32_PnPEntity.ConfigManagerErrorCode = 0' }
            $devHint = [ordered]@{ status = 'PASS'; text = 'Sin dispositivos con error' }
        }
    } catch { }

    Add-ArsFinding $r 'INFO' 'Temperaturas de CPU y GPU no disponibles' 'Windows no las expone de forma fiable sin un driver. Usa el software del fabricante o HWiNFO; ARSNET las integrará con herramientas opcionales en tools\.' ''
    Add-ArsTable $r 'Equipo' @('Elemento', 'Valor') $sys

    $hints = [ordered]@{}
    if ($diskHint) { $hints.disks = $diskHint }
    if ($devHint) { $hints.devices = $devHint }
    $r.metrics.hints = $hints
    $r.metrics.ramGB = $totalGB
    $parts = @("$($cs.Manufacturer) $($cs.Model)".Trim())
    if ($totalGB) { $parts += "$totalGB GB RAM" }
    if ($diskHint) { $parts += "disco del sistema $($diskHint.text -replace '^.*:\s*', '')" }
    if ($devHint) { $parts += $devHint.text }
    $r.summary = $parts -join ' · '
    return $r
}

# ------------------------------------------------------------ Batería

function Get-ArsActivePowerPlan {
    $map = @{ '381b4222-f694-41f0-9685-ff5bb260df2e' = 'Balanced'; '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' = 'High performance'; 'a1841308-3541-4fab-bc81-f71556f20b4a' = 'Power saver'; 'e9a42b02-d5df-448d-aa00-03f14749eb61' = 'Ultimate Performance' }
    try {
        $out = [string](Invoke-ArsNative (Get-ArsSystemExe 'powercfg.exe') @('/getactivescheme') 20).Output
        $m = [regex]::Match($out, '([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})')
        if ($m.Success) {
            $g = $m.Groups[1].Value.ToLowerInvariant()
            $name = $map[$g]
            if (-not $name) { $n2 = [regex]::Match($out, '\(([^)]+)\)'); $name = $(if ($n2.Success) { $n2.Groups[1].Value } else { 'Personalizado' }) }
            return @{ guid = $g; name = $name }
        }
    } catch { }
    return $null
}

function Invoke-DiagBattery($Params, $JobDir) {
    $r = New-ArsResult
    $wb = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    $plan = Get-ArsActivePowerPlan
    if (-not $wb.Count) {
        $r.status = 'NOT_AVAILABLE'
        $r.summary = 'Sin batería: equipo de sobremesa o batería no detectada.'
        Add-ArsFinding $r 'NOT_AVAILABLE' 'No se detecta batería' 'Normal en equipos de sobremesa. En un portátil, revisa la batería en Device Manager (Batteries) y la conexión interna.' 'Win32_Battery'
        if ($plan) { Add-ArsFinding $r 'INFO' "Plan de energía: $($plan.name)" '' $plan.guid }
        return $r
    }
    $jobId = Split-Path -Leaf $JobDir
    $pc = Get-ArsSystemExe 'powercfg.exe'
    $xmlPath = Join-Path $JobDir 'battery-report.xml'
    $htmlPath = Join-Path $JobDir 'battery-report.html'
    [void](Invoke-ArsNative $pc @('/batteryreport', '/xml', '/output', $xmlPath) 90)
    [void](Invoke-ArsNative $pc @('/batteryreport', '/output', $htmlPath) 90)
    $bats = New-Object System.Collections.ArrayList
    if (Test-Path -LiteralPath $xmlPath) {
        try {
            $x = [xml][IO.File]::ReadAllText($xmlPath)
            foreach ($b in @($x.BatteryReport.Batteries.Battery)) {
                if (-not $b) { continue }
                [void]$bats.Add(@{ id = [string]$b.Id; maker = [string]$b.Manufacturer; chem = [string]$b.Chemistry; design = [string]$b.DesignCapacity; full = [string]$b.FullChargeCapacity; cycles = [string]$b.CycleCount })
            }
        } catch { }
    }
    if (-not $bats.Count) {
        # Alternativa: clases WMI de root\wmi
        try {
            $full = @(Get-CimInstance -Namespace root/wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop)
            $static = @(); try { $static = @(Get-CimInstance -Namespace root/wmi -ClassName BatteryStaticData -ErrorAction Stop) } catch { }
            for ($i = 0; $i -lt $full.Count; $i++) {
                [void]$bats.Add(@{ id = "Batería $($i + 1)"; maker = ''; chem = ''; design = $(if ($static.Count -gt $i) { [string]$static[$i].DesignedCapacity } else { '' }); full = [string]$full[$i].FullChargedCapacity; cycles = '' })
            }
        } catch { }
    }
    $rows = New-Object System.Collections.ArrayList
    $hintTxt = $null; $worst = 'PASS'
    foreach ($b in $bats) {
        $h = Get-ArsBatteryHealth $b.design $b.full
        $cycles = $(if ([int]('0' + ($b.cycles -replace '\D', '')) -gt 0) { $b.cycles } else { 'No informado' })
        $title = @{ PASS = 'Batería en buen estado'; WARNING = 'Batería con desgaste moderado'; FAIL = 'Batería muy desgastada'; NOT_AVAILABLE = 'Salud de la batería no disponible' }[$h.status]
        $detail = @{ PASS = ''; WARNING = 'La autonomía es menor que de fábrica. Revisa el informe y valora el reemplazo si la autonomía no es suficiente para el cliente.'; FAIL = 'Considera reemplazar la batería (original o de calidad equivalente). Una batería muy desgastada puede apagar el equipo de golpe.'; NOT_AVAILABLE = 'Consulta el informe de batería.' }[$h.status]
        Add-ArsFinding $r $h.status $(if ($null -ne $h.pct) { "$title`: $($h.pct) % de su capacidad original" } else { $title }) $detail "$($h.text) · ciclos: $cycles"
        [void]$rows.Add(@($b.id, $b.maker, $b.chem, $b.design, $b.full, $(if ($null -ne $h.pct) { "$($h.pct) %" } else { '—' }), $cycles, $h.status))
        if ($null -ne $h.pct -and -not $hintTxt) { $hintTxt = "Salud $($h.pct) % · ciclos: $cycles" }
        if (@('FAIL', 'WARNING') -contains $h.status -and $worst -ne 'FAIL') { $worst = $h.status }
    }
    if ($rows.Count) { Add-ArsTable $r 'Baterías' @('Batería', 'Fabricante', 'Química', 'Diseño (mWh)', 'Carga completa (mWh)', 'Salud', 'Ciclos', 'Estado') $rows }

    $w = $wb[0]
    $onAc = $null
    try { $st = @(Get-CimInstance -Namespace root/wmi -ClassName BatteryStatus -ErrorAction Stop)[0]; $onAc = [bool]$st.PowerOnline } catch { }
    $info = New-Object System.Collections.ArrayList
    [void]$info.Add(@('Carga actual', "$($w.EstimatedChargeRemaining) %"))
    [void]$info.Add(@('Alimentación', $(if ($null -eq $onAc) { '—' } elseif ($onAc) { 'Cargador conectado' } else { 'Batería' })))
    if ($plan) { [void]$info.Add(@('Plan de energía', $plan.name)) }
    Add-ArsTable $r 'Estado actual' @('Elemento', 'Valor') $info

    if (Test-Path -LiteralPath $htmlPath) {
        Add-ArsFile $r 'Informe de batería de Windows (powercfg /batteryreport)' "jobs/$jobId/battery-report.html"
        Add-ArsFinding $r 'INFO' 'Informe de batería generado' 'Incluye el historial de capacidad y la autonomía estimada. Se abre en el navegador (Archivos generados).' 'powercfg /batteryreport'
    }
    $r.metrics.hints = [ordered]@{ battery = [ordered]@{ status = $worst; text = $(if ($hintTxt) { $hintTxt } else { 'Sin datos de salud' }) } }
    $r.summary = $(if ($hintTxt) { $hintTxt } else { 'Batería detectada sin datos de capacidad' })
    return $r
}

function Invoke-DiagEnergyReport($Params, $JobDir) {
    $jobId = Split-Path -Leaf $JobDir
    $html = Join-Path $JobDir 'energy-report.html'
    Write-ArsProgress '[ARSNET] powercfg /energy durante 60 s: no uses el equipo mientras mide…'
    $run = Invoke-ArsNative (Get-ArsSystemExe 'powercfg.exe') @('/energy', '/output', $html, '/duration', '60') 240
    $out = [string]$run.Output
    $code = $run.Exit
    Write-ArsProgress $out
    if (Test-Path -LiteralPath $html) {
        $r = New-ArsResult 'INFO' 'Informe de eficiencia energética generado: revisa los errores (en rojo) y las advertencias.'
        Add-ArsFinding $r 'INFO' 'Informe de energía generado' 'Señala dispositivos y programas que impiden la suspensión o consumen energía de más (USB, temporizadores, plan de energía). Interpretación manual.' "powercfg /energy · exit $code"
        Add-ArsFile $r 'Informe de energía (powercfg /energy)' "jobs/$jobId/energy-report.html"
        return $r
    }
    $r = New-ArsResult 'FAIL' "powercfg /energy no generó el informe (exit $code)."
    Add-ArsFinding $r 'FAIL' 'No se generó el informe' 'Requiere administrador y que no haya otra medición en curso.' ((($out -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -Last 4) -join ' | ')
    return $r
}

# ------------------------------------------------------------ Temperaturas (LibreHardwareMonitor / OpenHardwareMonitor)
# Umbrales por tipo de componente (lecturas puntuales, °C). "Distance to TjMax" no es una temperatura: se descarta.
$script:ArsTempLimits = @{ cpu = @(85, 95); gpu = @(85, 95); storage = @(60, 70) }

function Get-ArsTempKind([string]$Identifier) {
    $id = $Identifier.ToLowerInvariant()
    if ($id -match '^/(intelcpu|amdcpu|cpu)') { return 'cpu' }
    if ($id -match '^/(gpu|nvidiagpu|atigpu|intelgpu)') { return 'gpu' }
    if ($id -match '^/(hdd|nvme|ssd|storage)') { return 'storage' }
    if ($id -match '^/(lpc|mainboard|motherboard|superio)') { return 'board' }
    return 'other'
}

# Sensores: lista de @{ hardware; identifier; name; value; max }. Devuelve un resultado (sin Complete-ArsResult).
function Get-ArsTempAnalysis($Sensors, [string]$Source) {
    $r = New-ArsResult
    $rows = New-Object System.Collections.ArrayList
    $max = @{}
    foreach ($s in @($Sensors)) {
        if ($null -eq $s -or $null -eq $s.value) { continue }
        if ([string]$s.name -match 'Distance|TjMax|Limit|Critical|Warning') { continue }
        $v = [Math]::Round([double]$s.value, 1)
        if ($v -le 0 -or $v -gt 150) { continue }
        $kind = Get-ArsTempKind ([string]$s.identifier)
        $hwName = [string]$s.hardware
        $st = 'INFO'
        if ($script:ArsTempLimits.ContainsKey($kind)) {
            $lim = $script:ArsTempLimits[$kind]
            $st = $(if ($v -ge $lim[1]) { 'FAIL' } elseif ($v -ge $lim[0]) { 'WARNING' } else { 'PASS' })
        }
        [void]$rows.Add(@($hwName, [string]$s.name, $v, $(if ($null -ne $s.max) { [Math]::Round([double]$s.max, 1) } else { '' }), $st))
        $key = "$kind|$hwName"
        if (-not $max.ContainsKey($key) -or $v -gt $max[$key].value) { $max[$key] = @{ kind = $kind; hardware = $hwName; value = $v; status = $st; sensor = [string]$s.name } }
    }
    if (-not $rows.Count) {
        $r.status = 'NOT_AVAILABLE'
        $r.summary = "$Source no publica sensores de temperatura."
        Add-ArsFinding $r 'NOT_AVAILABLE' 'Sin lecturas de temperatura' 'La herramienta está abierta pero no publica sensores. Ábrela como administrador (ARSNET elevado) para que lea el hardware.' $Source
        return $r
    }
    $labels = @{ cpu = 'CPU'; gpu = 'GPU'; storage = 'Disco'; board = 'Placa base'; other = 'Otro' }
    $metrics = [ordered]@{}
    foreach ($m in @($max.Values | Sort-Object { $_.kind }, { $_.hardware })) {
        if (-not $script:ArsTempLimits.ContainsKey($m.kind)) { continue }
        $lim = $script:ArsTempLimits[$m.kind]
        $thr = "WARNING ≥ $($lim[0]) °C · FAIL ≥ $($lim[1]) °C (lectura puntual)"
        $title = "$($labels[$m.kind]) $($m.hardware): $($m.value) °C"
        $detail = $(switch ($m.status) {
                'FAIL' { 'Temperatura muy alta: riesgo de apagados y reducción de rendimiento. Limpia ventiladores y disipador, revisa la pasta térmica y que el ventilador gire.' }
                'WARNING' { 'Temperatura alta. Si es en reposo, revisa la limpieza y la ventilación; bajo carga intensa puede ser normal en portátiles.' }
                default { '' } })
        Add-ArsFinding $r $m.status $title $detail "$($m.sensor) · $thr"
        $mk = "max$($labels[$m.kind])"
        if (-not $metrics.Contains($mk) -or $m.value -gt $metrics[$mk]) { $metrics[$mk] = $m.value }
    }
    Add-ArsTable $r "Sensores ($Source)" @('Hardware', 'Sensor', '°C', 'Máx. °C', 'Estado') $rows
    foreach ($k in $metrics.Keys) { $r.metrics[$k] = $metrics[$k] }
    $worst = 'PASS'
    foreach ($f in $r.findings) { if ($f.status -eq 'FAIL') { $worst = 'FAIL' } elseif ($f.status -eq 'WARNING' -and $worst -ne 'FAIL') { $worst = 'WARNING' } }
    $parts = @(); foreach ($k in $metrics.Keys) { $parts += "$($k.Substring(3)) $($metrics[$k]) °C" }
    $r.summary = $(if ($parts.Count) { ($parts -join ' · ') + " ($Source)" } else { "$($rows.Count) sensor(es) leídos ($Source)" })
    $r.metrics.hints = [ordered]@{ temps = [ordered]@{ status = $worst; text = $r.summary } }
    return $r
}

function Invoke-DiagTemperatures($Params, $JobDir) {
    $sensors = $null; $source = $null
    foreach ($ns in @('root/LibreHardwareMonitor', 'root/OpenHardwareMonitor')) {
        try {
            $hw = @{}
            foreach ($h in @(Get-CimInstance -Namespace $ns -ClassName Hardware -ErrorAction Stop)) { $hw[[string]$h.Identifier] = [string]$h.Name }
            $list = New-Object System.Collections.ArrayList
            foreach ($s in @(Get-CimInstance -Namespace $ns -ClassName Sensor -ErrorAction Stop | Where-Object { $_.SensorType -eq 'Temperature' })) {
                [void]$list.Add(@{ hardware = $(if ($hw.ContainsKey([string]$s.Parent)) { $hw[[string]$s.Parent] } else { [string]$s.Parent }); identifier = [string]$s.Identifier; name = [string]$s.Name; value = $s.Value; max = $s.Max })
            }
            $sensors = $list; $source = $(if ($ns -match 'Libre') { 'LibreHardwareMonitor' } else { 'OpenHardwareMonitor' })
            break
        } catch { }
    }
    if ($null -eq $sensors) {
        $r = New-ArsResult 'NOT_AVAILABLE' 'Sin herramienta de sensores abierta: Windows no expone las temperaturas de CPU/GPU.'
        Add-ArsFinding $r 'NOT_AVAILABLE' 'LibreHardwareMonitor no está abierto' 'Copia LibreHardwareMonitor en la carpeta tools\ del toolkit, ábrelo desde Herramientas externas (con ARSNET como administrador) y vuelve a ejecutar esta lectura. También sirven HWiNFO o el software del fabricante, mirando las temperaturas en su ventana.' 'WMI root/LibreHardwareMonitor y root/OpenHardwareMonitor no disponibles'
        try {
            $z = @(Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop | Where-Object { $_.CurrentTemperature -gt 2732 })
            if ($z.Count) {
                $c = [Math]::Round((($z | Measure-Object CurrentTemperature -Maximum).Maximum - 2732) / 10, 1)
                Add-ArsFinding $r 'INFO' "Zona térmica ACPI: $c °C" 'Sensor genérico de la placa (orientativo): no es la temperatura del procesador.' 'MSAcpi_ThermalZoneTemperature'
            }
        } catch { }
        return $r
    }
    return (Get-ArsTempAnalysis $sensors $source)
}
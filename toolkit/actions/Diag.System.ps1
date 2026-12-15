# ARSNET - diagnóstico general del sistema (snapshot). Solo lectura.
# Get-ArsPendingReboot está en lib\Common.ps1 (lo usan también el servidor y el Repair Center).

function Get-ArsAntivirusInfo {
    $out = [ordered]@{ available = $false; products = (New-Object System.Collections.ArrayList); active = $null; activeUpToDate = $null; defender = $null }
    try {
        $products = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop)
        $out.available = $true
        foreach ($p in $products) {
            $hex = '{0:X6}' -f [int]$p.productState
            $enabled = @('10', '11') -contains $hex.Substring(2, 2)
            $upToDate = ($hex.Substring(4, 2) -eq '00')
            [void]$out.products.Add([ordered]@{ name = [string]$p.displayName; enabled = $enabled; upToDate = $upToDate; state = $hex })
            if ($enabled -and -not $out.active) { $out.active = [string]$p.displayName; $out.activeUpToDate = $upToDate }
        }
    } catch { }
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if ($mp -and $mp.AMRunningMode) {
            $out.defender = [ordered]@{
                runningMode        = [string]$mp.AMRunningMode
                realTime           = [bool]$mp.RealTimeProtectionEnabled
                signatureAgeDays   = $mp.AntivirusSignatureAge
                quickScanAgeDays   = $mp.QuickScanAge
                signatureVersion   = [string]$mp.AntivirusSignatureVersion
                lastQuickScan      = (ConvertTo-ArsIso $mp.QuickScanEndTime)
            }
        }
    } catch { }
    return $out
}

function Get-ArsFirewallInfo {
    $out = [ordered]@{ profiles = (New-Object System.Collections.ArrayList); allEnabled = $null; thirdParty = $null }
    try {
        $profiles = @(Get-NetFirewallProfile -ErrorAction Stop)
        foreach ($p in $profiles) { [void]$out.profiles.Add([ordered]@{ name = [string]$p.Name; enabled = [bool]($p.Enabled -eq $true -or [string]$p.Enabled -eq 'True') }) }
        $out.allEnabled = (@($out.profiles | Where-Object { -not $_.enabled }).Count -eq 0)
    } catch { }
    try {
        $fw = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName FirewallProduct -ErrorAction Stop)
        if ($fw.Count) { $out.thirdParty = (($fw | ForEach-Object { $_.displayName }) -join ', ') }
    } catch { }
    return $out
}

function Get-ArsCpuLoad([int]$Samples = 3) {
    $values = @()
    for ($i = 0; $i -lt $Samples; $i++) {
        try {
            $pi = Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -ErrorAction Stop
            $values += [Math]::Min(100, [double]$pi.PercentProcessorUtility)
        } catch {
            try { $values += [double](Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'").PercentProcessorTime } catch { }
        }
        if ($i -lt $Samples - 1) { Start-Sleep -Milliseconds 700 }
    }
    if ($values.Count -eq 0) { return $null }
    return [Math]::Round((($values | Measure-Object -Average).Average), 1)
}

function Get-ArsReliabilityIndex {
    try {
        $m = Get-CimInstance -ClassName Win32_ReliabilityStabilityMetrics -ErrorAction Stop | Sort-Object TimeGenerated -Descending | Select-Object -First 1
        if ($m) { return [ordered]@{ value = [Math]::Round([double]$m.SystemStabilityIndex, 2); at = (ConvertTo-ArsIso $m.TimeGenerated) } }
    } catch { }
    return $null
}

# Recolecta las métricas base (usadas también para Before/After).
function Get-ArsSystemMetrics {
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $bios = $null; try { $bios = Get-CimInstance Win32_BIOS } catch { }
    $cpu = @(Get-CimInstance Win32_Processor)
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $displayVersion = $cv.DisplayVersion
    if (-not $displayVersion) { $displayVersion = $cv.ReleaseId }
    $ubr = $cv.UBR
    $sysDrive = $env:SystemDrive
    $ld = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$sysDrive'"
    $lastBoot = $os.LastBootUpTime
    $uptime = (Get-Date) - $lastBoot
    $fastStartup = $null
    try { $fastStartup = ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -ErrorAction Stop).HiberbootEnabled -eq 1) } catch { }
    $startup = @()
    try { $startup = @(Get-CimInstance Win32_StartupCommand -ErrorAction Stop) } catch { }
    $isLaptop = $false
    try {
        if (@(Get-CimInstance Win32_Battery -ErrorAction Stop).Count -gt 0) { $isLaptop = $true }
        else {
            $chassis = @((Get-CimInstance Win32_SystemEnclosure).ChassisTypes)
            if (@($chassis | Where-Object { @(8, 9, 10, 14, 30, 31, 32) -contains $_ }).Count) { $isLaptop = $true }
        }
    } catch { }

    $ramTotalKB = [double]$os.TotalVisibleMemorySize
    $ramFreeKB = [double]$os.FreePhysicalMemory
    $m = [ordered]@{
        capturedAt        = Get-ArsNowIso
        computerName      = $env:COMPUTERNAME
        osName            = [string]$os.Caption
        osEdition         = [string]$cv.EditionID
        osDisplayVersion  = [string]$displayVersion
        osBuild           = "$($os.BuildNumber).$ubr"
        osArch            = [string]$os.OSArchitecture
        osInstallDate     = (ConvertTo-ArsIso $os.InstallDate)
        manufacturer      = [string]$cs.Manufacturer
        model             = [string]$cs.Model
        biosSerial        = $(if ($bios) { ([string]$bios.SerialNumber).Trim() } else { $null })
        biosVersion       = $(if ($bios) { [string]$bios.SMBIOSBIOSVersion } else { $null })
        cpuName           = ([string]$cpu[0].Name).Trim()
        cpuCount          = $cpu.Count
        cpuCores          = [int](($cpu | Measure-Object NumberOfCores -Sum).Sum)
        cpuLogical        = [int](($cpu | Measure-Object NumberOfLogicalProcessors -Sum).Sum)
        cpuLoadPct        = (Get-ArsCpuLoad 3)
        ramTotalGB        = [Math]::Round($ramTotalKB / 1MB, 1)
        ramFreeGB         = [Math]::Round($ramFreeKB / 1MB, 1)
        ramUsedPct        = [Math]::Round(100 * (1 - $ramFreeKB / $ramTotalKB), 1)
        sysDrive          = $sysDrive
        sysDriveSizeGB    = (Format-ArsGB $ld.Size)
        sysDriveFreeGB    = (Format-ArsGB $ld.FreeSpace)
        sysDriveFreePct   = [Math]::Round(100 * [double]$ld.FreeSpace / [double]$ld.Size, 1)
        lastBoot          = (ConvertTo-ArsIso $lastBoot)
        uptimeHours       = [Math]::Round($uptime.TotalHours, 1)
        fastStartup       = $fastStartup
        startupCount      = $startup.Count
        reliability       = (Get-ArsReliabilityIndex)
        pendingReboot     = (Get-ArsPendingReboot)
        antivirus         = (Get-ArsAntivirusInfo)
        firewall          = (Get-ArsFirewallInfo)
        isLaptop          = $isLaptop
        isAdmin           = [bool]$script:ArsIsAdmin
    }
    return $m
}

function Format-ArsUptime([double]$Hours) {
    $d = [Math]::Floor($Hours / 24)
    $h = [Math]::Floor($Hours % 24)
    if ($d -gt 0) { return "$d d $h h" }
    return "$h h $([Math]::Floor(($Hours * 60) % 60)) min"
}

# Reglas transparentes de interpretación: cada hallazgo muestra el umbral aplicado.
function Add-ArsSystemFindings($Result, $M) {
    # Espacio libre
    $free = $M.sysDriveFreeGB; $pct = $M.sysDriveFreePct
    $ev = "$($M.sysDrive) libre: $free GB de $($M.sysDriveSizeGB) GB ($pct %)"
    if ($pct -lt 10 -or $free -lt 10) { Add-ArsFinding $Result 'FAIL' 'Espacio libre crítico en el disco del sistema' 'Por debajo de 10 % o 10 GB, Windows Update y las reparaciones pueden fallar. Revisa Storage settings y Disk Cleanup.' "$ev · umbral FAIL: < 10 % o < 10 GB" }
    elseif ($pct -lt 15 -or $free -lt 20) { Add-ArsFinding $Result 'WARNING' 'Poco espacio libre en el disco del sistema' 'Conviene liberar espacio (Temporary Files, Disk Cleanup, apps sin uso).' "$ev · umbral WARNING: < 15 % o < 20 GB" }
    else { Add-ArsFinding $Result 'PASS' 'Espacio libre suficiente' '' "$ev · umbral PASS: ≥ 15 % y ≥ 20 GB" }

    # RAM (lectura puntual)
    $ev = "RAM en uso: $($M.ramUsedPct) % de $($M.ramTotalGB) GB (lectura puntual)"
    if ($M.ramUsedPct -ge 90) { Add-ArsFinding $Result 'WARNING' 'Uso de RAM muy alto' 'Revisa en Task Manager > Processes (ordenar por Memory) qué aplicaciones consumen más. Una lectura puntual no implica un problema permanente.' "$ev · umbral WARNING: ≥ 90 %" }
    elseif ($M.ramUsedPct -ge 80) { Add-ArsFinding $Result 'INFO' 'Uso de RAM elevado' 'Puede ser normal con aplicaciones abiertas; Windows usa memoria libre como caché.' "$ev · referencia: ≥ 80 %" }
    else { Add-ArsFinding $Result 'PASS' 'Uso de RAM normal' '' $ev }
    if ($M.ramTotalGB -lt 7.5) { Add-ArsFinding $Result 'INFO' "RAM instalada: $($M.ramTotalGB) GB" 'Con 8 GB o menos, Windows 11 y navegadores modernos pueden quedarse cortos. Evalúa ampliar según la carga de trabajo.' "Total visible: $($M.ramTotalGB) GB" }

    # CPU (promedio de 3 lecturas)
    if ($null -ne $M.cpuLoadPct) {
        $ev = "CPU: $($M.cpuLoadPct) % (promedio de 3 lecturas en ~2 s)"
        if ($M.cpuLoadPct -ge 85) { Add-ArsFinding $Result 'WARNING' 'CPU muy ocupada en este momento' 'Si se mantiene en reposo, identifica el proceso en Task Manager (ordenar por CPU) y verifica que sea legítimo.' "$ev · umbral WARNING: ≥ 85 %" }
        else { Add-ArsFinding $Result 'PASS' 'Carga de CPU normal' '' $ev }
    }

    # Uptime
    $ev = "Último arranque: $($M.lastBoot) · uptime $(Format-ArsUptime $M.uptimeHours)"
    if ($M.fastStartup) { $ev += ' · Fast Startup activo (Apagar no reinicia el kernel)' }
    if ($M.uptimeHours -ge 168) { Add-ArsFinding $Result 'WARNING' 'Mucho tiempo sin reiniciar' 'Un reinicio completo (Restart, no Shut down) aplica actualizaciones y libera recursos. Hazlo antes de diagnosticar lentitud.' "$ev · umbral WARNING: ≥ 7 días" }
    else { Add-ArsFinding $Result 'PASS' 'Uptime razonable' '' $ev }

    # Reinicio pendiente
    if ($M.pendingReboot.pending) {
        Add-ArsFinding $Result 'WARNING' 'Reinicio pendiente' 'Reinicia antes de ejecutar DISM/SFC o instalar drivers: un reinicio pendiente puede hacer fallar las reparaciones.' ('Origen: ' + ($M.pendingReboot.reasons -join ', '))
    } else {
        $d = ''
        if ($M.pendingReboot.pendingFileRename) { $d = 'Hay PendingFileRenameOperations (habitual tras instalar programas; no se considera reinicio obligatorio).' }
        Add-ArsFinding $Result 'PASS' 'Sin reinicio pendiente de Windows Update/CBS' $d ''
    }

    # Reliability
    if ($M.reliability) {
        $ri = $M.reliability.value
        $ev = "Reliability Index: $ri / 10 ($($M.reliability.at))"
        if ($ri -lt 4) { Add-ArsFinding $Result 'FAIL' 'Estabilidad baja' 'Hubo fallos recientes de Windows o aplicaciones. Revisa Reliability Monitor y Event Viewer.' "$ev · umbral FAIL: < 4" }
        elseif ($ri -lt 7) { Add-ArsFinding $Result 'WARNING' 'Estabilidad mejorable' 'Abre Reliability Monitor para ver qué fallos bajaron el índice.' "$ev · umbral WARNING: < 7" }
        else { Add-ArsFinding $Result 'PASS' 'Estabilidad buena' '' "$ev · umbral PASS: ≥ 7" }
    } else {
        Add-ArsFinding $Result 'NOT_AVAILABLE' 'Reliability Index no disponible' 'El servicio de Reliability Analysis puede estar deshabilitado o sin datos todavía.' ''
    }

    # Antivirus
    $av = $M.antivirus
    if (-not $av.available) {
        Add-ArsFinding $Result 'NOT_AVAILABLE' 'Estado de antivirus no disponible' 'root/SecurityCenter2 no responde (normal en Windows Server). Verifica manualmente en Windows Security.' ''
    } elseif (-not $av.active) {
        $names = ($av.products | ForEach-Object { $_.name }) -join ', '
        Add-ArsFinding $Result 'FAIL' 'Ningún antivirus activo' 'Activa Microsoft Defender o el antivirus instalado. ARSNET nunca desactiva la protección.' "Productos registrados: $names"
    } else {
        $names = ($av.products | ForEach-Object { "$($_.name) [$(if ($_.enabled) { 'activo' } else { 'inactivo' })]" }) -join ', '
        if ($av.activeUpToDate) { Add-ArsFinding $Result 'PASS' "Antivirus activo: $($av.active)" 'Definiciones al día según Windows Security Center.' $names }
        else { Add-ArsFinding $Result 'WARNING' "Security Center reporta definiciones desactualizadas: $($av.active)" 'Abre el antivirus y ejecuta su actualización (LiveUpdate o equivalente). Algunos antivirus de terceros reportan este estado de forma imprecisa: confirma en el propio producto.' $names }
    }

    # Firewall
    $fw = $M.firewall
    if ($null -ne $fw.allEnabled) {
        $ev = ($fw.profiles | ForEach-Object { "$($_.name)=$(if ($_.enabled) { 'On' } else { 'Off' })" }) -join ', '
        if ($fw.thirdParty) { $ev += " · Firewall de terceros: $($fw.thirdParty)" }
        if ($fw.allEnabled) { Add-ArsFinding $Result 'PASS' 'Windows Firewall activo en todos los perfiles' '' $ev }
        elseif ($fw.thirdParty) { Add-ArsFinding $Result 'INFO' 'Windows Firewall desactivado en algún perfil' 'Hay un firewall de terceros registrado que puede gestionarlo. Verifica que esté activo.' $ev }
        else { Add-ArsFinding $Result 'WARNING' 'Windows Firewall desactivado en algún perfil' 'Actívalo en Windows Security > Firewall & network protection, salvo justificación documentada.' $ev }
    }

    # Startup
    $ev = "Startup Items (Run keys + carpeta Startup): $($M.startupCount)"
    if ($M.startupCount -gt 20) { Add-ArsFinding $Result 'WARNING' 'Muchos programas al inicio' 'Revisa Startup Apps y deshabilita solo los no esenciales.' "$ev · umbral WARNING: > 20" }
    else { Add-ArsFinding $Result 'INFO' 'Programas al inicio' 'Revisa en Startup Apps si hay alguno innecesario.' $ev }
}

function Invoke-DiagSystemSnapshot($Params, $JobDir) {
    $r = New-ArsResult
    $m = Get-ArsSystemMetrics
    foreach ($k in $m.Keys) { $r.metrics[$k] = $m[$k] }
    Add-ArsSystemFindings $r $m

    $rows = New-Object System.Collections.ArrayList
    [void]$rows.Add(@('Equipo', $m.computerName))
    [void]$rows.Add(@('Fabricante / modelo', "$($m.manufacturer) $($m.model)"))
    [void]$rows.Add(@('Serial (BIOS)', $m.biosSerial))
    [void]$rows.Add(@('BIOS', $m.biosVersion))
    [void]$rows.Add(@('Windows', "$($m.osName) $($m.osDisplayVersion)"))
    [void]$rows.Add(@('Build', "$($m.osBuild) ($($m.osArch))"))
    [void]$rows.Add(@('Instalado', $m.osInstallDate))
    [void]$rows.Add(@('CPU', "$($m.cpuName) · $($m.cpuCores) cores / $($m.cpuLogical) threads"))
    [void]$rows.Add(@('RAM', "$($m.ramTotalGB) GB ($($m.ramUsedPct) % en uso)"))
    [void]$rows.Add(@("Disco $($m.sysDrive)", "$($m.sysDriveFreeGB) GB libres de $($m.sysDriveSizeGB) GB"))
    [void]$rows.Add(@('Último arranque', "$($m.lastBoot) (uptime $(Format-ArsUptime $m.uptimeHours))"))
    [void]$rows.Add(@('Tipo de equipo', $(if ($m.isLaptop) { 'Portátil' } else { 'Sobremesa / otro' })))
    Add-ArsTable $r 'Resumen del equipo' @('Elemento', 'Valor') $rows

    if ($m.antivirus.products.Count) {
        $av = New-Object System.Collections.ArrayList
        foreach ($p in $m.antivirus.products) { [void]$av.Add(@($p.name, $(if ($p.enabled) { 'Activo' } else { 'Inactivo' }), $(if ($p.upToDate) { 'Al día' } else { 'Desactualizado' }))) }
        Add-ArsTable $r 'Antivirus registrados (Windows Security Center)' @('Producto', 'Estado', 'Definiciones') $av
    }
    return $r
}

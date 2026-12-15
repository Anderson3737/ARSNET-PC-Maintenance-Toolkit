# ARSNET - métricas en vivo (CPU, RAM, Disk, Red) muestreadas en un runspace aparte cada 3 s.
# Usa clases CIM Win32_PerfFormattedData_* (independientes del idioma de Windows).

function Start-ArsMetrics {
    $script:ArsMetricsSync = [hashtable]::Synchronized(@{ Running = $true; Samples = @(); Error = $null })
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('sync', $script:ArsMetricsSync)
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        $ErrorActionPreference = 'Stop'
        $samples = New-Object System.Collections.ArrayList
        while ($sync.Running) {
            try {
                $cpu = $null
                try {
                    $pi = Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'"
                    $cpu = [double]$pi.PercentProcessorUtility
                } catch { }
                if ($null -eq $cpu) {
                    $p = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'"
                    $cpu = [double]$p.PercentProcessorTime
                }
                if ($cpu -gt 100) { $cpu = 100 }
                $os = Get-CimInstance -ClassName Win32_OperatingSystem -Property TotalVisibleMemorySize, FreePhysicalMemory
                $ram = 100 * (1 - ([double]$os.FreePhysicalMemory / [double]$os.TotalVisibleMemorySize))
                $disk = $null
                try {
                    $d = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'"
                    $disk = [Math]::Max(0, [Math]::Min(100, 100 - [double]$d.PercentIdleTime))
                } catch { }
                $net = $null
                try {
                    $net = [double](Get-CimInstance -ClassName Win32_PerfFormattedData_Tcpip_NetworkInterface | Measure-Object -Property BytesTotalPersec -Sum).Sum
                } catch { }
                $sample = @{
                    t    = [DateTimeOffset]::Now.ToUnixTimeMilliseconds()
                    cpu  = [Math]::Round($cpu, 1)
                    ram  = [Math]::Round($ram, 1)
                    disk = $(if ($null -ne $disk) { [Math]::Round($disk, 1) } else { $null })
                    net  = $net
                }
                [void]$samples.Add($sample)
                while ($samples.Count -gt 200) { $samples.RemoveAt(0) }
                $sync.Samples = $samples.ToArray()
                $sync.Error = $null
            } catch {
                $sync.Error = $_.Exception.Message
            }
            for ($i = 0; $i -lt 30 -and $sync.Running; $i++) { Start-Sleep -Milliseconds 100 }
        }
    })
    $script:ArsMetricsPs = $ps
    $script:ArsMetricsRs = $rs
    $script:ArsMetricsHandle = $ps.BeginInvoke()
}

function Stop-ArsMetrics {
    if (-not $script:ArsMetricsSync) { return }
    $script:ArsMetricsSync.Running = $false
    try {
        [void]$script:ArsMetricsHandle.AsyncWaitHandle.WaitOne(3000)
        $script:ArsMetricsPs.Dispose()
        $script:ArsMetricsRs.Dispose()
    } catch { }
}

function Get-ArsMetrics {
    return [ordered]@{
        intervalSec = 3
        samples     = @($script:ArsMetricsSync.Samples)
        error       = $script:ArsMetricsSync.Error
    }
}

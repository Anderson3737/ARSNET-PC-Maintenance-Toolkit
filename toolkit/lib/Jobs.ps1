# ARSNET - motor de jobs: cada acción corre en un proceso hijo con timeout, cancelación y salida en vivo.

$script:ArsJobs = New-Object System.Collections.Specialized.OrderedDictionary
$script:ArsProcs = @{}

function Initialize-ArsJobs([string]$DataDir) {
    $script:ArsJobsDir = Join-Path $DataDir 'jobs'
    if (-not (Test-Path -LiteralPath $script:ArsJobsDir)) { New-Item -ItemType Directory -Path $script:ArsJobsDir -Force | Out-Null }
    # Recupera los últimos jobs de ejecuciones anteriores (historial de la pantalla Actividad).
    $dirs = @(Get-ChildItem -LiteralPath $script:ArsJobsDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 60)
    foreach ($d in $dirs) {
        try {
            $j = Read-ArsJsonFile (Join-Path $d.FullName 'job.json')
            if ($null -eq $j) { continue }
            if ($j.state -eq 'RUNNING') {
                $j.state = 'INTERRUPTED'
                Write-ArsJsonFile (Join-Path $d.FullName 'job.json') $j
            }
            $script:ArsJobs[[string]$j.id] = $j
        } catch { }
    }
}

function Get-ArsRunningJobs {
    return @($script:ArsJobs.Values | Where-Object { $_.state -eq 'RUNNING' })
}

# Comprueba si se puede iniciar la acción. Devuelve $null o @{ Status; Code; Message; JobId }.
function Test-ArsJobAdmission($Action) {
    $running = Get-ArsRunningJobs
    $same = @($running | Where-Object { $_.action -eq $Action.id })
    if ($same.Count -gt 0) {
        return @{ Status = 409; Code = 'already-running'; Message = 'Esta acción ya se está ejecutando.'; JobId = $same[0].id }
    }
    if ($Action.exclusive) {
        $busy = @($running | Where-Object { $_.exclusive })
        if ($busy.Count -gt 0) {
            return @{ Status = 409; Code = 'exclusive-busy'; Message = "Ya hay una acción que modifica o analiza el sistema en curso ($($busy[0].title)). Espera a que termine."; JobId = $busy[0].id }
        }
    } else {
        $reads = @($running | Where-Object { -not $_.exclusive })
        if ($reads.Count -ge [int]$script:ArsConfig.maxParallelReads) {
            return @{ Status = 429; Code = 'too-many'; Message = 'Hay demasiados diagnósticos en curso. Espera a que termine alguno.'; JobId = $null }
        }
    }
    return $null
}

function Start-ArsJob($Action, $Params, [string]$SessionId) {
    $id = (Get-Date).ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    $dir = Join-Path $script:ArsJobsDir $id
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $outFile = Join-Path $dir 'output.txt'

    $job = [ordered]@{
        id = $id; action = $Action.id; title = $Action.title; category = $Action.category
        mode = $Action.mode; kind = $Action.kind; exclusive = [bool]$Action.exclusive
        state = 'RUNNING'; startedAt = Get-ArsNowIso; finishedAt = $null; durationSec = $null
        exitCode = $null; timeoutSec = [int]$Action.timeoutSec; params = $Params
        sessionId = $SessionId; elevated = [bool]$script:ArsIsAdmin; procId = $null; result = $null
    }
    # SFC: se guarda el tamaño de CBS.log para interpretar solo lo que escribe este análisis.
    if ($Action.cbsLog) { $job.cbsOffset = Get-ArsCbsLogLength }

    if ($Action.kind -eq 'worker') {
        Write-ArsJsonFile (Join-Path $dir 'input.json') ([ordered]@{
            id = $id; action = $Action.id; handler = $Action.handler; params = $Params
            dataDir = $script:ArsDataDir; startedAt = $job.startedAt; sessionId = $SessionId
        })
        $psExe = Get-ArsSystemExe 'WindowsPowerShell\v1.0\powershell.exe'
        $worker = Join-Path $script:ArsRoot 'actions\worker.ps1'
        $cmd = '"' + $psExe + '" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $worker + '" -JobDir "' + $dir + '"'
    } elseif ($Action.kind -eq 'exe') {
        $exe = Get-ArsSystemExe $Action.file
        $argLine = [string]$Action.args
        if ($Params) { foreach ($k in $Params.Keys) { $argLine = $argLine.Replace('{' + $k + '}', [string]$Params[$k]) } }
        $argLine = $argLine.Replace('{jobdir}', $dir)
        $cmd = '"' + $exe + '" ' + $argLine
    } else {
        throw "Tipo de acción no ejecutable como job: $($Action.kind)"
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Get-ArsSystemExe 'cmd.exe'
    $psi.Arguments = '/d /s /c "' + $cmd + ' > "' + $outFile + '" 2>&1"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $dir

    $script:ArsJobs[$id] = $job
    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
    } catch {
        $job.state = 'ERROR'
        $job.finishedAt = Get-ArsNowIso
        $r = New-ArsResult 'ERROR' "No se pudo iniciar el proceso: $($_.Exception.Message)"
        $job.result = Complete-ArsResult $r
        Write-ArsJsonFile (Join-Path $dir 'job.json') $job
        Write-ArsAudit ([ordered]@{ event = 'action.error'; jobId = $id; action = $Action.id; error = $_.Exception.Message })
        return $job
    }
    $job.procId = $proc.Id
    $script:ArsProcs[$id] = @{ Process = $proc; Started = Get-Date; Dir = $dir; Out = $outFile; Action = $Action }
    Write-ArsJsonFile (Join-Path $dir 'job.json') $job
    Write-ArsAudit ([ordered]@{ event = 'action.start'; jobId = $id; action = $Action.id; mode = $Action.mode; params = $Params; command = $cmd })
    Write-ArsLog 'INFO' "Job $id iniciado: $($Action.id) (PID $($proc.Id))"
    Limit-ArsJobHistory
    return $job
}

function Limit-ArsJobHistory {
    while ($script:ArsJobs.Count -gt 200) {
        $oldest = $null
        foreach ($k in $script:ArsJobs.Keys) { if ($script:ArsJobs[$k].state -ne 'RUNNING') { $oldest = $k; break } }
        if ($null -eq $oldest) { break }
        $script:ArsJobs.Remove($oldest)
    }
}

function Stop-ArsProcessTree([int]$ProcessId) {
    try { & (Get-ArsSystemExe 'taskkill.exe') /T /F /PID $ProcessId 2>&1 | Out-Null } catch { }
}

function Update-ArsJobs {
    foreach ($id in @($script:ArsProcs.Keys)) {
        $info = $script:ArsProcs[$id]
        $job = $script:ArsJobs[$id]
        if ($null -eq $job) { $script:ArsProcs.Remove($id); continue }
        $exited = $false
        try { $exited = $info.Process.HasExited } catch { $exited = $true }
        if ($exited) {
            Complete-ArsJob $job $info 'exited'
        } elseif (((Get-Date) - $info.Started).TotalSeconds -gt $job.timeoutSec) {
            Stop-ArsProcessTree $info.Process.Id
            Start-Sleep -Milliseconds 300
            Complete-ArsJob $job $info 'timeout'
        }
    }
}

function Stop-ArsJob([string]$Id) {
    $info = $script:ArsProcs[$Id]
    $job = $script:ArsJobs[$Id]
    if ($null -eq $info -or $null -eq $job) { return $false }
    Stop-ArsProcessTree $info.Process.Id
    Start-Sleep -Milliseconds 300
    Complete-ArsJob $job $info 'cancelled'
    return $true
}

function Complete-ArsJob($Job, $Info, [string]$Reason) {
    $script:ArsProcs.Remove($Job.id)
    $Job.finishedAt = Get-ArsNowIso
    $Job.durationSec = [Math]::Round(((Get-Date) - $Info.Started).TotalSeconds, 1)
    $exitCode = $null
    if ($Reason -eq 'exited') { try { $exitCode = $Info.Process.ExitCode } catch { } }
    $Job.exitCode = $exitCode

    $result = $null
    if ($Reason -eq 'timeout') {
        $Job.state = 'TIMEOUT'
        $result = New-ArsResult 'TIMEOUT' "Se superó el tiempo máximo ($($Job.timeoutSec) s). El proceso se detuvo; el resultado no es concluyente."
    } elseif ($Reason -eq 'cancelled') {
        $Job.state = 'CANCELLED'
        $result = New-ArsResult 'CANCELLED' 'Cancelado por el técnico. El resultado no es concluyente.'
        Add-ArsFinding $result 'WARNING' 'Proceso detenido' 'Algunas operaciones de Windows (por ejemplo SFC, que usa el servicio TrustedInstaller) pueden seguir en segundo plano hasta terminar.'
    } else {
        $Job.state = 'COMPLETED'
        try {
            if ($Info.Action.kind -eq 'worker') {
                $result = Read-ArsJsonFile (Join-Path $Info.Dir 'result.json')
                if ($null -eq $result) {
                    $result = New-ArsResult 'ERROR' 'El diagnóstico terminó sin generar un resultado.'
                    Add-ArsFinding $result 'ERROR' 'Sin resultado' 'Revisa la salida del proceso.' ((Read-ArsFileTail $Info.Out 4000).Trim())
                }
            } else {
                $output = Read-ArsFileTail $Info.Out 4194304
                $parser = 'ConvertFrom-ArsOutput_' + $Info.Action.parser
                if ($Info.Action.parser -and (Get-Command $parser -ErrorAction SilentlyContinue)) {
                    $result = & $parser -Output $output -ExitCode $exitCode -Job $Job
                } else {
                    $result = New-ArsResult 'NOT_INTERPRETED' "Sin intérprete para esta salida (exit code $exitCode). Revisa la salida original."
                }
            }
        } catch {
            $result = New-ArsResult 'ERROR' "Error al interpretar el resultado: $($_.Exception.Message)"
        }
    }
    if ($result -is [System.Collections.IDictionary]) { $result = Complete-ArsResult $result }
    $Job.result = $result
    try { $Info.Process.Dispose() } catch { }

    Write-ArsJsonFile (Join-Path $Info.Dir 'job.json') $Job
    Write-ArsAudit ([ordered]@{
        event = 'action.finish'; jobId = $Job.id; action = $Job.action; state = $Job.state
        result = $result.status; summary = $result.summary; exitCode = $exitCode; durationSec = $Job.durationSec
    })
    # Detalle auditable que aporta el propio worker (por ejemplo, archivos y bytes por categoría en Safe Cleanup).
    $detail = $null
    if ($result -and $result.metrics) { $detail = $(if ($result.metrics -is [System.Collections.IDictionary]) { $result.metrics['audit'] } else { $result.metrics.audit }) }
    foreach ($d in @($detail | Where-Object { $_ } | Select-Object -First 20)) {
        Write-ArsAudit ([ordered]@{ event = 'action.detail'; jobId = $Job.id; action = $Job.action; detail = $d })
    }
    Write-ArsLog 'INFO' "Job $($Job.id) $($Job.state): $($Job.action) -> $($result.status)"
    if (Get-Command 'Invoke-ArsJobCompletedHook' -ErrorAction SilentlyContinue) {
        try { Invoke-ArsJobCompletedHook $Job } catch { Write-ArsLog 'ERROR' "Hook de job: $($_.Exception.Message)" }
    }
}

function Get-ArsJobSummary($Job) {
    $status = $null; $summary = $null
    if ($Job.result) { $status = $Job.result.status; $summary = $Job.result.summary }
    return [ordered]@{
        id = $Job.id; action = $Job.action; title = $Job.title; category = $Job.category; mode = $Job.mode
        state = $Job.state; startedAt = $Job.startedAt; finishedAt = $Job.finishedAt; durationSec = $Job.durationSec
        exitCode = $Job.exitCode; resultStatus = $status; resultSummary = $summary; sessionId = $Job.sessionId
        elevated = $Job.elevated
    }
}

function Get-ArsJobDetail([string]$Id) {
    $job = $script:ArsJobs[$Id]
    if ($null -eq $job) {
        if ($Id -notmatch '^\d{8}-\d{6}-[0-9a-f]{6}$') { return $null }
        $file = Join-Path (Join-Path $script:ArsJobsDir $Id) 'job.json'
        $job = Read-ArsJsonFile $file
        if ($null -eq $job) { return $null }
    }
    $out = Read-ArsFileTail (Join-Path (Join-Path $script:ArsJobsDir $Id) 'output.txt') 24576
    $elapsed = $null
    if ($job.state -eq 'RUNNING' -and $script:ArsProcs[$Id]) { $elapsed = [Math]::Round(((Get-Date) - $script:ArsProcs[$Id].Started).TotalSeconds, 0) }
    return [ordered]@{ job = $job; output = $out; elapsedSec = $elapsed }
}

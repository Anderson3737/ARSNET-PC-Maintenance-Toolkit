# ARSNET - worker de diagnósticos. Lo lanza el servidor en un proceso hijo:
#   powershell.exe -File worker.ps1 -JobDir <carpeta del job>
# Lee input.json (escrito por el servidor), ejecuta el handler de la lista y escribe result.json.
param(
    [Parameter(Mandatory = $true)][string]$JobDir
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$script:ArsRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $script:ArsRoot 'lib\Common.ps1')

# Lista explícita de módulos de diagnóstico (no se cargan archivos por comodín).
$diagFiles = @('Diag.System.ps1', 'Diag.Repair.ps1', 'Diag.Report.ps1', 'Diag.Events.ps1', 'Diag.Security.ps1',
    'Diag.Update.ps1', 'Diag.Network.ps1', 'Diag.Hardware.ps1', 'Diag.Software.ps1', 'Diag.Performance.ps1', 'Diag.Cleanup.ps1')
foreach ($f in $diagFiles) { . (Join-Path $script:ArsRoot "actions\$f") }

$resultPath = Join-Path $JobDir 'result.json'
try {
    $job = Read-ArsJsonFile (Join-Path $JobDir 'input.json')
    if ($null -eq $job) { throw 'input.json no encontrado.' }
    if ([string]$job.handler -notmatch '^[A-Za-z0-9]+$') { throw 'Handler no válido.' }
    $fn = 'Invoke-Diag' + $job.handler
    if (-not (Get-Command $fn -ErrorAction SilentlyContinue)) { throw "Handler desconocido: $($job.handler)" }
    $script:ArsDataDir = [string]$job.dataDir
    $script:ArsJobInput = $job
    $script:ArsIsAdmin = Get-ArsIsAdmin
    Write-Output "[ARSNET] $($job.action) iniciado $(Get-ArsNowIso) (admin=$($script:ArsIsAdmin))"
    # El handler devuelve un resultado; cualquier otro objeto que haya emitido se pasa a la salida como texto.
    $result = $null
    foreach ($o in @(& $fn -Params $job.params -JobDir $JobDir)) {
        if ($o -is [System.Collections.IDictionary] -and $o.Contains('findings')) { $result = $o }
        elseif ($null -ne $o) { Write-Output ([string]$o) }
    }
    if ($null -eq $result) { throw 'El diagnóstico no devolvió un resultado.' }
    $result = Complete-ArsResult $result
    Write-ArsJsonFile $resultPath $result
    Write-Output "[ARSNET] $($job.action) terminado: $($result.status) - $($result.summary)"
    exit 0
} catch {
    $r = New-ArsResult 'ERROR' "Error en el diagnóstico: $($_.Exception.Message)"
    Add-ArsFinding $r 'ERROR' 'Excepción' $_.Exception.Message ([string]$_.InvocationInfo.PositionMessage)
    Write-ArsJsonFile $resultPath (Complete-ArsResult $r)
    Write-Output "[ARSNET] ERROR: $($_.Exception.Message)"
    exit 1
}

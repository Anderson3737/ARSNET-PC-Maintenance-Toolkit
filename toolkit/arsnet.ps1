<#
.SYNOPSIS
    ARSNET PC Maintenance Toolkit - consola local de mantenimiento y diagnóstico de Windows 10/11.
.DESCRIPTION
    Inicia un servidor web local ligado SOLO a 127.0.0.1 y abre la interfaz en el navegador.
    No instala nada. Ejecuta únicamente las acciones de la lista permitida (lib\Actions.ps1).
.PARAMETER Port
    Puerto preferido (por defecto el de config.json, 8765). Si está ocupado se usa el siguiente libre.
.PARAMETER NoBrowser
    No abrir el navegador automáticamente.
.PARAMETER SelfTest
    Diagnostica el entorno (PowerShell, permisos, puerto, archivos) sin iniciar el servidor.
.PARAMETER Elevate
    Reinicia ARSNET como administrador (UAC) si no lo está.
.PARAMETER DataDir
    Carpeta de datos alternativa (por defecto data\ junto al toolkit).
#>
[CmdletBinding()]
param(
    [int]$Port = 0,
    [switch]$NoBrowser,
    [switch]$SelfTest,
    [switch]$Elevate,
    [switch]$ReuseTab,
    [int]$StartDelayMs = 0,
    [string]$DataDir = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$script:ArsScriptPath = $MyInvocation.MyCommand.Path
$script:ArsRoot = Split-Path -Parent $script:ArsScriptPath

# ------------------------------------------------------------ Requisitos mínimos
$psv = $PSVersionTable.PSVersion
if ($psv.Major -lt 5 -or ($psv.Major -eq 5 -and $psv.Minor -lt 1)) {
    Write-Host "  [ERROR] Se requiere Windows PowerShell 5.1 (detectado: $psv)." -ForegroundColor Red
    exit 3
}
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Write-Host '  [ERROR] PowerShell está en Constrained Language Mode (AppLocker/WDAC).' -ForegroundColor Red
    Write-Host '          ARSNET no puede ejecutarse en este equipo sin autorización del administrador de TI.' -ForegroundColor Red
    exit 4
}

# Quitar Mark of the Web de los archivos del propio toolkit (ZIP descargado de Internet). No se toca tools\
# (herramientas de terceros: Windows debe seguir avisando de su origen) ni data\.
try {
    Get-ChildItem -LiteralPath $script:ArsRoot -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
    foreach ($sub in @('lib', 'actions', 'static')) {
        $d = Join-Path $script:ArsRoot $sub
        if (Test-Path -LiteralPath $d) { Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue }
    }
} catch { }

$libs = @('Common', 'Audit', 'Http', 'Security', 'Actions', 'Parsers', 'Jobs', 'Metrics', 'Api', 'Sessions', 'Report', 'SelfTest', 'Tools', 'History', 'Recommendations')
foreach ($lib in $libs) {
    $file = Join-Path $script:ArsRoot "lib\$lib.ps1"
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "  [ERROR] Falta lib\$lib.ps1. Vuelve a extraer el ZIP completo de ARSNET." -ForegroundColor Red
        exit 5
    }
    . $file
}

# ------------------------------------------------------------ Configuración
$script:ArsVersion = 'dev'
$verFile = Join-Path $script:ArsRoot 'VERSION'
if (Test-Path -LiteralPath $verFile) { $script:ArsVersion = ([IO.File]::ReadAllText($verFile)).Trim() }

$script:ArsConfig = @{
    port             = 8765
    portRangeEnd     = 8775
    openBrowser      = $true
    readOnlyMode     = $false
    maxParallelReads = 4
    company          = [ordered]@{ name = 'ARSNET'; slogan = ''; phone = ''; email = ''; website = ''; address = '' }
    technicianDefault = ''
}
try {
    $userCfg = Read-ArsJsonFile (Join-Path $script:ArsRoot 'config.json')
    if ($userCfg) { foreach ($p in $userCfg.PSObject.Properties) { if (-not $p.Name.StartsWith('_')) { $script:ArsConfig[$p.Name] = $p.Value } } }
} catch {
    Write-Host "  [AVISO] config.json no es válido; se usan valores por defecto. ($($_.Exception.Message))" -ForegroundColor Yellow
}
if ($Port -le 0) { $Port = [int]$script:ArsConfig.port }
$portEnd = [Math]::Max([int]$script:ArsConfig.portRangeEnd, $Port + 10)

# ------------------------------------------------------------ Self Test
if ($SelfTest) {
    $code = Invoke-ArsSelfTest -Root $script:ArsRoot -StartPort $Port -EndPort $portEnd
    exit $code
}

# ------------------------------------------------------------ Elevación (START-ARSNET-ADMIN.bat)
$script:ArsIsAdmin = Get-ArsIsAdmin
if ($Elevate -and -not $script:ArsIsAdmin) {
    $argLine = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File `"$script:ArsScriptPath`" -Port $Port"
    if ($NoBrowser) { $argLine += ' -NoBrowser' }
    try {
        Start-Process -FilePath (Get-ArsSystemExe 'WindowsPowerShell\v1.0\powershell.exe') -Verb RunAs -ArgumentList $argLine | Out-Null
        Write-Host '  Se abrió ARSNET como administrador en una nueva ventana.' -ForegroundColor Cyan
        exit 0
    } catch {
        Write-Host '  [AVISO] No se concedió la elevación (UAC). ARSNET continúa sin privilegios de administrador.' -ForegroundColor Yellow
    }
}

# ------------------------------------------------------------ Inicialización
$script:ArsWarnings = New-Object System.Collections.ArrayList
$script:ArsStaticDir = Join-Path $script:ArsRoot 'static'
$script:ArsMaxBody = 65536
$script:ArsCurrentSessionId = $null
$script:ArsLastSnapshotJobId = $null
$script:ArsStartedAt = Get-ArsNowIso
$script:ArsExitMessage = $null

if (Test-ArsRunningFromZip $script:ArsRoot) {
    [void]$script:ArsWarnings.Add('ARSNET parece ejecutarse desde dentro de un ZIP (carpeta temporal). Extrae el ZIP completo para no perder datos.')
}

if ($DataDir) {
    if (-not (Test-Path -LiteralPath $DataDir)) { New-Item -ItemType Directory -Path $DataDir -Force | Out-Null }
    $dd = @{ Path = [IO.Path]::GetFullPath($DataDir); Fallback = $false }
} else {
    $dd = Select-ArsDataDir $script:ArsRoot
}
$script:ArsDataDir = $dd.Path
$script:ArsDataFallback = $dd.Fallback
if ($dd.Fallback) {
    [void]$script:ArsWarnings.Add("La carpeta del toolkit es de solo lectura. Los datos se guardan en $($dd.Path).")
}
Initialize-ArsAudit $script:ArsDataDir
Initialize-ArsActions
Initialize-ArsJobs $script:ArsDataDir
Initialize-ArsSessions $script:ArsDataDir
Initialize-ArsTools $script:ArsRoot $script:ArsDataDir
Initialize-ArsHistory $script:ArsDataDir

# install.json solo existe en una copia instalada con Install-ARSNET.ps1.
$script:ArsInstallInfo = [ordered]@{ mode = 'portable' }
try {
    $inst = Read-ArsJsonFile (Join-Path $script:ArsRoot 'install.json')
    if ($inst) { $script:ArsInstallInfo = [ordered]@{ mode = 'installed'; installedAt = $inst.installedAt; updatedAt = $inst.updatedAt } }
} catch { }

$script:ArsManifest = Test-ArsManifest $script:ArsRoot
if ($script:ArsManifest.status -eq 'MODIFIED') {
    [void]$script:ArsWarnings.Add($script:ArsManifest.message + ' Si no lo modificaste tú, vuelve a extraer el ZIP original.')
}

$script:ArsToken = New-ArsToken

if ($StartDelayMs -gt 0) { Start-Sleep -Milliseconds $StartDelayMs }
$retry = 0
if ($ReuseTab) { $retry = 10 }
$bound = Start-ArsListener -PreferredPort $Port -EndPort $portEnd -RetryPreferredSeconds $retry
if ($null -eq $bound) {
    Write-Host "  [ERROR] No hay puertos libres entre $Port y $portEnd en 127.0.0.1." -ForegroundColor Red
    Write-Host '          Prueba: START-ARSNET.bat -Port 8790   o revisa README.md > Solución de problemas.' -ForegroundColor Red
    exit 6
}
$script:ArsListener = $bound.Listener
$script:ArsPort = $bound.Port
$url = "http://127.0.0.1:$($script:ArsPort)/"

Start-ArsMetrics

# ------------------------------------------------------------ Consola
try { $Host.UI.RawUI.WindowTitle = "ARSNET PC Maintenance Toolkit $($script:ArsVersion) - $url" } catch { }
Write-Host ''
Write-Host '   █████╗ ██████╗ ███████╗███╗   ██╗███████╗████████╗' -ForegroundColor Cyan
Write-Host '  ██╔══██╗██╔══██╗██╔════╝████╗  ██║██╔════╝╚══██╔══╝' -ForegroundColor Cyan
Write-Host '  ███████║██████╔╝███████╗██╔██╗ ██║█████╗     ██║   ' -ForegroundColor Cyan
Write-Host '  ██╔══██║██╔══██╗╚════██║██║╚██╗██║██╔══╝     ██║   ' -ForegroundColor DarkCyan
Write-Host '  ██║  ██║██║  ██║███████║██║ ╚████║███████╗   ██║   ' -ForegroundColor DarkCyan
Write-Host '  ╚═╝  ╚═╝╚═╝  ╚═╝╚══════╝╚═╝  ╚═══╝╚══════╝   ╚═╝   ' -ForegroundColor DarkCyan
Write-Host "  PC Maintenance Toolkit $($script:ArsVersion)" -ForegroundColor White
Write-Host ''
Write-Host "  Interfaz:      $url" -ForegroundColor White
if ($script:ArsIsAdmin) { Write-Host '  Privilegios:   Administrador' -ForegroundColor Green }
else { Write-Host '  Privilegios:   Usuario estándar (reparaciones requieren START-ARSNET-ADMIN.bat)' -ForegroundColor Yellow }
Write-Host "  Datos:         $($script:ArsDataDir)" -ForegroundColor Gray
Write-Host "  Integridad:    $($script:ArsManifest.message)" -ForegroundColor Gray
foreach ($w in $script:ArsWarnings) { Write-Host "  [AVISO] $w" -ForegroundColor Yellow }
Write-Host ''
Write-Host '  Mantén esta ventana abierta mientras uses ARSNET. Ctrl+C para detener.' -ForegroundColor DarkGray
Write-Host ''

Write-ArsLog 'INFO' "Servidor iniciado en $url (admin=$($script:ArsIsAdmin), versión $($script:ArsVersion))"
Write-ArsAudit ([ordered]@{ event = 'server.start'; version = $script:ArsVersion; port = $script:ArsPort; dataDir = $script:ArsDataDir; manifest = $script:ArsManifest.status })

$openBrowser = (-not $NoBrowser) -and [bool]$script:ArsConfig.openBrowser
if ($ReuseTab -and $script:ArsPort -eq $Port) { $openBrowser = $false }
if ($openBrowser) {
    # explorer.exe abre el navegador predeterminado sin heredar la elevación.
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList $url } catch { Write-Host "  Abre manualmente: $url" -ForegroundColor Yellow }
}

# ------------------------------------------------------------ Bucle principal
$script:ArsRunning = $true
$lastJobCheck = [DateTime]::MinValue
try {
    while ($script:ArsRunning) {
        if ($script:ArsListener.Pending()) {
            $client = $script:ArsListener.AcceptTcpClient()
            try { Invoke-ArsConnection $client }
            catch { Write-ArsLog 'ERROR' "Conexión: $($_.Exception.Message)" }
            finally { try { $client.Close() } catch { } }
        } else {
            Start-Sleep -Milliseconds 40
        }
        if (((Get-Date) - $lastJobCheck).TotalMilliseconds -ge 500) {
            try { Update-ArsJobs } catch { Write-ArsLog 'ERROR' "Jobs: $($_.Exception.Message)" }
            $lastJobCheck = Get-Date
        }
    }
} finally {
    $running = @(Get-ArsRunningJobs)
    if ($running.Count -gt 0) {
        $names = ($running | ForEach-Object { "$($_.title) (PID $($_.procId))" }) -join ', '
        Write-ArsLog 'WARN' "ARSNET se detuvo con acciones en curso que seguirán en segundo plano: $names"
    }
    Write-ArsAudit ([ordered]@{ event = 'server.stop'; runningJobs = $running.Count })
    Stop-ArsMetrics
    try { $script:ArsListener.Stop() } catch { }
    Write-Host ''
    if ($script:ArsExitMessage) { Write-Host "  $($script:ArsExitMessage)" -ForegroundColor Cyan }
    else { Write-Host '  ARSNET detenido.' -ForegroundColor Cyan }
}
exit 0

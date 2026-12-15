<#
.SYNOPSIS
    Empaqueta ARSNET: normaliza → pruebas → MANIFEST.json (SHA256) → ZIP versionado → SHA256SUMS.txt
.DESCRIPTION
    El build es reproducible: el mismo código fuente produce el mismo ZIP, byte a byte.
      - La fecha del paquete sale del CHANGELOG ("## <versión> — ... (AAAA-MM-DD)"), no del reloj.
      - Los archivos del manifiesto y del ZIP van en orden ordinal (no depende del idioma del equipo).
      - Todas las entradas del ZIP llevan la misma fecha (la de la versión, a las 00:00).
    Al terminar, el ZIP se genera una segunda vez y se comprueba que el SHA256 coincide.
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File build\Build-Release.ps1
#>
param([switch]$SkipTests)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Tk = Join-Path $Root 'toolkit'
$Name = 'ARSNET_PC_Maintenance_Toolkit'
$version = ([IO.File]::ReadAllText((Join-Path $Tk 'VERSION'))).Trim()
Write-Host "ARSNET build $version" -ForegroundColor Cyan

. (Join-Path $Tk 'lib\Common.ps1')
. (Join-Path $Tk 'lib\SelfTest.ps1')

# Fecha de la versión según el CHANGELOG (obliga a documentar cada versión antes de empaquetarla).
$changelog = [IO.File]::ReadAllText((Join-Path $Tk 'CHANGELOG.md'), [Text.Encoding]::UTF8)
$m = [regex]::Match($changelog, '(?m)^## ' + [regex]::Escape($version) + ' ' + [char]0x2014 + ' .*\((\d{4}-\d{2}-\d{2})\)\s*$')
if (-not $m.Success) { throw "CHANGELOG.md no tiene la entrada '## $version — ... (AAAA-MM-DD)': documenta la versión antes de empaquetarla." }
$released = $m.Groups[1].Value
$fixedTime = New-Object DateTimeOffset((New-Object DateTime([int]$released.Substring(0, 4), [int]$released.Substring(5, 2), [int]$released.Substring(8, 2), 0, 0, 0)), [TimeSpan]::Zero)
Write-Host "Fecha de la versión (CHANGELOG): $released"

& (Join-Path $PSScriptRoot 'Normalize-Files.ps1')

if (-not $SkipTests) {
    & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoLogo -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tests\Run-Tests.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Las pruebas fallaron: no se genera el paquete.' }
}

# Copia limpia: archivos del paquete + config.json (sin data\, install.json ni herramientas de terceros).
$stageRoot = Join-Path $PSScriptRoot 'stage'
$stage = Join-Path $stageRoot $Name
if (Test-Path -LiteralPath $stageRoot) { Remove-Item -LiteralPath $stageRoot -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null
$tkFull = [IO.Path]::GetFullPath($Tk).TrimEnd('\')
foreach ($f in (Get-ChildItem -LiteralPath $Tk -Recurse -File)) {
    $rel = $f.FullName.Substring($tkFull.Length + 1)
    if (-not ((Test-ArsPackageFile $rel) -or $rel -eq 'config.json')) { continue }
    $dest = Join-Path $stage $rel
    $dir = Split-Path -Parent $dest
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Copy-Item -LiteralPath $f.FullName -Destination $dest
}

$manifest = New-ArsManifest $stage $Name $version $released
$check = Test-ArsManifest $stage
if ($check.status -ne 'OK') { throw "El manifiesto del paquete no valida: $($check.message) $($check.extra -join ', ') $($check.changed -join ', ')" }
Write-Host "Manifiesto verificado: $($check.message)" -ForegroundColor Green

# ZIP determinista: rutas con '/', orden ordinal, fecha fija y compresión fija.
function New-ReleaseZip([string]$StageDir, [string]$ZipPath) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
    $full = [IO.Path]::GetFullPath($StageDir).TrimEnd('\')
    $rels = [string[]]@(Get-ChildItem -LiteralPath $StageDir -Recurse -File | ForEach-Object { $_.FullName.Substring($full.Length + 1).Replace('\', '/') })
    [Array]::Sort($rels, [StringComparer]::Ordinal)
    $zip = [IO.Compression.ZipFile]::Open($ZipPath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($rel in $rels) {
            $entry = $zip.CreateEntry("$Name/$rel", [IO.Compression.CompressionLevel]::Optimal)
            $entry.LastWriteTime = $fixedTime
            $bytes = [IO.File]::ReadAllBytes((Join-Path $StageDir ($rel -replace '/', '\')))
            $s = $entry.Open()
            try { $s.Write($bytes, 0, $bytes.Length) } finally { $s.Dispose() }
        }
    } finally { $zip.Dispose() }
}

$dist = Join-Path $Root 'dist'
if (-not (Test-Path -LiteralPath $dist)) { New-Item -ItemType Directory -Path $dist | Out-Null }
$zipPath = Join-Path $dist ("{0}_v{1}.zip" -f $Name, $version)
New-ReleaseZip $stage $zipPath
$hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash

# Reproducibilidad: segunda compilación en otra ruta, mismo SHA256.
$again = Join-Path $stageRoot 'repro.zip'
New-ReleaseZip $stage $again
$hash2 = (Get-FileHash -LiteralPath $again -Algorithm SHA256).Hash
if ($hash2 -ne $hash) { throw "El build no es reproducible: $hash <> $hash2" }
Write-Host 'Build reproducible: dos compilaciones, mismo SHA256.' -ForegroundColor Green

$sums = Join-Path $dist 'SHA256SUMS.txt'
$lines = @()
if (Test-Path -LiteralPath $sums) { $lines = @(Get-Content -LiteralPath $sums | Where-Object { $_ -and $_ -notmatch [regex]::Escape((Split-Path -Leaf $zipPath)) }) }
$lines += "$hash  $(Split-Path -Leaf $zipPath)"
Set-Content -LiteralPath $sums -Value $lines -Encoding ASCII

Remove-Item -LiteralPath $stageRoot -Recurse -Force
$size = [Math]::Round((Get-Item -LiteralPath $zipPath).Length / 1KB, 1)
Write-Host ''
Write-Host "Paquete: $zipPath ($size KB)" -ForegroundColor Green
Write-Host "SHA256:  $hash" -ForegroundColor Green
Write-Host "Archivos en el manifiesto: $($manifest.files.Count)"

<#
.SYNOPSIS
    Instalador opcional de ARSNET PC Maintenance Toolkit: instala, actualiza o desinstala ARSNET en este equipo.
.DESCRIPTION
    ARSNET no necesita instalarse: funciona desde el USB (modo portable). Este script es opcional y no pide
    administrador:
      - copia el paquete verificado con MANIFEST.json a %LOCALAPPDATA%\ARSNET o a la carpeta indicada;
      - crea accesos directos en el Escritorio y en el menú Inicio (normal y administrador);
      - añade ARSNET a Configuración > Aplicaciones (una clave en HKCU, sin administrador).
    Al actualizar conserva data\, config.json y las herramientas de tools\, y solo borra los archivos que traía
    el paquete anterior y el nuevo ya no incluye.
    Al desinstalar borra solo los archivos del paquete, los accesos directos y la entrada en Aplicaciones.
    Conserva data\, config.json y las herramientas de terceros, salvo que se indique -RemoveData.
.PARAMETER Destination
    Carpeta de instalación. Por defecto %LOCALAPPDATA%\ARSNET.
.PARAMETER Uninstall
    Desinstala la copia de -Destination (o la de la carpeta de este script).
.PARAMETER RemoveData
    Con -Uninstall: borra la carpeta completa, incluidos data\ (historial de equipos y sesiones) y config.json.
.PARAMETER IncludeTools
    Copia también las herramientas de terceros de tools\. Sin este parámetro, el instalador pregunta.
.PARAMETER NoDesktopShortcut
    No crea los accesos directos del Escritorio (los del menú Inicio sí).
.PARAMETER NoUninstallEntry
    No añade ARSNET a Configuración > Aplicaciones.
.PARAMETER Yes
    No pide confirmación (instalación o desinstalación desatendida).
.PARAMETER DesktopDir
    Solo para pruebas: carpeta que sustituye al Escritorio.
.PARAMETER StartMenuDir
    Solo para pruebas: carpeta que sustituye a Menú Inicio\Programas.
.PARAMETER UninstallKeyName
    Solo para pruebas: nombre de la clave en HKCU\...\CurrentVersion\Uninstall.
.EXAMPLE
    INSTALAR-ARSNET.bat
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-ARSNET.ps1 -Destination "D:\ARSNET"
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\ARSNET\Install-ARSNET.ps1" -Uninstall
.NOTES
    Códigos de salida: 0 correcto · 1 cancelado · 2 carpeta no válida · 3 paquete sin verificar o alterado ·
    4 ARSNET está abierto · 5 error al copiar, verificar o borrar · 6 la carpeta no es una instalación de ARSNET ·
    7 requisitos de PowerShell no cumplidos.
#>
[CmdletBinding()]
param(
    [string]$Destination = '',
    [switch]$Uninstall,
    [switch]$RemoveData,
    [switch]$IncludeTools,
    [switch]$NoDesktopShortcut,
    [switch]$NoUninstallEntry,
    [switch]$Yes,
    [string]$DesktopDir = '',
    [string]$StartMenuDir = '',
    [string]$UninstallKeyName = 'ARSNET_PC_Maintenance_Toolkit'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$script:ProductName = 'ARSNET PC Maintenance Toolkit'
$script:UninstallRoot = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
$script:Src = $PSScriptRoot
# La desinstalación se abre desde el menú Inicio o desde Aplicaciones: la ventana espera antes de cerrarse.
$script:PauseOnExit = [bool]($Uninstall -and -not $Yes)

function Exit-Install([int]$Code) {
    if ($script:PauseOnExit) { Write-Host ''; try { [void](Read-Host '  Pulsa Enter para cerrar') } catch { } }
    exit $Code
}
function Write-InstallLine([string]$Text, [string]$Color = 'Gray') { Write-Host "  $Text" -ForegroundColor $Color }
function Write-InstallOk([string]$Text) { Write-Host "  [OK] $Text" -ForegroundColor Green }
function Write-InstallWarn([string]$Text) { Write-Host "  [AVISO] $Text" -ForegroundColor Yellow }
function Write-InstallError([string]$Text) { Write-Host "  [ERROR] $Text" -ForegroundColor Red }
function Confirm-Install([string]$Question) {
    if ($Yes) { return $true }
    $a = Read-Host "  $Question (S/N)"
    return ($a -match '^\s*(s|si|sí|y|yes)\s*$')
}

Write-Host ''
Write-Host "  $script:ProductName · $(if ($Uninstall) { 'Desinstalador' } else { 'Instalador' })" -ForegroundColor Cyan
Write-Host '  ----------------------------------------------------------' -ForegroundColor DarkCyan

# ------------------------------------------------------------ Requisitos
$psv = $PSVersionTable.PSVersion
if ($psv.Major -lt 5 -or ($psv.Major -eq 5 -and $psv.Minor -lt 1)) { Write-InstallError "Se requiere Windows PowerShell 5.1 (detectado: $psv)."; Exit-Install 7 }
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { Write-InstallError 'PowerShell está en Constrained Language Mode (AppLocker/WDAC): consulta con el administrador de TI.'; Exit-Install 7 }
if ($RemoveData -and -not $Uninstall) { Write-InstallError '-RemoveData solo se usa con -Uninstall.'; Exit-Install 2 }
if ($UninstallKeyName -notmatch '^[A-Za-z0-9_.-]{1,80}$') { Write-InstallError 'Nombre de la clave de desinstalación no válido.'; Exit-Install 2 }

# El proceso no debe quedarse "dentro" de la carpeta que va a modificar o borrar.
try { $tmp = [IO.Path]::GetTempPath(); [IO.Directory]::SetCurrentDirectory($tmp); Set-Location -LiteralPath $tmp } catch { }

foreach ($lib in @('Common', 'SelfTest', 'Audit')) {
    $f = Join-Path $script:Src "lib\$lib.ps1"
    if (-not (Test-Path -LiteralPath $f)) { Write-InstallError "Falta lib\$lib.ps1 junto al instalador. Vuelve a extraer el ZIP completo de ARSNET."; Exit-Install 3 }
    . $f
}
$script:ArsIsAdmin = Get-ArsIsAdmin
$script:ArsCurrentSessionId = $null

# ------------------------------------------------------------ Funciones
function Get-InstallFullPath([string]$Path) { return [IO.Path]::GetFullPath($Path).TrimEnd('\') }

function Test-InstallPathInside([string]$Child, [string]$Parent) {
    $c = (Get-InstallFullPath $Child) + '\'
    $p = (Get-InstallFullPath $Parent) + '\'
    return $c.StartsWith($p, [StringComparison]::OrdinalIgnoreCase)
}

# Devuelve el motivo por el que la carpeta no sirve, o $null si sirve.
function Get-InstallPathError([string]$Path, [switch]$SkipSourceCheck) {
    if (-not $Path) { return 'No se indicó la carpeta.' }
    if ($Path -match '^\\\\') { return 'No se admiten carpetas de red (\\servidor\...).' }
    if ($Path -notmatch '^[A-Za-z]:\\') { return 'Indica una ruta completa, por ejemplo C:\ARSNET.' }
    try { $full = Get-InstallFullPath $Path } catch { return "Ruta no válida: $($_.Exception.Message)" }
    if ($full.Length -le 3) { return 'No se puede usar la raíz de una unidad. Usa una subcarpeta, por ejemplo C:\ARSNET.' }
    if ($env:SystemRoot -and (Test-InstallPathInside $full $env:SystemRoot)) { return 'No se puede usar la carpeta de Windows.' }
    if (-not $SkipSourceCheck) {
        if ((Test-InstallPathInside $full $script:Src) -or (Test-InstallPathInside $script:Src $full)) {
            return "La carpeta de destino coincide con la del paquete ($script:Src). Ejecuta el instalador desde el ZIP extraído o desde el USB, no desde la copia instalada."
        }
    }
    return $null
}

# none: no existe o está vacía · arsnet: ya hay un ARSNET · leftover: solo quedan data\, config.json o tools\
# (restos de una desinstalación o la carpeta alternativa de datos) · foreign: contiene otras cosas.
function Get-InstallFolderKind([string]$Dir) {
    if (-not (Test-Path -LiteralPath $Dir)) { return 'none' }
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return 'foreign' }
    $items = @(Get-ChildItem -LiteralPath $Dir -Force)
    if ($items.Count -eq 0) { return 'none' }
    if ((Test-Path -LiteralPath (Join-Path $Dir 'arsnet.ps1')) -and (Test-Path -LiteralPath (Join-Path $Dir 'VERSION'))) { return 'arsnet' }
    $allowed = @('data', 'config.json', 'tools')
    if (@($items | Where-Object { $allowed -notcontains $_.Name.ToLowerInvariant() }).Count -eq 0) { return 'leftover' }
    return 'foreign'
}

# Procesos de PowerShell que ejecutan algo de esa carpeta (el servidor de ARSNET o sus acciones), salvo este.
function Get-InstallRunningProcesses([string]$Dir) {
    $needle = (Get-InstallFullPath $Dir) + '\'
    try { $procs = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction Stop) } catch { return @() }
    return @($procs | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.IndexOf($needle, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
}

function Compare-InstallVersion([string]$A, [string]$B) {
    $rx = '^(\d+(?:\.\d+){1,3})(?:-(.+))?$'
    $x = [regex]::Match($A.Trim(), $rx); $y = [regex]::Match($B.Trim(), $rx)
    if (-not $x.Success -or -not $y.Success) { return [Math]::Sign([string]::CompareOrdinal($A, $B)) }
    $c = ([version]$x.Groups[1].Value).CompareTo([version]$y.Groups[1].Value)
    if ($c -ne 0) { return [Math]::Sign($c) }
    $pa = $x.Groups[2].Value; $pb = $y.Groups[2].Value
    if (-not $pa -and -not $pb) { return 0 }
    if (-not $pa) { return 1 }
    if (-not $pb) { return -1 }
    return [Math]::Sign([string]::CompareOrdinal($pa, $pb))
}

# Una ruta del manifiesto solo se usa si es relativa, sin '..' y fuera de data\.
function Test-InstallRelPath([string]$Rel) {
    if (-not $Rel) { return $false }
    if ($Rel -match '^[\\/]' -or $Rel -match ':' -or $Rel -match '(^|[\\/])\.\.([\\/]|$)') { return $false }
    if ($Rel -match '^data[\\/]') { return $false }
    return $true
}

function Get-InstallManifestFiles([string]$Dir) {
    $mf = Join-Path $Dir 'MANIFEST.json'
    if (-not (Test-Path -LiteralPath $mf)) { return @() }
    try { $m = Read-ArsJsonFile $mf } catch { return @() }
    if (-not $m -or -not $m.files) { return @() }
    return @($m.files.PSObject.Properties | ForEach-Object { $_.Name } | Where-Object { Test-InstallRelPath $_ })
}

# Herramientas de terceros copiadas en tools\ (no forman parte del paquete).
function Get-InstallToolFiles([string]$Dir) {
    $t = Join-Path $Dir 'tools'
    if (-not (Test-Path -LiteralPath $t)) { return @() }
    $full = Get-InstallFullPath $Dir
    return @(Get-ChildItem -LiteralPath $t -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($full.Length + 1).Replace('\', '/') } | Where-Object { -not (Test-ArsPackageFile $_) })
}

function Get-InstallDataSummary([string]$Dir) {
    $d = Join-Path $Dir 'data'
    if (-not (Test-Path -LiteralPath $d)) { return $null }
    $files = @(Get-ChildItem -LiteralPath $d -Recurse -File -Force -ErrorAction SilentlyContinue)
    $bytes = ($files | Measure-Object -Property Length -Sum).Sum
    if (-not $bytes) { $bytes = 0 }
    $eq = Join-Path $d 'equipos'
    $equipos = 0
    if (Test-Path -LiteralPath $eq) { $equipos = @(Get-ChildItem -LiteralPath $eq -Directory -ErrorAction SilentlyContinue).Count }
    return @{ Files = $files.Count; Bytes = $bytes; Equipos = $equipos }
}

function Copy-InstallFile([string]$From, [string]$To) {
    $dir = Split-Path -Parent $To
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Test-Path -LiteralPath $To) {
        $item = Get-Item -LiteralPath $To -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReadOnly) { $item.Attributes = $item.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly) }
    }
    [IO.File]::Copy($From, $To, $true)
}

# Borra, de abajo arriba, las carpetas vacías que quedan (nunca data\).
function Remove-InstallEmptyDirs([string]$Dir) {
    $data = (Get-InstallFullPath (Join-Path $Dir 'data')) + '\'
    $dirs = @(Get-ChildItem -LiteralPath $Dir -Recurse -Directory -Force -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending)
    foreach ($d in $dirs) {
        if (($d.FullName + '\').StartsWith($data, [StringComparison]::OrdinalIgnoreCase)) { continue }
        if (@(Get-ChildItem -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue).Count -eq 0) {
            try { Remove-Item -LiteralPath $d.FullName -Force } catch { }
        }
    }
}

function New-InstallShortcut([string]$Path, [string]$Target, [string]$Arguments, [string]$WorkDir, [string]$Icon, [string]$Description) {
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $sh = New-Object -ComObject WScript.Shell
    $l = $sh.CreateShortcut($Path)
    $l.TargetPath = $Target
    $l.Arguments = $Arguments
    $l.WorkingDirectory = $WorkDir
    $l.IconLocation = "$Icon,0"
    $l.Description = $Description
    $l.Save()
}

# Solo se borra un acceso directo si es un .lnk que apunta a la carpeta instalada.
function Test-InstallShortcutOwned([string]$Path, [string]$Dir) {
    if (-not $Path -or [IO.Path]::GetExtension($Path) -ne '.lnk' -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try { $l = (New-Object -ComObject WScript.Shell).CreateShortcut($Path) } catch { return $false }
    $needle = (Get-InstallFullPath $Dir) + '\'
    return (("$($l.TargetPath) $($l.Arguments)").IndexOf($needle, [StringComparison]::OrdinalIgnoreCase) -ge 0)
}

function Remove-InstallShortcuts($Paths, [string]$Dir) {
    $removed = 0
    foreach ($p in @($Paths)) {
        if (Test-InstallShortcutOwned ([string]$p) $Dir) {
            Remove-Item -LiteralPath $p -Force
            $removed++
            $parent = Split-Path -Parent $p
            if ((Split-Path -Leaf $parent) -eq 'ARSNET' -and @(Get-ChildItem -LiteralPath $parent -Force -ErrorAction SilentlyContinue).Count -eq 0) {
                Remove-Item -LiteralPath $parent -Force
            }
        }
    }
    return $removed
}

function Test-InstallUninstallKey([string]$Key) {
    return ($Key -and $Key.StartsWith($script:UninstallRoot + '\', [StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Leaf $Key) -match '^[A-Za-z0-9_.-]{1,80}$')
}

# ============================================================ Desinstalación
if ($Uninstall) {
    $dir = $Destination
    if (-not $dir) {
        if (Test-Path -LiteralPath (Join-Path $script:Src 'install.json')) { $dir = $script:Src } else { $dir = Join-Path $env:LOCALAPPDATA 'ARSNET' }
    }
    $err = Get-InstallPathError $dir -SkipSourceCheck
    if ($err) { Write-InstallError $err; Exit-Install 2 }
    $dir = Get-InstallFullPath $dir
    $infoFile = Join-Path $dir 'install.json'
    if (-not (Test-Path -LiteralPath $infoFile)) {
        Write-InstallError "$dir no es una instalación de ARSNET (falta install.json)."
        Write-InstallLine 'Una copia portable (USB o ZIP extraído) no se desinstala: basta con borrar su carpeta.'
        Exit-Install 6
    }
    try { $info = Read-ArsJsonFile $infoFile } catch { $info = $null }
    if (-not $info) { Write-InstallError 'install.json está dañado: no se puede saber qué instaló ARSNET.'; Exit-Install 6 }

    # @(): con un solo proceso, PowerShell devuelve el objeto CIM suelto y .Count no funciona sobre él.
    $running = @(Get-InstallRunningProcesses $dir)
    if ($running.Count) {
        Write-InstallError "ARSNET está abierto desde esta carpeta (PID $(($running | ForEach-Object { $_.ProcessId }) -join ', ')). Ciérralo (Cerrar ARSNET o Ctrl+C en su consola) y vuelve a intentarlo."
        Exit-Install 4
    }

    $pkg = @(Get-InstallManifestFiles $dir)
    $shortcuts = @($info.shortcuts | Where-Object { $_ })
    $key = [string]$info.uninstallKey
    $dataSum = Get-InstallDataSummary $dir
    $tools = @(Get-InstallToolFiles $dir)

    Write-InstallLine "Carpeta:        $dir"
    Write-InstallLine "Versión:        $($info.version)"
    Write-InstallLine "Se eliminan:    archivos del programa ($($pkg.Count)), accesos directos ($($shortcuts.Count))$(if (Test-InstallUninstallKey $key) { ' y la entrada en Configuración > Aplicaciones' })"
    if ($RemoveData) {
        Write-Host ''
        Write-InstallWarn "Se borrará la carpeta COMPLETA, incluidos data\ ($(if ($dataSum) { "$($dataSum.Equipos) equipo(s), $(Format-ArsSize $dataSum.Bytes)" } else { 'vacía' })), config.json y las herramientas de tools\ ($($tools.Count))."
        Write-InstallWarn 'El historial de equipos y sesiones no se puede recuperar. Si lo necesitas, expórtalo antes desde Equipos.'
        if (-not $Yes) {
            $a = Read-Host '  Escribe BORRAR para confirmar'
            if ($a -cne 'BORRAR') { Write-InstallLine 'Cancelado: no se ha borrado nada.' 'Yellow'; Exit-Install 1 }
        }
    } else {
        $keep = @()
        if ($dataSum) { $keep += "data\ ($($dataSum.Equipos) equipo(s), $(Format-ArsSize $dataSum.Bytes))" }
        if (Test-Path -LiteralPath (Join-Path $dir 'config.json')) { $keep += 'config.json' }
        if ($tools.Count) { $keep += "herramientas de tools\ ($($tools.Count))" }
        if ($keep.Count) { Write-InstallLine "Se conservan:   $($keep -join ', ')" }
        Write-Host ''
        if (-not (Confirm-Install '¿Desinstalar ARSNET?')) { Write-InstallLine 'Cancelado: no se ha borrado nada.' 'Yellow'; Exit-Install 1 }
    }

    $removedLinks = Remove-InstallShortcuts $shortcuts $dir
    Write-InstallOk "Accesos directos eliminados: $removedLinks"
    if (Test-InstallUninstallKey $key) {
        if (Test-Path -LiteralPath $key) { Remove-Item -LiteralPath $key -Recurse -Force }
        Write-InstallOk 'Entrada de Configuración > Aplicaciones eliminada.'
    }

    if (-not $RemoveData -and $dataSum) {
        try {
            Initialize-ArsAudit (Join-Path $dir 'data')
            Write-ArsAudit ([ordered]@{ event = 'install.uninstall'; version = [string]$info.version; destination = $dir; shortcuts = $removedLinks; keptData = $true })
        } catch { }
    }

    $failed = New-Object System.Collections.ArrayList
    if ($RemoveData) {
        try { Remove-Item -LiteralPath $dir -Recurse -Force } catch { [void]$failed.Add($_.Exception.Message) }
    } else {
        foreach ($rel in ($pkg + @('MANIFEST.json', 'install.json'))) {
            $p = Join-Path $dir ($rel -replace '/', '\')
            if (Test-Path -LiteralPath $p -PathType Leaf) {
                try {
                    $item = Get-Item -LiteralPath $p -Force
                    if ($item.Attributes -band [IO.FileAttributes]::ReadOnly) { $item.Attributes = $item.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly) }
                    Remove-Item -LiteralPath $p -Force
                } catch { [void]$failed.Add($rel) }
            }
        }
        Remove-InstallEmptyDirs $dir
        if ((Test-Path -LiteralPath $dir) -and @(Get-ChildItem -LiteralPath $dir -Force).Count -eq 0) { Remove-Item -LiteralPath $dir -Force }
    }

    if ($failed.Count) {
        Write-InstallError "No se pudo borrar: $(($failed | Select-Object -First 5) -join ', ')$(if ($failed.Count -gt 5) { ' …' })"
        Write-InstallLine 'Cierra las ventanas que usen esa carpeta y vuelve a ejecutar la desinstalación.'
        Exit-Install 5
    }
    Write-Host ''
    if (Test-Path -LiteralPath $dir) {
        Write-InstallLine 'ARSNET desinstalado. Se conservó en la carpeta:' 'Green'
        Get-ChildItem -LiteralPath $dir -Force | ForEach-Object { Write-InstallLine "  $($_.Name)" }
        Write-InstallLine "Si vuelves a instalar en $dir, ARSNET reutiliza estos datos y tu config.json."
    } else {
        Write-InstallLine "ARSNET desinstalado y carpeta $dir eliminada." 'Green'
    }
    Exit-Install 0
}

# ============================================================ Instalación / actualización
$version = 'dev'
$verFile = Join-Path $script:Src 'VERSION'
if (Test-Path -LiteralPath $verFile) { $version = ([IO.File]::ReadAllText($verFile)).Trim() }

if (Test-ArsRunningFromZip $script:Src) {
    Write-InstallError 'El instalador se está ejecutando desde dentro del ZIP. Extrae el ZIP completo (clic derecho > Extraer todo) y ejecuta INSTALAR-ARSNET.bat desde la carpeta extraída.'
    Exit-Install 3
}

# 1. El paquete de origen debe estar completo e intacto.
$srcCheck = Test-ArsManifest $script:Src
if ($srcCheck.status -eq 'DEV') {
    Write-InstallError 'Falta MANIFEST.json: esta copia no se puede verificar. Instala desde el ZIP oficial de ARSNET.'
    Exit-Install 3
}
if ($srcCheck.status -ne 'OK') {
    Write-InstallError $srcCheck.message
    $list = @($srcCheck.changed) + @($srcCheck.missing) + @($srcCheck.extra)
    if ($list.Count) { Write-InstallLine "Archivos: $(($list | Select-Object -First 8) -join ', ')$(if ($list.Count -gt 8) { ' …' })" }
    Write-InstallLine 'No se instala un paquete alterado. Vuelve a extraer el ZIP original y comprueba su SHA256.'
    Exit-Install 3
}
$newFiles = @(Get-InstallManifestFiles $script:Src)

# 2. Carpeta de destino.
if (-not $Destination) { $Destination = Join-Path $env:LOCALAPPDATA 'ARSNET' }
$err = Get-InstallPathError $Destination
if ($err) { Write-InstallError $err; Exit-Install 2 }
$dest = Get-InstallFullPath $Destination
$kind = Get-InstallFolderKind $dest
if ($kind -eq 'foreign') {
    Write-InstallError "$dest ya existe y contiene otros archivos. Elige una carpeta vacía o nueva, por ejemplo -Destination `"$dest\ARSNET`"."
    Exit-Install 2
}
$running = @(Get-InstallRunningProcesses $dest)
if ($running.Count) {
    Write-InstallError "ARSNET está abierto desde $dest (PID $(($running | ForEach-Object { $_.ProcessId }) -join ', ')). Ciérralo y vuelve a ejecutar el instalador."
    Exit-Install 4
}

$previous = $null
$oldInfo = $null
$mode = 'new'
if ($kind -eq 'arsnet') {
    $pv = Join-Path $dest 'VERSION'
    $previous = ([IO.File]::ReadAllText($pv)).Trim()
    $cmp = Compare-InstallVersion $version $previous
    $mode = if ($cmp -gt 0) { 'update' } elseif ($cmp -eq 0) { 'reinstall' } else { 'downgrade' }
    try { $oldInfo = Read-ArsJsonFile (Join-Path $dest 'install.json') } catch { $oldInfo = $null }
}

# 3. Herramientas de terceros del USB.
$srcTools = @(Get-InstallToolFiles $script:Src)
$copyTools = [bool]$IncludeTools
$toolsBytes = 0
foreach ($t in $srcTools) { $toolsBytes += (Get-Item -LiteralPath (Join-Path $script:Src ($t -replace '/', '\')) -Force).Length }

# 4. Resumen y confirmación.
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$desk = if ($DesktopDir) { $DesktopDir } else { [Environment]::GetFolderPath('Desktop') }
$programs = if ($StartMenuDir) { $StartMenuDir } else { [Environment]::GetFolderPath('Programs') }
$smDir = Join-Path $programs 'ARSNET'
$modeText = @{ new = 'Instalación nueva'; update = "Actualización $previous → $version"; reinstall = "Reinstalación de $version"; downgrade = "Versión ANTERIOR: $previous → $version" }[$mode]

Write-InstallLine "Versión:        $version"
Write-InstallLine "Origen:         $script:Src"
Write-InstallLine "Destino:        $dest"
Write-InstallLine "Usuario:        $env:USERDOMAIN\$env:USERNAME$(if ($script:ArsIsAdmin) { ' (sesión de administrador)' })"
Write-InstallLine "Operación:      $modeText"
Write-InstallLine "Accesos:        $(if ($NoDesktopShortcut) { 'menú Inicio' } else { 'Escritorio y menú Inicio' }) (normal y administrador)"
if (-not $NoUninstallEntry) { Write-InstallLine 'Aplicaciones:   entrada en Configuración > Aplicaciones (HKCU, sin administrador)' }
if ($kind -ne 'none') { Write-InstallLine 'Se conservan:   data\ (historial), config.json y las herramientas de tools\' }
if ($mode -eq 'downgrade') { Write-InstallWarn "La carpeta tiene una versión más nueva ($previous)." }
Write-Host ''
if ($srcTools.Count -and -not $copyTools -and -not $Yes) {
    $copyTools = Confirm-Install "¿Copiar también las $($srcTools.Count) herramientas de terceros de tools\ ($(Format-ArsSize $toolsBytes))?"
}
if (-not (Confirm-Install '¿Continuar?')) { Write-InstallLine 'Cancelado: no se ha copiado nada.' 'Yellow'; Exit-Install 1 }

# 5. Copia.
$newSet = @{}
foreach ($rel in $newFiles) { $newSet[$rel.ToLowerInvariant()] = $true }
$removedOld = 0
$copied = 0
$toolsCopied = 0
try {
    if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
    if ($kind -eq 'arsnet') {
        foreach ($rel in (Get-InstallManifestFiles $dest)) {
            if ($newSet[$rel.ToLowerInvariant()]) { continue }
            $p = Join-Path $dest ($rel -replace '/', '\')
            if (Test-Path -LiteralPath $p -PathType Leaf) { Remove-Item -LiteralPath $p -Force; $removedOld++ }
        }
    }
    foreach ($rel in ($newFiles + @('MANIFEST.json'))) {
        $to = Join-Path $dest ($rel -replace '/', '\')
        Copy-InstallFile (Join-Path $script:Src ($rel -replace '/', '\')) $to
        try { Unblock-File -LiteralPath $to } catch { }
        $copied++
    }
    $cfg = Join-Path $dest 'config.json'
    if (-not (Test-Path -LiteralPath $cfg)) { Copy-InstallFile (Join-Path $script:Src 'config.json') $cfg; try { Unblock-File -LiteralPath $cfg } catch { } }
    # Las herramientas de terceros conservan la marca de descarga: Windows debe seguir avisando de su origen.
    if ($copyTools) {
        foreach ($rel in $srcTools) { Copy-InstallFile (Join-Path $script:Src ($rel -replace '/', '\')) (Join-Path $dest ($rel -replace '/', '\')); $toolsCopied++ }
    }
    Remove-InstallEmptyDirs $dest
} catch {
    Write-InstallError "Error al copiar: $($_.Exception.Message)"
    if ($dest -match '\\Program Files') { Write-InstallLine 'Instalar en Program Files requiere administrador: usa la carpeta por defecto o otra de tu usuario.' }
    Write-InstallLine 'Vuelve a ejecutar el instalador. Tus datos (data\) no se han tocado.'
    Exit-Install 5
}
Write-InstallOk "Archivos copiados: $copied$(if ($removedOld) { " · obsoletos eliminados: $removedOld" })$(if ($toolsCopied) { " · herramientas: $toolsCopied" })"

# 6. Verificación de la copia.
$check = Test-ArsManifest $dest
if (@($check.changed).Count -or @($check.missing).Count -or $check.status -eq 'DEV') {
    Write-InstallError "La copia instalada no coincide con el paquete: $($check.message)"
    Write-InstallLine 'No se crean los accesos directos. Vuelve a ejecutar el instalador.'
    Exit-Install 5
}
if (@($check.extra).Count) { Write-InstallWarn "Hay archivos que no son del paquete en $dest : $(($check.extra | Select-Object -First 5) -join ', '). ARSNET lo indicará en Integridad." }
else { Write-InstallOk 'Integridad verificada (SHA256 de MANIFEST.json).' }

# 7. Accesos directos (se rehacen en cada instalación).
$icon = Join-Path $dest 'static\img\arsnet.ico'
if ($oldInfo -and $oldInfo.shortcuts) { [void](Remove-InstallShortcuts @($oldInfo.shortcuts) $dest) }
$uninstArgs = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File `"$dest\Install-ARSNET.ps1`" -Uninstall -Destination `"$dest`""
$links = New-Object System.Collections.ArrayList
$defs = New-Object System.Collections.ArrayList
if (-not $NoDesktopShortcut) {
    [void]$defs.Add(@{ Path = (Join-Path $desk 'ARSNET.lnk'); Target = "$dest\START-ARSNET.bat"; Args = ''; Work = $dest; Desc = $script:ProductName })
    [void]$defs.Add(@{ Path = (Join-Path $desk 'ARSNET (Administrador).lnk'); Target = "$dest\START-ARSNET-ADMIN.bat"; Args = ''; Work = $dest; Desc = 'ARSNET como administrador (pide UAC)' })
}
[void]$defs.Add(@{ Path = (Join-Path $smDir 'ARSNET PC Maintenance Toolkit.lnk'); Target = "$dest\START-ARSNET.bat"; Args = ''; Work = $dest; Desc = $script:ProductName })
[void]$defs.Add(@{ Path = (Join-Path $smDir 'ARSNET (Administrador).lnk'); Target = "$dest\START-ARSNET-ADMIN.bat"; Args = ''; Work = $dest; Desc = 'ARSNET como administrador (pide UAC)' })
[void]$defs.Add(@{ Path = (Join-Path $smDir 'Guía de uso.lnk'); Target = (Join-Path $env:SystemRoot 'notepad.exe'); Args = "`"$dest\GUIA-DE-USO.md`""; Work = $dest; Desc = 'Guía de uso de ARSNET para personas sin conocimientos técnicos' })
[void]$defs.Add(@{ Path = (Join-Path $smDir 'Desinstalar ARSNET.lnk'); Target = $psExe; Args = $uninstArgs; Work = $env:USERPROFILE; Desc = 'Desinstala ARSNET (conserva data\ y config.json)' })
try {
    foreach ($d in $defs) {
        New-InstallShortcut $d.Path $d.Target $d.Args $d.Work $icon $d.Desc
        [void]$links.Add($d.Path)
    }
    Write-InstallOk "Accesos directos: $($links.Count)"
} catch { Write-InstallWarn "No se pudieron crear todos los accesos directos: $($_.Exception.Message)" }

# 8. Configuración > Aplicaciones.
$key = $null
$installedAt = Get-ArsNowIso
if ($oldInfo -and $oldInfo.installedAt) { $installedAt = [string]$oldInfo.installedAt }
if ($oldInfo -and $oldInfo.uninstallKey -and (Test-InstallUninstallKey ([string]$oldInfo.uninstallKey)) -and ([string]$oldInfo.uninstallKey -ne (Join-Path $script:UninstallRoot $UninstallKeyName))) {
    if (Test-Path -LiteralPath ([string]$oldInfo.uninstallKey)) { Remove-Item -LiteralPath ([string]$oldInfo.uninstallKey) -Recurse -Force }
}
if (-not $NoUninstallEntry) {
    try {
        $key = Join-Path $script:UninstallRoot $UninstallKeyName
        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
        $kb = 0
        foreach ($rel in $newFiles) { $kb += (Get-Item -LiteralPath (Join-Path $dest ($rel -replace '/', '\')) -Force).Length }
        $kb = [int][Math]::Ceiling($kb / 1KB)
        $strings = [ordered]@{
            DisplayName          = $script:ProductName
            DisplayVersion       = $version
            Publisher            = 'ARSNET'
            Comments             = 'Consola local de mantenimiento y diagnóstico de Windows 10/11'
            InstallLocation      = $dest
            DisplayIcon          = $icon
            InstallDate          = ([datetime]::Parse($installedAt.Substring(0, 10))).ToString('yyyyMMdd')
            UninstallString      = "`"$psExe`" $uninstArgs"
            QuietUninstallString = "`"$psExe`" $uninstArgs -Yes"
        }
        foreach ($n in $strings.Keys) { New-ItemProperty -LiteralPath $key -Name $n -Value $strings[$n] -PropertyType String -Force | Out-Null }
        foreach ($n in @('NoModify', 'NoRepair')) { New-ItemProperty -LiteralPath $key -Name $n -Value 1 -PropertyType DWord -Force | Out-Null }
        New-ItemProperty -LiteralPath $key -Name 'EstimatedSize' -Value $kb -PropertyType DWord -Force | Out-Null
        Write-InstallOk 'Añadido a Configuración > Aplicaciones.'
    } catch {
        Write-InstallWarn "No se pudo añadir a Configuración > Aplicaciones: $($_.Exception.Message). Desinstala desde el menú Inicio."
        $key = $null
    }
} elseif ($oldInfo -and $oldInfo.uninstallKey -and (Test-InstallUninstallKey ([string]$oldInfo.uninstallKey)) -and (Test-Path -LiteralPath ([string]$oldInfo.uninstallKey))) {
    Remove-Item -LiteralPath ([string]$oldInfo.uninstallKey) -Recurse -Force
}

# 9. Registro de la instalación (lo usa el desinstalador) y auditoría.
$info = [ordered]@{
    product         = $script:ProductName
    version         = $version
    installedAt     = $installedAt
    updatedAt       = $(if ($mode -ne 'new') { Get-ArsNowIso } else { $null })
    previousVersion = $previous
    source          = $script:Src
    installedBy     = "$env:USERDOMAIN\$env:USERNAME"
    shortcuts       = @($links)
    uninstallKey    = $key
}
Write-ArsJsonFile (Join-Path $dest 'install.json') $info
try {
    Initialize-ArsAudit (Join-Path $dest 'data')
    Write-ArsAudit ([ordered]@{ event = "install.$mode"; version = $version; previous = $previous; destination = $dest; source = $script:Src; shortcuts = $links.Count; uninstallEntry = [bool]$key; toolsCopied = $toolsCopied })
} catch { Write-InstallWarn "No se pudo escribir la auditoría: $($_.Exception.Message)" }

Write-Host ''
Write-InstallLine "ARSNET $version instalado en $dest" 'Green'
Write-InstallLine "Ábrelo con el acceso directo ARSNET$(if (-not $NoDesktopShortcut) { ' del Escritorio o' }) del menú Inicio > ARSNET."
Write-InstallLine 'Para desinstalar: Configuración > Aplicaciones > ARSNET PC Maintenance Toolkit, o menú Inicio > ARSNET > Desinstalar ARSNET.'
Exit-Install 0

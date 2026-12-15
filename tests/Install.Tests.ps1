# Pruebas de la Fase 5: Install-ARSNET.ps1 se ejecuta en procesos aparte sobre carpetas de %TEMP%.
# El Escritorio, el menú Inicio y la clave de Configuración > Aplicaciones se sustituyen por carpetas temporales y
# una clave de prueba con nombre aleatorio: las pruebas no tocan los accesos directos ni la instalación reales.
# Se carga desde Run-Tests.ps1 (Unitarias), después de Pro.Tests.ps1.

Write-Section 'Fase 5: instalador y desinstalador'
. (Join-Path $Tk 'lib\SelfTest.ps1')

$instTmp = Join-Path ([IO.Path]::GetTempPath()) ('arsnet-inst-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $instTmp -Force | Out-Null
$instTmp = [IO.Path]::GetFullPath($instTmp)
$instSrc = Join-Path $instTmp 'src\ARSNET_PC_Maintenance_Toolkit'
$instScript = Join-Path $instSrc 'Install-ARSNET.ps1'
$instDest = Join-Path $instTmp 'inst\ARSNET'
$instDesk = Join-Path $instTmp 'desk'
$instSm = Join-Path $instTmp 'sm'
$instKeyName = 'ARSNET_Test_' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$instKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$instKeyName"
$instPs = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$instCommon = @('-Yes', '-DesktopDir', $instDesk, '-StartMenuDir', $instSm, '-UninstallKeyName', $instKeyName)
$instFake = $null

function Invoke-InstallTest([string]$Script, [string[]]$Arguments) {
    $out = & $instPs -NoLogo -NoProfile -ExecutionPolicy Bypass -File $Script @Arguments
    return @{ Code = $LASTEXITCODE; Out = (@($out) -join ' | ') }
}
function Get-InstallTestAudit {
    $f = @(Get-ChildItem -LiteralPath (Join-Path $instDest 'data\audit') -Filter 'audit-*.jsonl' -ErrorAction SilentlyContinue)
    if (-not $f.Count) { return '' }
    return (($f | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n")
}

try {
    # Paquete de prueba: copia del toolkit + MANIFEST.json, con una herramienta de terceros simulada en tools\.
    $tkFull = [IO.Path]::GetFullPath($Tk).TrimEnd('\')
    foreach ($f in (Get-ChildItem -LiteralPath $Tk -Recurse -File)) {
        $rel = $f.FullName.Substring($tkFull.Length + 1)
        if (-not ((Test-ArsPackageFile $rel) -or $rel -eq 'config.json')) { continue }
        $to = Join-Path $instSrc $rel
        $d = Split-Path -Parent $to
        if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
        Copy-Item -LiteralPath $f.FullName -Destination $to
    }
    $fakeTool = Join-Path $instSrc 'tools\FakeTool\fake.exe'
    New-Item -ItemType Directory -Path (Split-Path -Parent $fakeTool) -Force | Out-Null
    [IO.File]::WriteAllText($fakeTool, 'herramienta simulada')
    # Versión fija del paquete de prueba: así las pruebas no dependen de la versión real de toolkit\VERSION.
    [IO.File]::WriteAllText((Join-Path $instSrc 'VERSION'), '1.0.0-test')
    [void](New-ArsManifest $instSrc 'ARSNET_PC_Maintenance_Toolkit' '1.0.0-test' '2026-12-14')
    Assert-True ((Test-ArsManifest $instSrc).status -eq 'OK') 'Paquete de prueba con MANIFEST.json válido'
    Assert-True (-not (Test-ArsPackageFile 'tools/FakeTool/fake.exe') -and -not (Test-ArsPackageFile 'install.json') -and -not (Test-ArsPackageFile 'data/x.json') -and (Test-ArsPackageFile 'tools/tools.json')) 'Manifiesto: fuera quedan data\, install.json y herramientas de terceros'
    # Marca de descarga (Mark of the Web) en un archivo del paquete: la copia instalada no debe conservarla.
    Set-Content -LiteralPath (Join-Path $instSrc 'START-ARSNET.bat') -Stream 'Zone.Identifier' -Value "[ZoneTransfer]`r`nZoneId=3"

    # ------------------------------------------------------------ Rechazos (no deben copiar nada)
    $devDest = Join-Path $instTmp 'dev'
    $r = Invoke-InstallTest (Join-Path $Tk 'Install-ARSNET.ps1') (@('-Destination', $devDest) + $instCommon)
    Assert-True ($r.Code -eq 3 -and -not (Test-Path -LiteralPath $devDest)) 'Instalador: copia de desarrollo sin MANIFEST.json rechazada (3)' $r.Out

    $foreign = Join-Path $instTmp 'ajena'
    New-Item -ItemType Directory -Path $foreign -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $foreign 'doc.txt'), 'archivo del usuario')
    $r = Invoke-InstallTest $instScript (@('-Destination', $foreign) + $instCommon)
    Assert-True ($r.Code -eq 2 -and @(Get-ChildItem -LiteralPath $foreign).Count -eq 1) 'Instalador: carpeta con otros archivos rechazada sin copiar nada (2)' $r.Out
    $r = Invoke-InstallTest $instScript (@('-Destination', 'C:\') + $instCommon)
    Assert-True ($r.Code -eq 2) 'Instalador: raíz de unidad rechazada (2)'
    $winDest = Join-Path $env:SystemRoot 'ARSNET-test'
    $r = Invoke-InstallTest $instScript (@('-Destination', $winDest) + $instCommon)
    Assert-True ($r.Code -eq 2 -and -not (Test-Path -LiteralPath $winDest)) 'Instalador: carpeta de Windows rechazada (2)'
    $r = Invoke-InstallTest $instScript (@('-Destination', '\\servidor\compartida\ARSNET') + $instCommon)
    Assert-True ($r.Code -eq 2) 'Instalador: carpeta de red rechazada (2)'
    $r = Invoke-InstallTest $instScript (@('-Destination', $instSrc) + $instCommon)
    Assert-True ($r.Code -eq 2) 'Instalador: no se instala sobre la carpeta del propio paquete (2)'
    $r = Invoke-InstallTest $instScript (@('-Destination', $instDest, '-RemoveData') + $instCommon)
    Assert-True ($r.Code -eq 2 -and -not (Test-Path -LiteralPath $instDest)) 'Instalador: -RemoveData sin -Uninstall rechazado (2)'

    $commonPs1 = Join-Path $instSrc 'lib\Common.ps1'
    $orig = [IO.File]::ReadAllBytes($commonPs1)
    [IO.File]::AppendAllText($commonPs1, "`r`n# alterado")
    $r = Invoke-InstallTest $instScript (@('-Destination', $instDest) + $instCommon)
    [IO.File]::WriteAllBytes($commonPs1, $orig)
    Assert-True ($r.Code -eq 3 -and -not (Test-Path -LiteralPath $instDest)) 'Instalador: paquete alterado (SHA256 distinto) rechazado sin copiar nada (3)' $r.Out

    # ------------------------------------------------------------ Instalación nueva
    $r = Invoke-InstallTest $instScript (@('-Destination', $instDest) + $instCommon)
    Assert-True ($r.Code -eq 0) 'Instalador: instalación nueva (0)' $r.Out
    $chk = Test-ArsManifest $instDest
    Assert-True ($chk.status -eq 'OK') 'Instalación: la copia valida su MANIFEST.json' $chk.message
    $info = Read-ArsJsonFile (Join-Path $instDest 'install.json')
    Assert-True ($info -and $info.version -eq '1.0.0-test' -and @($info.shortcuts).Count -eq 6 -and $info.uninstallKey -eq $instKey) 'Instalación: install.json con versión, 6 accesos directos y la clave de Aplicaciones'
    Assert-True (Test-Path -LiteralPath (Join-Path $instDest 'config.json')) 'Instalación: config.json copiado'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $instDest 'tools\FakeTool\fake.exe'))) 'Instalación: sin -IncludeTools no copia herramientas de terceros'
    $motw = Get-Item -LiteralPath (Join-Path $instDest 'START-ARSNET.bat') -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue
    Assert-True ($null -eq $motw) 'Instalación: los archivos del paquete quedan sin marca de descarga'
    $sh = New-Object -ComObject WScript.Shell
    $lnk = $sh.CreateShortcut((Join-Path $instDesk 'ARSNET.lnk'))
    Assert-True ($lnk.TargetPath -eq (Join-Path $instDest 'START-ARSNET.bat') -and $lnk.IconLocation -like '*\static\img\arsnet.ico,0') 'Acceso del Escritorio: START-ARSNET.bat con el icono de ARSNET' "$($lnk.TargetPath) $($lnk.IconLocation)"
    $lnk = $sh.CreateShortcut((Join-Path $instDesk 'ARSNET (Administrador).lnk'))
    Assert-True ($lnk.TargetPath -eq (Join-Path $instDest 'START-ARSNET-ADMIN.bat')) 'Acceso de administrador: START-ARSNET-ADMIN.bat (UAC)'
    $lnk = $sh.CreateShortcut((Join-Path $instSm 'ARSNET\Desinstalar ARSNET.lnk'))
    Assert-True ($lnk.Arguments -match '-Uninstall' -and $lnk.Arguments.Contains($instDest)) 'Menú Inicio: acceso Desinstalar ARSNET'
    $lnk = $sh.CreateShortcut((Join-Path $instSm ([string]::Concat('ARSNET\Gu', [char]0xED, 'a de uso.lnk'))))
    $guide = Join-Path $instDest 'GUIA-DE-USO.md'
    Assert-True ($lnk.Arguments.Contains($guide) -and (Test-Path -LiteralPath $guide)) 'Menú Inicio: Guía de uso abre GUIA-DE-USO.md, copiada con el paquete' $lnk.Arguments
    Assert-True (@(Get-ChildItem -LiteralPath (Join-Path $instSm 'ARSNET') -Filter '*.lnk').Count -eq 4) 'Menú Inicio: 4 accesos (normal, administrador, guía y desinstalar)'
    $k = Get-ItemProperty -LiteralPath $instKey -ErrorAction SilentlyContinue
    Assert-True ($k -and $k.DisplayVersion -eq '1.0.0-test' -and $k.InstallLocation -eq $instDest -and $k.UninstallString -match '-Uninstall' -and $k.NoModify -eq 1 -and $k.EstimatedSize -gt 0) 'Configuración > Aplicaciones: entrada en HKCU con versión, carpeta y desinstalador'
    Assert-True ((Get-InstallTestAudit) -match '"install\.new"') 'Instalación: queda en la auditoría (data\audit)'

    # ------------------------------------------------------------ ARSNET abierto desde la carpeta instalada
    $instFake = Start-Process -FilePath $instPs -ArgumentList ('-NoLogo -NoProfile -Command "Start-Sleep -Seconds 60 #' + $instDest + '\arsnet.ps1"') -WindowStyle Hidden -PassThru
    Start-Sleep -Milliseconds 500
    $r = Invoke-InstallTest $instScript (@('-Destination', $instDest) + $instCommon)
    Assert-True ($r.Code -eq 4) 'Instalador: no actualiza mientras ARSNET está abierto desde esa carpeta (4)' $r.Out
    $r = Invoke-InstallTest (Join-Path $instDest 'Install-ARSNET.ps1') @('-Uninstall', '-Yes')
    Assert-True ($r.Code -eq 4 -and (Test-Path -LiteralPath (Join-Path $instDest 'arsnet.ps1'))) 'Desinstalador: no borra nada mientras ARSNET está abierto (4)' $r.Out
    Stop-Process -Id $instFake.Id -Force
    $instFake = $null

    # ------------------------------------------------------------ Actualización
    $sesFile = Join-Path $instDest 'data\equipos\PC-TEST\ses.json'
    New-Item -ItemType Directory -Path (Split-Path -Parent $sesFile) -Force | Out-Null
    [IO.File]::WriteAllText($sesFile, '{"id":"PC-TEST"}')
    $cfgPath = Join-Path $instDest 'config.json'
    $cfg = Read-ArsJsonFile $cfgPath
    $cfg.company.name = 'Mi Empresa de Prueba'
    [IO.File]::WriteAllText($cfgPath, (ConvertTo-Json $cfg -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    # Un archivo que el paquete anterior traía y el nuevo ya no: debe desaparecer.
    $mfPath = Join-Path $instDest 'MANIFEST.json'
    $mf = Read-ArsJsonFile $mfPath
    $mf.files | Add-Member -NotePropertyName 'lib/Obsoleto.ps1' -NotePropertyValue ('0' * 64)
    [IO.File]::WriteAllText($mfPath, (ConvertTo-Json $mf -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText((Join-Path $instDest 'lib\Obsoleto.ps1'), '# versión anterior')
    $userTool = Join-Path $instDest 'tools\MiHerramienta\mi.exe'
    New-Item -ItemType Directory -Path (Split-Path -Parent $userTool) -Force | Out-Null
    [IO.File]::WriteAllText($userTool, 'herramienta del técnico')
    [IO.File]::WriteAllText((Join-Path $instSrc 'VERSION'), '9.9.9-test')
    [void](New-ArsManifest $instSrc 'ARSNET_PC_Maintenance_Toolkit' '9.9.9-test' '2026-12-14')
    $before = $info.installedAt

    $r = Invoke-InstallTest $instScript (@('-Destination', $instDest, '-IncludeTools') + $instCommon)
    Assert-True ($r.Code -eq 0) 'Actualización 1.0.0-test → 9.9.9-test (0)' $r.Out
    $info = Read-ArsJsonFile (Join-Path $instDest 'install.json')
    Assert-True ($info.version -eq '9.9.9-test' -and $info.previousVersion -eq '1.0.0-test' -and $info.installedAt -eq $before -and $info.updatedAt) 'Actualización: install.json con versión anterior y fecha de instalación original'
    Assert-True ((Test-Path -LiteralPath $sesFile) -and (Read-ArsJsonFile $cfgPath).company.name -eq 'Mi Empresa de Prueba') 'Actualización: conserva data\ y config.json del técnico'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $instDest 'lib\Obsoleto.ps1'))) 'Actualización: borra los archivos que el paquete nuevo ya no trae'
    Assert-True ((Test-Path -LiteralPath $userTool) -and (Test-Path -LiteralPath (Join-Path $instDest 'tools\FakeTool\fake.exe'))) 'Actualización: conserva las herramientas de tools\ y copia las del USB con -IncludeTools'
    Assert-True ((Test-ArsManifest $instDest).status -eq 'OK') 'Actualización: la copia valida su MANIFEST.json'
    Assert-True ((Get-ItemProperty -LiteralPath $instKey).DisplayVersion -eq '9.9.9-test') 'Actualización: la entrada de Aplicaciones muestra la versión nueva'
    Assert-True ((Get-InstallTestAudit) -match '"install\.update"') 'Actualización: queda en la auditoría'

    # ------------------------------------------------------------ Desinstalación (lanzada desde la propia copia instalada)
    $r = Invoke-InstallTest $instScript @('-Uninstall', '-Destination', $foreign, '-Yes')
    Assert-True ($r.Code -eq 6 -and (Test-Path -LiteralPath (Join-Path $foreign 'doc.txt'))) 'Desinstalador: rechaza una carpeta que no instaló (6)' $r.Out

    $r = Invoke-InstallTest (Join-Path $instDest 'Install-ARSNET.ps1') @('-Uninstall', '-Yes')
    Assert-True ($r.Code -eq 0) 'Desinstalación desde la carpeta instalada (0)' $r.Out
    Assert-True (@(Get-ChildItem -LiteralPath $instDesk -ErrorAction SilentlyContinue).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $instSm 'ARSNET'))) 'Desinstalación: borra los accesos directos y la carpeta del menú Inicio'
    Assert-True (-not (Test-Path -LiteralPath $instKey)) 'Desinstalación: borra la entrada de Configuración > Aplicaciones'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $instDest 'arsnet.ps1')) -and -not (Test-Path -LiteralPath (Join-Path $instDest 'lib')) -and -not (Test-Path -LiteralPath (Join-Path $instDest 'install.json'))) 'Desinstalación: borra los archivos del programa'
    Assert-True ((Test-Path -LiteralPath $sesFile) -and (Test-Path -LiteralPath $cfgPath)) 'Desinstalación: conserva data\ y config.json'
    Assert-True ((Test-Path -LiteralPath $userTool) -and (Test-Path -LiteralPath (Join-Path $instDest 'tools\FakeTool\fake.exe'))) 'Desinstalación: no borra herramientas de terceros'
    Assert-True ((Get-InstallTestAudit) -match '"install\.uninstall"') 'Desinstalación: queda en la auditoría de data\'

    # Reinstalar sobre los restos reutiliza datos y configuración.
    $r = Invoke-InstallTest $instScript (@('-Destination', $instDest) + $instCommon)
    Assert-True ($r.Code -eq 0 -and (Test-Path -LiteralPath $sesFile) -and (Read-ArsJsonFile $cfgPath).company.name -eq 'Mi Empresa de Prueba') 'Reinstalación sobre los restos: reutiliza data\ y config.json' $r.Out

    $r = Invoke-InstallTest (Join-Path $instDest 'Install-ARSNET.ps1') @('-Uninstall', '-RemoveData', '-Yes')
    Assert-True ($r.Code -eq 0 -and -not (Test-Path -LiteralPath $instDest) -and -not (Test-Path -LiteralPath $instKey)) 'Desinstalación con -RemoveData: borra la carpeta completa' $r.Out
} finally {
    if ($instFake) { try { Stop-Process -Id $instFake.Id -Force } catch { } }
    if (Test-Path -LiteralPath $instKey) { Remove-Item -LiteralPath $instKey -Recurse -Force }
    Remove-Item -LiteralPath $instTmp -Recurse -Force -ErrorAction SilentlyContinue
}

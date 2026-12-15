# ARSNET - autodiagnóstico del entorno (START-ARSNET.bat -SelfTest). No modifica nada.

# ¿Forma parte del paquete (y por tanto de MANIFEST.json) este archivo? Ruta relativa con / o \.
# Fuera del paquete: data\ (datos del técnico), config.json (editable), install.json (lo escribe el instalador),
# MANIFEST.json y las herramientas de terceros de tools\ (del paquete solo son tools.json y LEEME-tools.md).
function Test-ArsPackageFile([string]$Rel) {
    $r = $Rel.Replace('\', '/')
    if ($r -match '^data/' -or $r -eq 'MANIFEST.json' -or $r -eq 'config.json' -or $r -eq 'install.json') { return $false }
    if ($r -match '^tools/' -and $r -notmatch '^tools/(tools\.json|LEEME-tools\.md)$') { return $false }
    return $true
}

# Escribe MANIFEST.json con el SHA256 de cada archivo del paquete, en orden ordinal para que el resultado no
# dependa del idioma del equipo. Lo usan build\Build-Release.ps1 y las pruebas del instalador.
function New-ArsManifest([string]$Root, [string]$Name, [string]$Version, [string]$Released) {
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    $rels = [string[]]@(Get-ChildItem -LiteralPath $Root -Recurse -File | ForEach-Object { $_.FullName.Substring($rootFull.Length + 1).Replace('\', '/') } | Where-Object { Test-ArsPackageFile $_ })
    [Array]::Sort($rels, [StringComparer]::Ordinal)
    $files = [ordered]@{}
    foreach ($rel in $rels) { $files[$rel] = (Get-FileHash -LiteralPath (Join-Path $Root ($rel -replace '/', '\')) -Algorithm SHA256).Hash }
    $m = [ordered]@{ name = $Name; version = $Version; released = $Released; algorithm = 'SHA256'; files = $files }
    [IO.File]::WriteAllText((Join-Path $Root 'MANIFEST.json'), (ConvertTo-Json $m -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    return $m
}

function Test-ArsManifest([string]$Root) {
    $mf = Join-Path $Root 'MANIFEST.json'
    if (-not (Test-Path -LiteralPath $mf)) {
        return [ordered]@{ status = 'DEV'; message = 'Sin MANIFEST.json (copia de desarrollo): no se verifica la integridad.'; changed = @(); missing = @(); extra = @() }
    }
    $m = Read-ArsJsonFile $mf
    $changed = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $known = @{}
    foreach ($p in $m.files.PSObject.Properties) {
        $known[$p.Name.ToLowerInvariant()] = $true
        $full = Join-Path $Root ($p.Name -replace '/', '\')
        if (-not (Test-Path -LiteralPath $full)) { [void]$missing.Add($p.Name); continue }
        $h = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash
        if ($h -ne $p.Value) { [void]$changed.Add($p.Name) }
    }
    $extra = New-Object System.Collections.ArrayList
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    # -Include no funciona con -LiteralPath en PowerShell 5.1: se filtra por extensión.
    $codeExt = @('.ps1', '.psm1', '.bat', '.cmd', '.js', '.html', '.css')
    Get-ChildItem -LiteralPath $Root -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $codeExt -contains $_.Extension.ToLowerInvariant() } | ForEach-Object {
        $rel = $_.FullName.Substring($rootFull.Length + 1).Replace('\', '/')
        if ($rel -notmatch '^(data|tools)/' -and -not $known[$rel.ToLowerInvariant()]) { [void]$extra.Add($rel) }
    }
    $status = 'OK'
    $message = "Integridad verificada ($($known.Count) archivos, versión $($m.version))."
    if ($changed.Count -or $missing.Count -or $extra.Count) {
        $status = 'MODIFIED'
        $message = "Archivos del toolkit modificados ($($changed.Count)), faltantes ($($missing.Count)) o añadidos ($($extra.Count)) respecto al paquete original."
    }
    return [ordered]@{ status = $status; message = $message; changed = $changed; missing = $missing; extra = $extra }
}

function Select-ArsDataDir([string]$Root) {
    $candidate = Join-Path $Root 'data'
    try {
        if (-not (Test-Path -LiteralPath $candidate)) { New-Item -ItemType Directory -Path $candidate -Force | Out-Null }
        $probe = Join-Path $candidate (".write-test-{0}" -f $PID)
        [IO.File]::WriteAllText($probe, 'ok')
        Remove-Item -LiteralPath $probe -Force
        return @{ Path = $candidate; Fallback = $false }
    } catch {
        $fb = Join-Path $env:LOCALAPPDATA 'ARSNET\data'
        if (-not (Test-Path -LiteralPath $fb)) { New-Item -ItemType Directory -Path $fb -Force | Out-Null }
        return @{ Path = $fb; Fallback = $true }
    }
}

function Test-ArsRunningFromZip([string]$Root) {
    return ($Root -match '\.zip\\' -or $Root -match '\\Temp\d*_[^\\]*\.zip')
}

function Invoke-ArsSelfTest([string]$Root, [int]$StartPort, [int]$EndPort) {
    $results = New-Object System.Collections.ArrayList
    function Add-Check([string]$Status, [string]$Name, [string]$Detail, [string]$Fix = '') {
        [void]$results.Add([pscustomobject]@{ Status = $Status; Name = $Name; Detail = $Detail; Fix = $Fix })
    }

    # Windows
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        $build = [int]$os.BuildNumber
        if ($build -ge 10240) { Add-Check 'PASS' 'Windows' "$($os.Caption) (build $build)" }
        else { Add-Check 'FAIL' 'Windows' "$($os.Caption) (build $build)" 'ARSNET está diseñado para Windows 10/11.' }
    } catch { Add-Check 'FAIL' 'WMI / CIM' $_.Exception.Message 'Ejecuta: winmgmt /verifyrepository  (y como admin, si está dañado: winmgmt /salvagerepository)' }

    # PowerShell
    $v = $PSVersionTable.PSVersion
    if ($PSVersionTable.PSEdition -eq 'Core') { Add-Check 'WARNING' 'PowerShell' "PowerShell $v (Core)" 'Usa START-ARSNET.bat, que ejecuta Windows PowerShell 5.1.' }
    elseif ($v.Major -eq 5 -and $v.Minor -ge 1) { Add-Check 'PASS' 'PowerShell' "Windows PowerShell $v" }
    else { Add-Check 'FAIL' 'PowerShell' "PowerShell $v" 'Se requiere Windows PowerShell 5.1 (incluido en Windows 10/11).' }

    $lm = $ExecutionContext.SessionState.LanguageMode
    if ($lm -eq 'FullLanguage') { Add-Check 'PASS' 'Language Mode' $lm }
    else { Add-Check 'FAIL' 'Language Mode' $lm 'El equipo aplica AppLocker/WDAC (Constrained Language Mode). ARSNET no puede funcionar sin autorización del administrador de TI.' }

    try {
        $pol = Get-ExecutionPolicy -List | ForEach-Object { "$($_.Scope)=$($_.ExecutionPolicy)" }
        $gpo = Get-ExecutionPolicy -Scope MachinePolicy
        if ($gpo -ne 'Undefined' -and $gpo -ne 'Bypass' -and $gpo -ne 'Unrestricted') {
            Add-Check 'WARNING' 'Execution Policy' ($pol -join ', ') 'Una directiva de grupo (GPO) fija la política. Si el arranque falla, consulta con TI.'
        } else { Add-Check 'PASS' 'Execution Policy' ($pol -join ', ') }
    } catch { Add-Check 'WARNING' 'Execution Policy' $_.Exception.Message }

    # Privilegios
    if (Get-ArsIsAdmin) { Add-Check 'PASS' 'Administrador' 'Sesión elevada: todas las acciones disponibles.' }
    else { Add-Check 'INFO' 'Administrador' 'Sin elevar: diagnósticos de lectura disponibles; reparaciones y SMART requieren START-ARSNET-ADMIN.bat.' }

    Add-Check 'INFO' 'Arquitectura' ("SO {0} bits, proceso {1} bits" -f $(if ([Environment]::Is64BitOperatingSystem) { 64 } else { 32 }), $(if ([Environment]::Is64BitProcess) { 64 } else { 32 }))

    # Carpeta
    if (Test-ArsRunningFromZip $Root) { Add-Check 'FAIL' 'Ubicación' $Root 'Parece que se ejecuta desde dentro del ZIP. Extrae el ZIP completo (clic derecho > Extraer todo) y ejecuta desde la carpeta extraída.' }
    else { Add-Check 'PASS' 'Ubicación' $Root }

    $required = @('arsnet.ps1', 'VERSION', 'config.json', 'lib\Common.ps1', 'lib\Http.ps1', 'lib\Api.ps1', 'lib\Parsers.ps1', 'lib\Sessions.ps1', 'lib\Report.ps1',
        'actions\worker.ps1', 'actions\Diag.System.ps1', 'actions\Diag.Repair.ps1', 'actions\Diag.Report.ps1', 'actions\Diag.Events.ps1',
        'actions\Diag.Security.ps1', 'actions\Diag.Update.ps1', 'actions\Diag.Network.ps1', 'actions\Diag.Hardware.ps1', 'actions\Diag.Software.ps1',
        'actions\Diag.Performance.ps1', 'static\index.html', 'static\js\app.js')
    $miss = @($required | Where-Object { -not (Test-Path -LiteralPath (Join-Path $Root $_)) })
    if ($miss.Count) { Add-Check 'FAIL' 'Archivos' ("Faltan: " + ($miss -join ', ')) 'Vuelve a extraer el ZIP completo.' }
    else { Add-Check 'PASS' 'Archivos' 'Archivos principales presentes.' }

    $blocked = @(Get-ChildItem -LiteralPath $Root -Recurse -File -ErrorAction SilentlyContinue | Where-Object { Get-Item -LiteralPath $_.FullName -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue })
    if ($blocked.Count) { Add-Check 'WARNING' 'Archivos bloqueados' "$($blocked.Count) archivos marcados como descargados de Internet." "Get-ChildItem -Path `"$Root`" -Recurse | Unblock-File" }
    else { Add-Check 'PASS' 'Archivos bloqueados' 'Ninguno (ARSNET quita la marca de descarga de su propia carpeta al iniciar).' }

    $dd = Select-ArsDataDir $Root
    if ($dd.Fallback) { Add-Check 'WARNING' 'Carpeta de datos' "Solo lectura; se usará $($dd.Path)" 'Copia el toolkit a una carpeta o USB con escritura para guardar el historial junto al toolkit.' }
    else { Add-Check 'PASS' 'Carpeta de datos' $dd.Path }

    $man = Test-ArsManifest $Root
    if ($man.status -eq 'OK') { Add-Check 'PASS' 'Integridad' $man.message }
    elseif ($man.status -eq 'DEV') { Add-Check 'INFO' 'Integridad' $man.message }
    else { Add-Check 'WARNING' 'Integridad' $man.message 'Si no modificaste el toolkit, vuelve a extraerlo desde el ZIP original.' }

    # Puerto
    $free = $null
    for ($p = $StartPort; $p -le $EndPort; $p++) {
        $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $p)
        try { $l.Start(); $l.Stop(); $free = $p; break } catch { }
    }
    if ($free -eq $StartPort) { Add-Check 'PASS' 'Puerto' "127.0.0.1:$free libre." }
    elseif ($free) { Add-Check 'WARNING' 'Puerto' "$StartPort ocupado; se usará $free." "Get-NetTCPConnection -LocalPort $StartPort -State Listen | Select-Object OwningProcess" }
    else { Add-Check 'FAIL' 'Puerto' "Sin puertos libres entre $StartPort y $EndPort." 'Inicia con otro puerto: START-ARSNET.bat -Port 8790' }

    # Capacidades
    try { [void](Get-WinEvent -LogName System -MaxEvents 1 -ErrorAction Stop); Add-Check 'PASS' 'Event Log' 'Lectura de System disponible.' }
    catch { Add-Check 'WARNING' 'Event Log' $_.Exception.Message }
    try { [void](Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction Stop); Add-Check 'PASS' 'Security Center' 'root/SecurityCenter2 disponible.' }
    catch { Add-Check 'INFO' 'Security Center' 'No disponible (normal en Windows Server).' }
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($edge) { Add-Check 'PASS' 'Microsoft Edge' 'Disponible para generar PDF.' }
    else { Add-Check 'INFO' 'Microsoft Edge' 'No encontrado: el reporte se guardará como HTML (Imprimir > Guardar como PDF).' }

    # Salida
    Write-Host ''
    Write-Host '  ARSNET PC Maintenance Toolkit - Self Test' -ForegroundColor Cyan
    Write-Host '  ----------------------------------------------------------' -ForegroundColor DarkCyan
    $colors = @{ PASS = 'Green'; WARNING = 'Yellow'; FAIL = 'Red'; INFO = 'Gray' }
    foreach ($r in $results) {
        Write-Host ('  [{0,-7}] ' -f $r.Status) -ForegroundColor $colors[$r.Status] -NoNewline
        Write-Host ('{0,-20} {1}' -f $r.Name, $r.Detail)
        if ($r.Fix -and $r.Status -ne 'PASS') { Write-Host ('            -> {0}' -f $r.Fix) -ForegroundColor DarkGray }
    }
    $fails = @($results | Where-Object { $_.Status -eq 'FAIL' }).Count
    $warns = @($results | Where-Object { $_.Status -eq 'WARNING' }).Count
    Write-Host ''
    if ($fails) { Write-Host "  Resultado: $fails problema(s) bloqueante(s), $warns aviso(s). Consulta README.md > Solución de problemas." -ForegroundColor Red; return 1 }
    Write-Host "  Resultado: listo para usar ($warns aviso(s))." -ForegroundColor Green
    return 0
}

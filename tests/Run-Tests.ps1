<#
.SYNOPSIS
    Pruebas de ARSNET sin dependencias (no requiere Pester).
    1) Sintaxis y codificación  2) Unitarias  3) Seguridad e integración contra un servidor real.
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
#>
param(
    [switch]$SkipServer,
    [int]$Port = 8791
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = Split-Path -Parent $PSScriptRoot
$Tk = Join-Path $Root 'toolkit'
$script:Passed = 0
$script:Failed = 0
$script:Failures = New-Object System.Collections.ArrayList

function Assert-True($Condition, [string]$Name, [string]$Detail = '') {
    if ($Condition) {
        $script:Passed++
        Write-Host "  [PASS] $Name" -ForegroundColor Green
    } else {
        $script:Failed++
        [void]$script:Failures.Add("$Name $Detail")
        Write-Host "  [FAIL] $Name $Detail" -ForegroundColor Red
    }
}
function Write-Section([string]$Title) { Write-Host ''; Write-Host "== $Title" -ForegroundColor Cyan }

# ------------------------------------------------------------------ 1. Sintaxis y codificación
Write-Section 'Sintaxis y codificación'
$files = @(Get-ChildItem -LiteralPath $Root -Recurse -File | Where-Object { $_.FullName -notmatch '\\(data|dist|stage)\\' })
foreach ($f in ($files | Where-Object { @('.ps1', '.psm1') -contains $_.Extension.ToLowerInvariant() })) {
    $tokens = $null; $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    $rel = $f.FullName.Substring($Root.Length + 1)
    Assert-True (-not $errors) "Sintaxis $rel" (($errors | ForEach-Object { "L$($_.Extent.StartLineNumber): $($_.Message)" }) -join '; ')
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    $nonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count -gt 0
    if ($nonAscii) { Assert-True ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) "UTF-8 con BOM $rel" '(PowerShell 5.1 leería mal los acentos)' }
}
foreach ($f in ($files | Where-Object { $_.Extension -eq '.bat' })) {
    $text = [IO.File]::ReadAllText($f.FullName)
    Assert-True ($text -notmatch '[^\x00-\x7F]') "ASCII $($f.Name)"
    Assert-True (($text -replace "`r`n", '') -notmatch "`n") "CRLF $($f.Name)"
}
$node = Get-Command node -ErrorAction SilentlyContinue
if ($node) {
    foreach ($f in ($files | Where-Object { $_.Extension -eq '.js' })) {
        & $node.Source --check $f.FullName 2>$null
        Assert-True ($LASTEXITCODE -eq 0) "JS sintaxis $($f.Name)"
    }
} else { Write-Host '  (node no disponible: se omite la verificación de sintaxis JS; se valida en el navegador)' -ForegroundColor DarkGray }
foreach ($j in ($files | Where-Object { $_.Extension -eq '.json' })) {
    $ok = $true; try { [void]([IO.File]::ReadAllText($j.FullName, [Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { $ok = $false }
    Assert-True $ok "JSON válido $($j.Name)"
}

# ------------------------------------------------------------------ 2. Unitarias
Write-Section 'Unitarias'
. (Join-Path $Tk 'lib\Common.ps1')
. (Join-Path $Tk 'lib\Http.ps1')
. (Join-Path $Tk 'lib\Security.ps1')
. (Join-Path $Tk 'lib\Actions.ps1')
Initialize-ArsActions

$u16 = [Text.Encoding]::Unicode.GetBytes('Verification 100% complete.')
Assert-True ((ConvertFrom-ArsOutputBytes $u16) -eq 'Verification 100% complete.') 'Decodifica UTF-16 (salida de sfc)'
$u8 = [Text.Encoding]::UTF8.GetBytes('Reparación completada')
Assert-True ((ConvertFrom-ArsOutputBytes $u8) -eq 'Reparación completada') 'Decodifica UTF-8'
$oem = [Text.Encoding]::GetEncoding(850).GetBytes('Comprobación')
$dec = ConvertFrom-ArsOutputBytes $oem
Assert-True ($dec.Length -eq 12) 'Decodifica OEM sin excepción (chkdsk localizado)'

$fake = @{ params = [ordered]@{ drive = @{ pattern = '^[A-Za-z]$'; default = 'C' } } }
$r = Test-ArsActionParams $fake ([pscustomobject]@{ drive = 'D' })
Assert-True ($r.Ok -and $r.Params.drive -eq 'D') 'Parámetro válido aceptado'
$r = Test-ArsActionParams $fake ([pscustomobject]@{ drive = 'C: & del *' })
Assert-True (-not $r.Ok) 'Inyección en parámetro rechazada'
$r = Test-ArsActionParams $fake ([pscustomobject]@{ other = 'x' })
Assert-True (-not $r.Ok) 'Parámetro desconocido rechazado'
$r = Test-ArsActionParams $fake $null
Assert-True ($r.Ok -and $r.Params.drive -eq 'C') 'Valor por defecto aplicado'
$r = Test-ArsActionParams @{ params = $null } ([pscustomobject]@{ x = 1 })
Assert-True (-not $r.Ok) 'Acción sin parámetros rechaza parámetros'

$static = Join-Path $Tk 'static'
Assert-True ($null -eq (Resolve-ArsSafePath $static '../arsnet.ps1')) 'Path traversal ../ bloqueado'
Assert-True ($null -eq (Resolve-ArsSafePath $static '..\arsnet.ps1')) 'Path traversal ..\ bloqueado'
Assert-True ($null -eq (Resolve-ArsSafePath $static 'C:/Windows/win.ini')) 'Ruta absoluta bloqueada'
Assert-True ($null -ne (Resolve-ArsSafePath $static 'css/app.css')) 'Archivo estático válido resuelto'

$res = New-ArsResult; Add-ArsFinding $res 'PASS' 'a'; Add-ArsFinding $res 'WARNING' 'b'
Assert-True ((Complete-ArsResult $res).status -eq 'WARNING') 'Estado agregado = peor hallazgo'
$res = New-ArsResult; Add-ArsFinding $res 'PASS' 'a'; Add-ArsFinding $res 'FAIL' 'b'
Assert-True ((Complete-ArsResult $res).status -eq 'FAIL') 'FAIL domina'

Assert-True (Test-ArsTokenEquals 'abc' 'abc') 'Comparación de token igual'
Assert-True (-not (Test-ArsTokenEquals 'abc' 'abd')) 'Comparación de token distinta'
Assert-True (-not (Test-ArsTokenEquals $null 'abd')) 'Token nulo rechazado'

# Catálogo
$diagText = (Get-ChildItem (Join-Path $Tk 'actions') -Filter 'Diag.*.ps1' | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
$workerText = [IO.File]::ReadAllText((Join-Path $Tk 'actions\worker.ps1'))
foreach ($a in $script:ArsActions) {
    $okId = $a.id -match '^[a-z0-9_]{1,64}$'
    $okMode = @('R', 'M', 'O') -contains $a.mode
    $okKind = @('worker', 'exe', 'open') -contains $a.kind
    $detail = ''
    $okImpl = $true
    if ($a.kind -eq 'worker') {
        $okImpl = $diagText -match ("function Invoke-Diag" + $a.handler + "\b")
        $detail = "handler $($a.handler)"
    } elseif ($a.kind -eq 'exe') {
        $okImpl = [bool](Get-Command ("ConvertFrom-ArsOutput_" + $a.parser) -ErrorAction SilentlyContinue) -or ((Get-ChildItem (Join-Path $Tk 'lib') -Filter *.ps1 | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n") -match ("function ConvertFrom-ArsOutput_" + $a.parser + "\b")
        $detail = "parser $($a.parser)"
        if ($a.args -match '[&|<>^%]') { $okImpl = $false; $detail += ' (metacaracteres en args)' }
    } else {
        $okImpl = [bool]($a.file -or $a.uri)
    }
    $okConfirm = ($a.mode -ne 'M') -or [bool]$a.confirm
    Assert-True ($okId -and $okMode -and $okKind -and $okImpl -and $okConfirm) "Acción $($a.id) bien definida" $detail
}
$diagFilesInWorker = [regex]::Matches($workerText, "'(Diag\.[A-Za-z]+\.ps1)'") | ForEach-Object { $_.Groups[1].Value }
foreach ($df in (Get-ChildItem (Join-Path $Tk 'actions') -Filter 'Diag.*.ps1')) {
    Assert-True ($diagFilesInWorker -contains $df.Name) "worker.ps1 carga $($df.Name)"
}

# Parsers con fixtures (si existen)
$fixtures = Join-Path $PSScriptRoot 'fixtures'
$parserTests = Join-Path $PSScriptRoot 'Parser.Tests.ps1'
if (Test-Path -LiteralPath $parserTests) { . $parserTests }
$diagTests = Join-Path $PSScriptRoot 'Diag.Tests.ps1'
if (Test-Path -LiteralPath $diagTests) { . $diagTests }
$proTests = Join-Path $PSScriptRoot 'Pro.Tests.ps1'
if (Test-Path -LiteralPath $proTests) { . $proTests }
$installTests = Join-Path $PSScriptRoot 'Install.Tests.ps1'
if (Test-Path -LiteralPath $installTests) { . $installTests }

# ------------------------------------------------------------------ 3. Servidor: seguridad e integración
if (-not $SkipServer) {
    Write-Section "Servidor (127.0.0.1:$Port)"
    $dataDir = Join-Path ([IO.Path]::GetTempPath()) ("arsnet-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    function Start-TestServer([switch]$Restart) {
        $argList = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $Tk 'arsnet.ps1')`"", '-NoBrowser', '-Port', $Port, '-DataDir', "`"$dataDir`"")
        if ($Restart) { $argList += '-ReuseTab' }
        return (Start-Process -FilePath $psExe -ArgumentList $argList -WindowStyle Hidden -PassThru)
    }
    function Wait-TestServer {
        for ($i = 0; $i -lt 40; $i++) {
            Start-Sleep -Milliseconds 500
            try { $t = New-Object Net.Sockets.TcpClient; $t.Connect('127.0.0.1', $Port); $t.Close(); return $true } catch { }
        }
        return $false
    }
    $proc = Start-TestServer

    function Invoke-RawHttp([string]$Method, [string]$Path, [hashtable]$Headers = @{}, $Body = $null, [string]$HostHeader = "127.0.0.1:$Port") {
        $c = New-Object Net.Sockets.TcpClient
        $c.Connect('127.0.0.1', $Port)
        $s = $c.GetStream(); $s.ReadTimeout = 20000
        $bodyBytes = New-Object byte[] 0
        if ($null -ne $Body) { $bodyBytes = [Text.Encoding]::UTF8.GetBytes([string]$Body) }
        $sb = "$Method $Path HTTP/1.1`r`nHost: $HostHeader`r`n"
        foreach ($k in $Headers.Keys) { $sb += "${k}: $($Headers[$k])`r`n" }
        if ($null -ne $Body -and -not $Headers.ContainsKey('Content-Length')) { $sb += "Content-Length: $($bodyBytes.Length)`r`n" }
        $sb += "Connection: close`r`n`r`n"
        $hb = [Text.Encoding]::ASCII.GetBytes($sb)
        $s.Write($hb, 0, $hb.Length)
        if ($bodyBytes.Length) { try { $s.Write($bodyBytes, 0, $bodyBytes.Length) } catch { } }
        $ms = New-Object IO.MemoryStream
        $buf = New-Object byte[] 65536
        try { while (($n = $s.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n) } } catch { }
        $c.Close()
        $raw = [Text.Encoding]::UTF8.GetString($ms.ToArray())
        $idx = $raw.IndexOf("`r`n`r`n")
        if ($idx -lt 0) { return @{ Status = 0; Head = ''; Body = $raw; Json = $null } }
        $head = $raw.Substring(0, $idx)
        $body = $raw.Substring($idx + 4)
        $json = $null; try { $json = $body | ConvertFrom-Json } catch { }
        return @{ Status = [int]($head.Split(' ')[1]); Head = $head; Body = $body; Json = $json }
    }

    function Wait-TestJob([string]$JobId, [int]$Seconds = 90) {
        for ($i = 0; $i -lt ($Seconds * 2); $i++) {
            Start-Sleep -Milliseconds 500
            $d = Invoke-RawHttp 'GET' "/api/job?id=$JobId" $H
            if ($d.Json -and $d.Json.job.state -ne 'RUNNING') { return $d.Json }
        }
        return $null
    }
    function Wait-TestSession([scriptblock]$Until, [int]$Seconds = 90) {
        $x = $null
        for ($i = 0; $i -lt ($Seconds * 2); $i++) {
            $x = (Invoke-RawHttp 'GET' '/api/session' $H).Json
            if ($x -and (& $Until $x)) { return $x }
            Start-Sleep -Milliseconds 500
        }
        return $x
    }

    try {
        $up = Wait-TestServer
        Assert-True $up 'El servidor arranca'
        if (-not $up) { throw 'El servidor no arrancó.' }

        $listen = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
        Assert-True ($listen.Count -gt 0 -and @($listen | Where-Object { $_.LocalAddress -ne '127.0.0.1' }).Count -eq 0) 'Escucha solo en 127.0.0.1' (($listen | ForEach-Object { $_.LocalAddress }) -join ',')

        $page = Invoke-RawHttp 'GET' '/'
        Assert-True ($page.Status -eq 200) 'GET / = 200'
        Assert-True ($page.Head -match 'Content-Security-Policy: default-src ''self''') 'CSP presente'
        Assert-True ($page.Head -match 'X-Frame-Options: DENY') 'X-Frame-Options DENY'
        $token = [regex]::Match($page.Body, 'arsnet-token" content="([0-9a-f]{64})"').Groups[1].Value
        Assert-True ($token.Length -eq 64) 'Token de 256 bits inyectado en la página'
        $H = @{ 'X-ARSNET-Token' = $token }
        $HJ = @{ 'X-ARSNET-Token' = $token; 'Content-Type' = 'application/json' }

        Assert-True ((Invoke-RawHttp 'GET' '/api/status').Status -eq 403) 'API sin token = 403'
        Assert-True ((Invoke-RawHttp 'GET' '/api/status' @{ 'X-ARSNET-Token' = ('0' * 64) }).Status -eq 403) 'API con token incorrecto = 403'
        $st = Invoke-RawHttp 'GET' '/api/status' $H
        Assert-True ($st.Status -eq 200 -and $st.Json.ok) 'API con token = 200'
        Assert-True ((Invoke-RawHttp 'GET' '/api/status' $H $null "localhost:$Port").Status -eq 200) 'Host localhost aceptado'
        Assert-True ((Invoke-RawHttp 'GET' '/api/status' $H $null 'evil.example').Status -eq 403) 'Host ajeno (DNS rebinding) = 403'
        Assert-True ((Invoke-RawHttp 'GET' '/' @{} $null 'evil.example').Status -eq 403) 'Página con Host ajeno = 403 (no filtra el token)'
        $o = $HJ.Clone(); $o['Origin'] = 'http://evil.example'
        Assert-True ((Invoke-RawHttp 'POST' '/api/run' $o '{"action":"system_snapshot"}').Status -eq 403) 'Origin ajeno = 403'
        $o = $H.Clone(); $o['Sec-Fetch-Site'] = 'cross-site'
        Assert-True ((Invoke-RawHttp 'GET' '/api/status' $o).Status -eq 403) 'Sec-Fetch-Site cross-site = 403'
        $o = $H.Clone(); $o['Content-Type'] = 'text/plain'
        Assert-True ((Invoke-RawHttp 'POST' '/api/run' $o '{"action":"system_snapshot"}').Status -eq 415) 'POST sin application/json = 415'
        Assert-True ((Invoke-RawHttp 'POST' '/api/run' $HJ '{not json').Status -eq 400) 'JSON inválido = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"cmd_exec","params":{"command":"whoami"}}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'unknown-action') 'Acción fuera de la allowlist = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"system_snapshot; whoami"}'
        Assert-True ($r.Status -eq 400) 'Id de acción con caracteres no válidos = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"system_snapshot","params":{"x":"1"}}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-params') 'Parámetro no declarado = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"open_mdsched"}'
        Assert-True ($r.Status -eq 409 -and $r.Json.code -eq 'confirm-required') 'Acción con confirmación sin confirm = 409 (no se ejecuta)'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"open_mdsched","confirm":"true"}'
        Assert-True ($r.Status -eq 409) 'confirm como texto no cuenta como confirmación'
        if (-not $st.Json.isAdmin) {
            $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"flush_dns","confirm":true}'
            Assert-True ($r.Status -eq 200 -and $r.Json.status -eq 'REQUIRES_ADMIN') 'Acción de admin sin elevar = REQUIRES_ADMIN (no se ejecuta)'
        }
        $big = $HJ.Clone(); $big['Content-Length'] = '70000'
        Assert-True ((Invoke-RawHttp 'POST' '/api/run' $big).Status -eq 413) 'Cuerpo > 64 KB = 413'
        # Algunos antivirus (p. ej. Norton IPS) cortan la conexión ante "/../" literal antes de llegar a ARSNET (Status 0).
        Assert-True (@(404, 0) -contains (Invoke-RawHttp 'GET' '/static/../arsnet.ps1').Status) 'Traversal /static/../ = 404 (o bloqueado por el antivirus)'
        Assert-True ((Invoke-RawHttp 'GET' '/static/%2e%2e/arsnet.ps1').Status -eq 404) 'Traversal codificado = 404'
        Assert-True ((Invoke-RawHttp 'GET' '/static/..%5carsnet.ps1').Status -eq 404) 'Traversal con \ codificado = 404'
        Assert-True (@(404, 0) -contains (Invoke-RawHttp 'GET' '/files/../config.json').Status) 'Traversal /files/ = 404 (o bloqueado por el antivirus)'
        Assert-True ((Invoke-RawHttp 'GET' '/files/%2e%2e/config.json').Status -eq 404) 'Traversal /files/ codificado = 404'
        Assert-True ((Invoke-RawHttp 'GET' '/arsnet.ps1').Status -eq 404) 'Scripts del toolkit no se sirven'
        Assert-True ((Invoke-RawHttp 'PUT' '/api/status' $HJ '{}').Status -eq 405) 'Método no permitido = 405'
        Assert-True ((Invoke-RawHttp 'GET' '/api/job?id=../../x' $H).Status -eq 404) 'Id de job no válido = 404'

        # Integración: snapshot real
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"system_snapshot"}'
        Assert-True ($r.Status -eq 200 -and $r.Json.status -eq 'STARTED') 'system_snapshot se inicia'
        $jobId = $r.Json.job.id
        $dup = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"system_snapshot"}'
        Assert-True ($dup.Status -eq 409 -and $dup.Json.code -eq 'already-running') 'No se duplica una acción en curso'
        $final = $null
        for ($i = 0; $i -lt 120; $i++) {
            Start-Sleep -Milliseconds 750
            $d = Invoke-RawHttp 'GET' "/api/job?id=$jobId" $H
            if ($d.Json.job.state -ne 'RUNNING') { $final = $d.Json; break }
        }
        Assert-True ($null -ne $final -and $final.job.state -eq 'COMPLETED') 'system_snapshot termina' $(if ($final) { $final.job.state } else { 'timeout' })
        Assert-True ($final -and @('PASS', 'WARNING', 'FAIL') -contains $final.job.result.status) 'Resultado interpretado (PASS/WARNING/FAIL)' $(if ($final) { $final.job.result.summary })
        Assert-True ($final -and $final.job.result.metrics.osName) 'Métricas del sistema presentes'
        $m = Invoke-RawHttp 'GET' '/api/metrics' $H
        Assert-True ($m.Status -eq 200 -and @($m.Json.samples).Count -ge 1) 'Métricas en vivo disponibles'
        $au = Invoke-RawHttp 'GET' '/api/audit?limit=200' $H
        $events = @($au.Json.entries | ForEach-Object { $_.event })
        Assert-True ($events -contains 'security.reject' -and $events -contains 'action.finish' -and $events -contains 'server.start') 'Auditoría registra arranque, rechazos y acciones'

        # ---------------------------------------------------------- Sesión de mantenimiento
        Write-Section 'Servidor: sesión, Repair Center y reporte'
        $r = Invoke-RawHttp 'GET' '/api/checklists' $H
        Assert-True ($r.Status -eq 200 -and @($r.Json.lists).Count -eq 5 -and @($r.Json.lists | Where-Object { $_.id -eq 'registry' }).Count -eq 1 -and @($r.Json.profiles).Count -eq 5) 'Catálogo de checklists (incluye Registry Maintenance) y perfiles'
        Assert-True (@($r.Json.profiles | Where-Object { @($_.steps).Count -ge 5 }).Count -eq 5) 'Cada perfil declara sus pasos guiados'
        $r = Invoke-RawHttp 'GET' '/api/session' $H
        Assert-True ($r.Status -eq 200 -and $null -eq $r.Json.session -and $r.Json.suggestion.equipoId -match '^[A-Za-z0-9][A-Za-z0-9_-]{1,39}$') 'Sin sesión: sugerencia de ID de equipo válida' $r.Json.suggestion.equipoId
        $r = Invoke-RawHttp 'POST' '/api/session/open' $HJ '{"equipoId":"../x","technician":"T","profile":"basic"}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-equipo') 'ID de equipo con ruta rechazado'
        $r = Invoke-RawHttp 'POST' '/api/session/open' $HJ '{"equipoId":"TEST-PC01","technician":"   ","profile":"basic"}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-technician') 'Técnico obligatorio'
        $r = Invoke-RawHttp 'POST' '/api/session/open' $HJ '{"equipoId":"TEST-PC01","technician":"T","profile":"turbo"}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-profile') 'Perfil desconocido rechazado'
        $openBody = '{"equipoId":"TEST-PC01","technician":"Técnico Prueba","profile":"basic","reason":"Prueba <b>automática</b>","clientName":"Cliente & Co","authorized":false}'
        $r = Invoke-RawHttp 'POST' '/api/session/open' $HJ $openBody
        Assert-True ($r.Status -eq 200 -and $r.Json.session.state -eq 'OPEN' -and $r.Json.session.before.jobId) 'Sesión abierta con snapshot Before en curso' $r.Body.Substring(0, [Math]::Min(200, $r.Body.Length))
        $sid = [string]$r.Json.session.id
        $r = Invoke-RawHttp 'POST' '/api/session/open' $HJ $openBody
        Assert-True ($r.Status -eq 409 -and $r.Json.code -eq 'session-open') 'Solo una sesión abierta a la vez'
        $st2 = Invoke-RawHttp 'GET' '/api/status' $H
        Assert-True ($st2.Json.session.id -eq $sid -and -not $st2.Json.session.authorized) 'El estado del servidor incluye la sesión'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"flush_dns","confirm":true}'
        Assert-True ($r.Status -eq 409 -and $r.Json.code -eq 'session-authorization') 'Sin autorización del cliente se bloquean las acciones que modifican Windows'
        $blockedByAuth = ($r.Status -eq 409 -and $r.Json.code -eq 'session-authorization')

        # Safe Cleanup (Fase 4): cleanup_run NUNCA se ejecuta en las pruebas (borraría temporales reales).
        # Solo se comprueban sus bloqueos: parámetros, confirmación y autorización del cliente.
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"cleanup_run","params":{"categories":"downloads"}}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-params') 'Safe Cleanup: categoría fuera de la lista (Descargas) = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"cleanup_run","params":{"categories":"user_temp;whoami"}}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-params') 'Safe Cleanup: categorías con caracteres no válidos = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"cleanup_run","params":{"categories":"thumbs","exclude":"..\\x"}}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-params') 'Safe Cleanup: exclusión no válida = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"cleanup_run","params":{"categories":"thumbs"}}'
        Assert-True ($r.Status -eq 409 -and $r.Json.code -eq 'confirm-required') 'Safe Cleanup sin confirmación = 409 (no se ejecuta)'
        # Con confirm:true solo si la sesión sigue sin autorizar y el bloqueo ya se comprobó con flush_dns.
        if ($blockedByAuth -and $st2.Json.session.id -eq $sid -and -not $st2.Json.session.authorized) {
            $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"cleanup_run","params":{"categories":"thumbs"},"confirm":true}'
            Assert-True ($r.Status -eq 409 -and $r.Json.code -eq 'session-authorization') 'Safe Cleanup bloqueado sin autorización del cliente (no se ejecuta)'
        }

        $s = (Invoke-RawHttp 'GET' '/api/session' $H).Json
        $g = $s.guide
        Assert-True ($g.profile -eq 'basic' -and @($g.steps).Count -ge 8 -and $g.steps[0].id -eq 'snapshot:before' -and $g.total -ge 8) 'Guía del perfil Basic con sus pasos' "$(@($g.steps).Count) pasos"
        Assert-True (@($g.steps | Where-Object { $_.ref -eq 'cleanup_run' -and $_.optional -and -not $_.auto }).Count -eq 1) 'Guía: la limpieza es opcional y nunca automática'
        Assert-True (@($g.steps | Where-Object { $_.auto -and $_.mode -ne 'R' }).Count -eq 0) 'Guía: solo se encadenan lecturas'
        $r = Invoke-RawHttp 'POST' '/api/session/checklist' $HJ '{"list":"quick","item":"q_space","state":"done","note":"Revisado"}'
        Assert-True ($r.Status -eq 200 -and $r.Json.progress.quick.done -eq 1) 'Checklist: ítem marcado'
        Assert-True ((Invoke-RawHttp 'POST' '/api/session/checklist' $HJ '{"list":"quick","item":"x_none","state":"done"}').Status -eq 400) 'Checklist: ítem desconocido = 400'
        Assert-True ((Invoke-RawHttp 'POST' '/api/session/checklist' $HJ '{"list":"quick","item":"q_space","state":"hecho"}').Status -eq 400) 'Checklist: estado no válido = 400'
        $r = Invoke-RawHttp 'POST' '/api/session/update' $HJ '{"notes":"Observación de prueba"}'
        Assert-True ($r.Status -eq 200 -and $r.Json.session.notes -eq 'Observación de prueba') 'Observaciones guardadas'
        Assert-True ((Invoke-RawHttp 'POST' '/api/session/update' $HJ '{"state":"CLOSED"}').Json.code -eq 'bad-field') 'Campos internos de la sesión no editables'
        Assert-True ((Invoke-RawHttp 'POST' '/api/session/authorize' $HJ '{}').Status -eq 409) 'Autorización sin confirmación = 409'
        $r = Invoke-RawHttp 'POST' '/api/session/authorize' $HJ '{"confirm":true,"note":"Prueba"}'
        Assert-True ($r.Status -eq 200 -and $r.Json.session.authorization.granted) 'Autorización del cliente registrada'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"chkdsk_scan","params":{"drive":"C:\\Windows"},"confirm":true}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-params') 'CHKDSK con unidad no válida = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"dism_restorehealth"}'
        Assert-True ($r.Status -eq 409 -and $r.Json.code -eq 'confirm-required') 'DISM RestoreHealth sin confirmación = 409'
        if (-not $st.Json.isAdmin) {
            foreach ($a in @('flush_dns', 'dism_checkhealth', 'dism_restorehealth', 'restore_point_create', 'restore_point_list', 'sfc_scannow', 'chkdsk_scan')) {
                $r = Invoke-RawHttp 'POST' '/api/run' $HJ ('{"action":"' + $a + '","confirm":true}')
                Assert-True ($r.Status -eq 200 -and $r.Json.status -eq 'REQUIRES_ADMIN') "$a sin elevar = REQUIRES_ADMIN (no se ejecuta)"
            }
        }
        $s = Wait-TestSession { param($x) $x.session.before.state -ne 'RUNNING' }
        Assert-True ($s.session.before.state -eq 'COMPLETED' -and $s.session.before.metrics.osName -and $s.session.machine.computerName) 'Snapshot Before guardado con la ficha del equipo'
        Assert-True ($s.hints.space.text -match '^Before') 'Evidencia automática en las checklists'

        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"repair_precheck"}'
        Assert-True ($r.Json.status -eq 'STARTED') 'Pre-check de reparación se inicia'
        $pf = Wait-TestJob $r.Json.job.id
        Assert-True ($pf -and $pf.job.state -eq 'COMPLETED' -and @('PASS', 'WARNING', 'FAIL', 'REQUIRES_ADMIN') -contains $pf.job.result.status) 'Pre-check interpretado' $(if ($pf) { $pf.job.result.summary })
        Assert-True ($pf -and @($pf.job.result.findings | Where-Object { $_.title -match 'reinicio' }).Count -ge 1 -and @($pf.job.result.findings | Where-Object { $_.title -match 'Windows Modules Installer' }).Count -eq 1) 'Pre-check revisa reinicio pendiente y servicios'
        if (-not $st.Json.isAdmin) { Assert-True ($pf.job.result.status -ne 'PASS') 'Pre-check sin elevar no se presenta como "listo para reparar"' }
        $rs = Invoke-RawHttp 'GET' '/api/repair/state' $H
        Assert-True ($rs.Status -eq 200 -and $rs.Json.last.repair_precheck.id -eq $pf.job.id -and $rs.Json.session.id -eq $sid -and $rs.Json.lastBoot) 'Estado del Repair Center'
        $s = (Invoke-RawHttp 'GET' '/api/session' $H).Json
        Assert-True (@($s.session.actions | Where-Object { $_.action -eq 'repair_precheck' }).Count -eq 1) 'Las acciones quedan registradas en la sesión'

        # ---------------------------------------------------------- Diagnóstico (Fase 3)
        Write-Section 'Servidor: diagnóstico'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"diag_events","params":{"days":"5"}}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-params') 'Event Log Analyzer: días no permitidos = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"diag_slowpc","params":{"symptom":"cpu; whoami"}}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'bad-params') 'PC lento: síntoma no permitido = 400'
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"defender_quickscan"}'
        Assert-True ($r.Status -eq 409 -and $r.Json.code -eq 'confirm-required') 'Defender Quick Scan sin confirmación = 409'
        if (-not $st.Json.isAdmin) {
            foreach ($a in @('energy_report', 'defender_quickscan', 'defender_update', 'network_renew')) {
                $r = Invoke-RawHttp 'POST' '/api/run' $HJ ('{"action":"' + $a + '","confirm":true}')
                Assert-True ($r.Status -eq 200 -and $r.Json.status -eq 'REQUIRES_ADMIN') "$a sin elevar = REQUIRES_ADMIN (no se ejecuta)"
            }
        }
        $diagIds = @('diag_events', 'diag_bsod', 'diag_security', 'diag_update', 'diag_network', 'diag_hardware', 'diag_battery', 'diag_startup', 'diag_software', 'diag_slowpc', 'diag_temps')
        $okStates = @('PASS', 'WARNING', 'FAIL', 'INFO', 'REQUIRES_ADMIN', 'NOT_AVAILABLE')
        # En tandas de 3 (el servidor admite 4 lecturas simultáneas).
        for ($i = 0; $i -lt $diagIds.Count; $i += 3) {
            $batch = @($diagIds[$i..([Math]::Min($i + 2, $diagIds.Count - 1))])
            $started = @{}
            foreach ($a in $batch) {
                $r = Invoke-RawHttp 'POST' '/api/run' $HJ ('{"action":"' + $a + '"}')
                Assert-True ($r.Status -eq 200 -and $r.Json.status -eq 'STARTED') "$a se inicia" $r.Body.Substring(0, [Math]::Min(160, $r.Body.Length))
                if ($r.Json.job) { $started[$a] = $r.Json.job.id }
            }
            foreach ($a in $batch) {
                if (-not $started[$a]) { continue }
                $j = Wait-TestJob $started[$a] 300
                $stt = $(if ($j) { [string]$j.job.result.status } else { 'timeout' })
                Assert-True ($j -and $j.job.state -eq 'COMPLETED' -and $okStates -contains $stt -and @($j.job.result.findings).Count -ge 1) "$a termina con un resultado interpretado" "$stt · $(if ($j) { $j.job.result.summary })"
            }
        }
        $ds = Invoke-RawHttp 'GET' '/api/diag/state' $H
        $missing = @($diagIds | Where-Object { -not $ds.Json.last.$_ })
        Assert-True ($ds.Status -eq 200 -and $missing.Count -eq 0 -and $ds.Json.session.id -eq $sid) 'Estado del diagnóstico con el último resultado de cada módulo' ($missing -join ', ')
        Assert-True ($ds.Json.last.diag_events.metrics.days -eq 7 -and $null -ne $ds.Json.last.diag_events.counts -and $ds.Json.last.diag_events.metrics.hints.events.text) 'Estado del diagnóstico: recuentos, días y evidencia para la checklist'
        Assert-True ($ds.Json.last.diag_network.metrics.chain -eq $null -and $null -ne $ds.Json.last.diag_network.metrics.PSObject.Properties['dhcpProblem']) 'Estado del diagnóstico: solo métricas necesarias (dhcpProblem, sin la cadena completa)'
        $s = (Invoke-RawHttp 'GET' '/api/session' $H).Json
        Assert-True (@($s.session.actions | Where-Object { $_.category -eq 'diag' }).Count -ge $diagIds.Count) 'Los diagnósticos quedan registrados en la sesión'
        Assert-True ($s.hints.events.text -and $s.hints.network.text -and $s.hints.updates.text) 'Evidencia de diagnóstico en las checklists (eventos, red, Windows Update)'

        # Safe Cleanup: el análisis es de solo lectura y sí se ejecuta.
        $r = Invoke-RawHttp 'POST' '/api/run' $HJ '{"action":"cleanup_scan"}'
        Assert-True ($r.Status -eq 200 -and $r.Json.status -eq 'STARTED') 'Safe Cleanup: el análisis se inicia (no borra nada)'
        $cj = $(if ($r.Json.job) { Wait-TestJob $r.Json.job.id 600 } else { $null })
        Assert-True ($cj -and $cj.job.state -eq 'COMPLETED' -and @($cj.job.result.metrics.categories).Count -eq 6 -and $cj.job.result.metrics.minAgeHours -eq 24) 'Safe Cleanup: análisis de las 6 categorías (solo archivos de más de 24 h)' $(if ($cj) { $cj.job.result.summary } else { 'timeout' })
        $cs = Invoke-RawHttp 'GET' '/api/cleanup/state' $H
        Assert-True ($cs.Status -eq 200 -and $cj -and $cs.Json.scan.id -eq $cj.job.id -and $null -eq $cs.Json.run -and $cs.Json.session.id -eq $sid) 'Estado de Safe Cleanup: análisis presente, ninguna limpieza ejecutada'
        $s = (Invoke-RawHttp 'GET' '/api/session' $H).Json
        Assert-True ($s.hints.cleanup.text) 'Evidencia de Safe Cleanup en la checklist Maintenance'

        # Recomendaciones con el snapshot de la sesión y los diagnósticos.
        $rc = Invoke-RawHttp 'GET' '/api/recommendations' $H
        $recIds = @($rc.Json.items | ForEach-Object { $_.id })
        $countSum = 0; foreach ($p in $rc.Json.counts.PSObject.Properties) { $countSum += [int]$p.Value }
        Assert-True ($rc.Status -eq 200 -and $rc.Json.equipoId -eq 'TEST-PC01' -and $countSum -eq $recIds.Count -and $recIds.Count -ge 6) 'Recomendaciones del equipo de la sesión' "$($recIds.Count) reglas"
        Assert-True ($recIds -contains 'disk_free' -and $recIds -contains 'cleanup' -and $recIds -notcontains 'diag_none') 'Recomendaciones con espacio, limpieza y diagnósticos'
        Assert-True (@($rc.Json.items | Where-Object { -not $_.evidence -or -not $_.threshold }).Count -eq 0) 'Cada recomendación muestra su evidencia y su umbral'
        $order = @{ FAIL = 0; WARNING = 1; INFO = 2; NOT_TESTED = 3; PASS = 4 }
        $sortedOk = $true
        for ($i = 1; $i -lt @($rc.Json.items).Count; $i++) { if ($order[[string]$rc.Json.items[$i].status] -lt $order[[string]$rc.Json.items[$i - 1].status]) { $sortedOk = $false } }
        Assert-True $sortedOk 'Recomendaciones ordenadas por gravedad'

        # La sesión sobrevive a un reinicio de ARSNET (por ejemplo, al relanzarlo como administrador).
        [void](Invoke-RawHttp 'POST' '/api/shutdown' $HJ '{"confirm":true}')
        [void]$proc.WaitForExit(10000)
        $proc = Start-TestServer -Restart
        Assert-True (Wait-TestServer) 'El servidor vuelve a arrancar'
        $page = Invoke-RawHttp 'GET' '/'
        $token = [regex]::Match($page.Body, 'arsnet-token" content="([0-9a-f]{64})"').Groups[1].Value
        $H = @{ 'X-ARSNET-Token' = $token }
        $HJ = @{ 'X-ARSNET-Token' = $token; 'Content-Type' = 'application/json' }
        $s = (Invoke-RawHttp 'GET' '/api/session' $H).Json
        Assert-True ($s.session.id -eq $sid -and $s.session.authorization.granted -and $s.progress.quick.done -eq 1 -and $s.current) 'La sesión se reanuda tras reiniciar ARSNET'

        $r = Invoke-RawHttp 'POST' '/api/session/snapshot' $HJ '{"which":"after"}'
        Assert-True ($r.Status -eq 200 -and $r.Json.session.after.state -eq 'RUNNING') 'Snapshot After iniciado'
        Assert-True ((Invoke-RawHttp 'POST' '/api/session/snapshot' $HJ '{"which":"after"}').Status -eq 409) 'No se duplica el snapshot After'
        $s = Wait-TestSession { param($x) $x.session.after.state -ne 'RUNNING' }
        Assert-True ($s.session.after.state -eq 'COMPLETED' -and $null -ne $s.comparison -and @($s.comparison.rows).Count -ge 8) 'Comparación Before/After disponible'
        Assert-True (@($s.comparison.rows | Where-Object { $_.label -eq 'RAM en uso' -and -not $_.comparable }).Count -eq 1) 'RAM marcada como no comparable'

        $r = Invoke-RawHttp 'POST' '/api/session/report' $HJ '{}'
        Assert-True ($r.Status -eq 200 -and ([string]$r.Json.session.report.html) -like "equipos/TEST-PC01/$sid/ARSNET_TEST-PC01_*.html") 'Reporte HTML generado' ([string]$r.Json.session.report.html)
        $rh = Invoke-RawHttp 'GET' ('/files/' + $r.Json.session.report.html)
        Assert-True ($rh.Status -eq 200 -and $rh.Head -match "default-src 'none'" -and $rh.Body -match 'Cliente &amp; Co' -and $rh.Body -notmatch '<b>autom') 'Reporte servido con CSP restrictiva y datos escapados'
        Assert-True ($rh.Body -match '<h2>Diagnóstico</h2>' -and $rh.Body -match 'Event Log') 'El reporte incluye la sección Diagnóstico'
        if ($r.Json.pdfJob) {
            $pdfJob = Wait-TestJob $r.Json.pdfJob.id 150
            $pdfStatus = $(if ($pdfJob) { $pdfJob.job.result.status } else { 'timeout' })
            Assert-True (@('PASS', 'NOT_AVAILABLE') -contains $pdfStatus) 'PDF del reporte (Edge headless)' $(if ($pdfJob) { $pdfJob.job.result.summary } else { 'timeout' })
            $s = (Invoke-RawHttp 'GET' '/api/session' $H).Json
            Assert-True ($s.session.report.pdfStatus -eq $pdfStatus) 'Estado del PDF registrado en la sesión'
            if ($pdfStatus -eq 'PASS') {
                $pdfPath = Join-Path $dataDir (([string]$s.session.report.pdf) -replace '/', '\')
                $pb = [IO.File]::ReadAllBytes($pdfPath)
                Assert-True ($pb.Length -gt 1000 -and [Text.Encoding]::ASCII.GetString($pb, 0, 4) -eq '%PDF') 'PDF válido junto al HTML' "$($pb.Length) bytes"
                Assert-True (-not (Test-Path -LiteralPath (Join-Path $dataDir "jobs\$($r.Json.pdfJob.id)\edge-profile"))) 'Perfil temporal de Edge eliminado'
            }
        } else { Assert-True $false 'El reporte inicia el job del PDF' }

        Assert-True ((Invoke-RawHttp 'POST' '/api/session/close' $HJ '{}').Status -eq 409) 'Cierre de sesión sin confirmación = 409'
        $r = Invoke-RawHttp 'POST' '/api/session/close' $HJ '{"confirm":true}'
        Assert-True ($r.Status -eq 200 -and $r.Json.session.state -eq 'CLOSED') 'Sesión cerrada'
        Assert-True ($null -eq (Invoke-RawHttp 'GET' '/api/session' $H).Json.session) 'Sin sesión abierta tras el cierre'
        $l = Invoke-RawHttp 'GET' '/api/sessions' $H
        Assert-True (@($l.Json.sessions | Where-Object { $_.id -eq $sid -and $_.state -eq 'CLOSED' -and $_.reportHtml }).Count -eq 1) 'El historial incluye la sesión cerrada con su reporte'
        Assert-True ((Invoke-RawHttp 'GET' "/api/session/get?id=$sid" $H).Json.session.id -eq $sid) 'Detalle de una sesión del historial'
        Assert-True ((Invoke-RawHttp 'GET' '/api/session/get?id=..\..\x' $H).Status -eq 404) 'Id de sesión no válido = 404'
        Assert-True (Test-Path -LiteralPath (Join-Path $dataDir 'equipos\TEST-PC01\equipo.json')) 'Ficha del equipo guardada (equipo.json)'
        $au = Invoke-RawHttp 'GET' '/api/audit?limit=500' $H
        $events = @($au.Json.entries | ForEach-Object { $_.event })
        $missing = @('session.open', 'session.authorize', 'session.checklist', 'session.snapshot', 'session.report', 'session.close', 'action.blocked') | Where-Object { $events -notcontains $_ }
        Assert-True (@($missing).Count -eq 0) 'Auditoría de la sesión completa' ($missing -join ', ')

        # ---------------------------------------------------------- Equipos, exportar e importar (Fase 4)
        Write-Section 'Servidor: equipos, exportar, importar y herramientas externas'
        $r = Invoke-RawHttp 'GET' '/api/equipos' $H
        Assert-True ($r.Status -eq 200 -and @($r.Json.equipos | Where-Object { $_.id -eq 'TEST-PC01' -and $_.sessions -eq 1 -and $_.lastSession.id -eq $sid }).Count -eq 1) 'Inventario de equipos con la sesión cerrada'
        $r = Invoke-RawHttp 'GET' '/api/equipo?id=TEST-PC01' $H
        Assert-True ($r.Status -eq 200 -and @($r.Json.sessions).Count -eq 1 -and @($r.Json.series).Count -eq 2 -and (@($r.Json.series | ForEach-Object { $_.which }) -join ',') -eq 'before,after') 'Ficha del equipo con los puntos Before/After para las gráficas' (@($r.Json.series | ForEach-Object { $_.which }) -join ',')
        Assert-True ((Invoke-RawHttp 'GET' '/api/equipo?id=..%5Cx' $H).Status -eq 404) 'Ficha de equipo con ID no válido = 404'
        Assert-True ((Invoke-RawHttp 'GET' '/api/equipo?id=NO-EXISTE' $H).Status -eq 404) 'Ficha de equipo inexistente = 404'

        Assert-True ((Invoke-RawHttp 'POST' '/api/export' $HJ '{"kind":"todo","id":"x"}').Json.code -eq 'bad-kind') 'Exportar: tipo no válido = 400'
        Assert-True ((Invoke-RawHttp 'POST' '/api/export' $HJ '{"kind":"equipo","id":"../x"}').Json.code -eq 'bad-equipo') 'Exportar: ID de equipo con ruta = 400'
        Assert-True ((Invoke-RawHttp 'POST' '/api/export' $HJ '{"kind":"session","id":"S20000101-000000-0000"}').Status -eq 404) 'Exportar: sesión inexistente = 404'
        $r = Invoke-RawHttp 'POST' '/api/export' $HJ ('{"kind":"session","id":"' + $sid + '"}')
        Assert-True ($r.Status -eq 200 -and ([string]$r.Json.file) -like 'exports/*.zip' -and $r.Json.sessions -eq 1 -and $r.Json.files -ge 3) 'Exportar la sesión en ZIP' $r.Body.Substring(0, [Math]::Min(200, $r.Body.Length))
        $zipName = [string]$r.Json.name
        $zr = Invoke-RawHttp 'GET' ('/files/' + $r.Json.file)
        Assert-True ($zr.Status -eq 200 -and $zr.Head -match 'Content-Type: application/zip' -and $zr.Body.StartsWith('PK')) 'El ZIP exportado se descarga como application/zip'
        Assert-True (@(404, 0) -contains (Invoke-RawHttp 'GET' '/files/exports/../config.json').Status) 'Traversal desde exports = 404 (o bloqueado por el antivirus)'
        Assert-True ((Invoke-RawHttp 'GET' '/files/exports/%2e%2e%5cconfig.json').Status -eq 404) 'Traversal codificado desde exports = 404'
        $strayZip = Join-Path $dataDir 'equipos\TEST-PC01\copia.zip'
        Copy-Item -LiteralPath (Join-Path $dataDir ('exports\' + $zipName)) -Destination $strayZip
        Assert-True ((Invoke-RawHttp 'GET' '/files/equipos/TEST-PC01/copia.zip').Status -eq 404) 'Solo se sirven ZIP de la carpeta exports'
        Remove-Item -LiteralPath $strayZip -Force

        $impDir = Join-Path $dataDir 'imports'
        if (-not (Test-Path -LiteralPath $impDir)) { New-Item -ItemType Directory -Path $impDir -Force | Out-Null }
        Copy-Item -LiteralPath (Join-Path $dataDir ('exports\' + $zipName)) -Destination $impDir
        $r = Invoke-RawHttp 'GET' '/api/imports' $H
        Assert-True (@($r.Json.files | Where-Object { $_.name -eq $zipName -and $_.valid -and $_.equipoId -eq 'TEST-PC01' -and $_.sessions -eq 1 }).Count -eq 1) 'El ZIP aparece en la lista de importación como válido'
        Assert-True ((Invoke-RawHttp 'POST' '/api/import' $HJ ('{"name":"' + $zipName + '"}')).Status -eq 409) 'Importar sin confirmación = 409'
        Assert-True ((Invoke-RawHttp 'POST' '/api/import' $HJ '{"name":"..\\..\\x.zip","confirm":true}').Json.code -eq 'bad-name') 'Importar: nombre con ruta = 400'
        $r = Invoke-RawHttp 'POST' '/api/import' $HJ ('{"name":"' + $zipName + '","confirm":true}')
        Assert-True ($r.Status -eq 200 -and @($r.Json.imported).Count -eq 0 -and @($r.Json.skipped | Where-Object { $_.id -eq $sid }).Count -eq 1) 'Importar una sesión que ya existe: se omite, no se sobrescribe'
        Assert-True ((Test-Path -LiteralPath (Join-Path $impDir ('importados\' + $zipName))) -and -not (Test-Path -LiteralPath (Join-Path $impDir $zipName))) 'El ZIP importado se archiva en imports\importados'

        # ZIP malicioso: entrada con ../ y sin manifiesto.
        Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
        $evilZip = Join-Path $impDir 'malicioso.zip'
        $fs = [IO.File]::Open($evilZip, 'Create')
        $za = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
        $en = $za.CreateEntry('../../arsnet-evil.txt'); $w = New-Object IO.StreamWriter($en.Open()); $w.Write('x'); $w.Dispose()
        $za.Dispose(); $fs.Dispose()
        $r = Invoke-RawHttp 'POST' '/api/import' $HJ '{"name":"malicioso.zip","confirm":true}'
        Assert-True ($r.Status -eq 400 -and $r.Json.code -eq 'invalid') 'ZIP malicioso (../, sin manifiesto) rechazado'
        Assert-True (-not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $dataDir) 'arsnet-evil.txt')) -and -not (Test-Path -LiteralPath (Join-Path $dataDir 'arsnet-evil.txt'))) 'El ZIP malicioso no escribe nada'

        # Herramientas externas: catálogo y validación (no se abre ni se aprueba nada real).
        $r = Invoke-RawHttp 'GET' '/api/tools' $H
        Assert-True ($r.Status -eq 200 -and $r.Json.catalog -and @($r.Json.tools).Count -eq 7) 'Catálogo de herramientas externas (7)'
        Assert-True ((Invoke-RawHttp 'POST' '/api/tools/approve' $HJ '{"id":"evil-tool","sha256":"00","confirm":true}').Json.code -eq 'unknown-tool') 'Aprobar una herramienta fuera de tools.json = 400'
        Assert-True ((Invoke-RawHttp 'POST' '/api/tools/open' $HJ '{"id":"..\\..\\cmd"}').Json.code -eq 'unknown-tool') 'Abrir con un id no válido = 400'
        $auto = @($r.Json.tools | Where-Object { $_.id -eq 'autoruns' }) | Select-Object -First 1
        if ($auto -and -not $auto.found) {
            Assert-True ((Invoke-RawHttp 'POST' '/api/tools/open' $HJ '{"id":"autoruns"}').Json.code -eq 'missing') 'Abrir una herramienta que no está en tools\ = 409'
            Assert-True ((Invoke-RawHttp 'POST' '/api/tools/approve' $HJ ('{"id":"autoruns","sha256":"' + ('A' * 64) + '","confirm":true}')).Json.code -eq 'missing') 'Aprobar una herramienta que no está en tools\ = 409'
        }

        $au = Invoke-RawHttp 'GET' '/api/audit?limit=500' $H
        $events = @($au.Json.entries | ForEach-Object { $_.event })
        $missing = @('data.export', 'data.import', 'data.import-rejected') | Where-Object { $events -notcontains $_ }
        Assert-True (@($missing).Count -eq 0) 'Auditoría de exportar e importar' ($missing -join ', ')

        $r = Invoke-RawHttp 'POST' '/api/shutdown' $HJ '{}'
        Assert-True ($r.Status -eq 409) 'Cierre sin confirmación = 409'
        $r = Invoke-RawHttp 'POST' '/api/shutdown' $HJ '{"confirm":true}'
        Assert-True ($r.Status -eq 200) 'Cierre con confirmación = 200'
        $exited = $proc.WaitForExit(10000)
        Assert-True $exited 'El proceso del servidor termina'
    } catch {
        Assert-True $false 'Pruebas de servidor' $_.Exception.Message
    } finally {
        if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath $dataDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ''
if ($script:Failed) {
    Write-Host "Resultado: $($script:Passed) OK, $($script:Failed) FALLIDAS" -ForegroundColor Red
    $script:Failures | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    exit 1
}
Write-Host "Resultado: $($script:Passed) pruebas OK" -ForegroundColor Green
exit 0

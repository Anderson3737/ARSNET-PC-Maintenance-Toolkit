# ARSNET - enrutado de peticiones (estáticos + API JSON)
# Las rutas se registran en $script:ArsRoutes['METODO /api/ruta'] = { param($Client, $Req, $Body) ... }

$script:ArsRoutes = @{}

function Invoke-ArsConnection([System.Net.Sockets.TcpClient]$Client) {
    $req = $null
    try { $req = Read-ArsHttpRequest -Client $Client -MaxBody $script:ArsMaxBody }
    catch { return }
    if ($null -eq $req) { return }
    if ($req.Error) {
        Send-ArsError $Client $req.Error 'Petición rechazada.' 'bad-request'
        return
    }

    $isApi = $req.Path.StartsWith('/api/')
    $reject = Test-ArsRequestSecurity -Req $req -Port $script:ArsPort -Token $script:ArsToken -IsApi $isApi
    if ($reject) {
        Write-ArsAudit ([ordered]@{ event = 'security.reject'; reason = $reject; method = $req.Method; path = $req.Path })
        if ($reject -eq 'token') {
            # Casi siempre es una pestaña de una ejecución anterior (se recarga sola): solo al log, sin aviso en consola.
            Write-ArsLog 'INFO' "Token de una ejecución anterior rechazado (la pestaña se recarga): $($req.Method) $($req.Path)"
        } else {
            Write-ArsLog 'WARN' "Petición rechazada ($reject): $($req.Method) $($req.Path)"
        }
        $status = 403
        if ($reject -eq 'content-type') { $status = 415 }
        Send-ArsError $Client $status "Petición rechazada por seguridad ($reject)." $reject
        return
    }

    try {
        if ($isApi) { Invoke-ArsApi $Client $req } else { Invoke-ArsStatic $Client $req }
    } catch {
        Write-ArsLog 'ERROR' "$($req.Method) $($req.Path): $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"
        try { Send-ArsError $Client 500 "Error interno: $($_.Exception.Message)" 'internal' } catch { }
    }
}

function Invoke-ArsStatic($Client, $Req) {
    if ($Req.Method -ne 'GET') { Send-ArsError $Client 405 'Método no permitido.' 'method'; return }
    if ($Req.Path -eq '/' -or $Req.Path -eq '/index.html') {
        $html = [IO.File]::ReadAllText((Join-Path $script:ArsStaticDir 'index.html'), [Text.Encoding]::UTF8)
        $html = $html.Replace('{{ARSNET_TOKEN}}', $script:ArsToken).Replace('{{ARSNET_VERSION}}', $script:ArsVersion)
        Send-ArsHttpResponse -Client $Client -Status 200 -ContentType 'text/html; charset=utf-8' -Body ($script:Utf8NoBom.GetBytes($html))
        return
    }
    if ($Req.Path -eq '/favicon.ico') {
        $ico = Join-Path $script:ArsStaticDir 'img\logo-mark.svg'
        Send-ArsHttpResponse -Client $Client -Status 200 -ContentType 'image/svg+xml' -Body ([IO.File]::ReadAllBytes($ico))
        return
    }
    if ($Req.Path.StartsWith('/static/')) {
        $full = Resolve-ArsSafePath $script:ArsStaticDir $Req.Path.Substring(8)
        if ($full) {
            Send-ArsHttpResponse -Client $Client -Status 200 -ContentType (Get-ArsMimeType $full) -Body ([IO.File]::ReadAllBytes($full))
            return
        }
    }
    if ($Req.Path.StartsWith('/files/')) {
        # Solo archivos generados por ARSNET dentro de data\ (reportes, informes de batería, exportaciones, etc.)
        $rel = $Req.Path.Substring(7)
        if ($rel -match '^(reports|jobs|equipos|exports)/') {
            $full = Resolve-ArsSafePath $script:ArsDataDir $rel
            $ext = [IO.Path]::GetExtension([string]$full).ToLowerInvariant()
            if ($full -and (($ext -in @('.html', '.pdf', '.txt', '.json', '.xml', '.csv')) -or ($ext -eq '.zip' -and $rel -match '^exports/[^/]+\.zip$'))) {
                Send-ArsHttpResponse -Client $Client -Status 200 -ContentType (Get-ArsMimeType $full) -Body ([IO.File]::ReadAllBytes($full)) -Csp $script:ArsCspReport
                return
            }
        }
    }
    Send-ArsError $Client 404 'No encontrado.' 'not-found'
}

function Invoke-ArsApi($Client, $Req) {
    $body = $null
    if ($Req.Method -eq 'POST') {
        if ($Req.Body) {
            try { $body = $Req.Body | ConvertFrom-Json } catch { Send-ArsError $Client 400 'JSON no válido.' 'bad-json'; return }
        }
        if ($null -eq $body) { $body = New-Object PSObject }
    }
    $key = "$($Req.Method) $($Req.Path)"
    $handler = $script:ArsRoutes[$key]
    if ($null -eq $handler) {
        $other = @($script:ArsRoutes.Keys | Where-Object { $_.EndsWith(" $($Req.Path)") })
        if ($other.Count -gt 0) { Send-ArsError $Client 405 'Método no permitido.' 'method'; return }
        Send-ArsError $Client 404 'Ruta API desconocida.' 'not-found'
        return
    }
    & $handler $Client $Req $body
}

function Test-ArsConfirmed($Body) {
    return ($null -ne $Body -and $Body.confirm -is [bool] -and $Body.confirm)
}

function Get-ArsStatus {
    $running = Get-ArsRunningJobs
    return [ordered]@{
        ok              = $true
        version         = $script:ArsVersion
        computer        = $env:COMPUTERNAME
        user            = "$env:USERDOMAIN\$env:USERNAME"
        isAdmin         = [bool]$script:ArsIsAdmin
        port            = $script:ArsPort
        root            = $script:ArsRoot
        dataDir         = $script:ArsDataDir
        dataDirFallback = [bool]$script:ArsDataFallback
        readOnlyMode    = [bool]$script:ArsConfig.readOnlyMode
        startedAt       = $script:ArsStartedAt
        warnings        = @($script:ArsWarnings)
        manifest        = $script:ArsManifest
        install         = $script:ArsInstallInfo
        runningJobs     = @($running | ForEach-Object { Get-ArsJobSummary $_ })
        company         = $script:ArsConfig.company
        sessionId       = $script:ArsCurrentSessionId
        session         = $script:ArsCurrentSessionInfo
        systemDrive     = $env:SystemDrive
        lastSnapshotJob = $script:ArsLastSnapshotJobId
    }
}

# Último arranque de Windows (no cambia mientras ARSNET está abierto: se lee una vez).
function Get-ArsBootTime {
    if (-not $script:ArsBootTime) {
        try { $script:ArsBootTime = ConvertTo-ArsIso (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime } catch { }
    }
    return $script:ArsBootTime
}

# ------------------------------------------------------------ Rutas

$script:ArsRoutes['GET /api/status'] = {
    param($Client, $Req, $Body)
    Send-ArsJson $Client 200 (Get-ArsStatus)
}

$script:ArsRoutes['GET /api/actions'] = {
    param($Client, $Req, $Body)
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; actions = (Get-ArsActionCatalog) })
}

$script:ArsRoutes['POST /api/run'] = {
    param($Client, $Req, $Body)
    $actionId = [string]$Body.action
    if ($actionId -notmatch '^[a-z0-9_]{1,64}$') { Send-ArsError $Client 400 'Identificador de acción no válido.' 'bad-action'; return }
    $action = $script:ArsActionIndex[$actionId]
    if ($null -eq $action) {
        Write-ArsAudit ([ordered]@{ event = 'action.rejected'; action = $actionId; reason = 'unknown-action' })
        Send-ArsError $Client 400 'Acción desconocida: no está en la lista permitida.' 'unknown-action'
        return
    }
    $v = Test-ArsActionParams $action $Body.params
    if (-not $v.Ok) {
        Write-ArsAudit ([ordered]@{ event = 'action.rejected'; action = $actionId; reason = 'bad-params'; detail = $v.Error })
        Send-ArsError $Client 400 $v.Error 'bad-params'
        return
    }
    if ($action.confirm -and -not (Test-ArsConfirmed $Body)) {
        Send-ArsError $Client 409 'Esta acción requiere confirmación explícita.' 'confirm-required'
        return
    }
    if ($action.mode -eq 'M' -and $script:ArsConfig.readOnlyMode) {
        Write-ArsAudit ([ordered]@{ event = 'action.blocked'; action = $actionId; reason = 'read-only-mode' })
        Send-ArsError $Client 409 'El modo solo lectura está activo (config.json): no se permiten acciones que modifiquen Windows.' 'read-only'
        return
    }
    if ($action.mode -eq 'M' -and (Get-Command 'Test-ArsSessionAllowsChanges' -ErrorAction SilentlyContinue)) {
        $why = Test-ArsSessionAllowsChanges
        if ($why) { Send-ArsError $Client 409 $why 'session-authorization'; return }
    }
    if ($action.requiresAdmin -and -not $script:ArsIsAdmin) {
        Write-ArsAudit ([ordered]@{ event = 'action.blocked'; action = $actionId; reason = 'requires-admin' })
        Send-ArsJson $Client 200 ([ordered]@{ ok = $true; status = 'REQUIRES_ADMIN'; message = 'Esta acción requiere ejecutar ARSNET como administrador. No se ejecutó nada.' })
        return
    }
    if ($action.kind -eq 'open') {
        try {
            Invoke-ArsOpenTool $action
        } catch {
            Write-ArsAudit ([ordered]@{ event = 'tool.open-failed'; action = $actionId; error = $_.Exception.Message })
            Send-ArsError $Client 409 "No se pudo abrir: $($_.Exception.Message)" 'open-failed'
            return
        }
        Write-ArsAudit ([ordered]@{ event = 'tool.open'; action = $actionId })
        if (Get-Command 'Add-ArsSessionTool' -ErrorAction SilentlyContinue) {
            try { Add-ArsSessionTool $actionId $action.title } catch { Write-ArsLog 'ERROR' "Sesión (herramienta): $($_.Exception.Message)" }
        }
        Send-ArsJson $Client 200 ([ordered]@{ ok = $true; status = 'OPENED'; message = "$($action.title) abierto." })
        return
    }
    $deny = Test-ArsJobAdmission $action
    if ($deny) { Send-ArsJson $Client $deny.Status ([ordered]@{ ok = $false; error = $deny.Message; code = $deny.Code; jobId = $deny.JobId }); return }

    $job = Start-ArsJob $action $v.Params $script:ArsCurrentSessionId
    if ($actionId -eq 'system_snapshot') { $script:ArsLastSnapshotJobId = $job.id }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; status = 'STARTED'; job = (Get-ArsJobSummary $job) })
}

$script:ArsRoutes['GET /api/jobs'] = {
    param($Client, $Req, $Body)
    $list = New-Object System.Collections.ArrayList
    foreach ($j in @($script:ArsJobs.Values)) { [void]$list.Insert(0, (Get-ArsJobSummary $j)) }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; jobs = $list })
}

$script:ArsRoutes['GET /api/job'] = {
    param($Client, $Req, $Body)
    $id = [string]$Req.Query['id']
    $detail = $null
    if ($id -match '^\d{8}-\d{6}-[0-9a-f]{6}$') { $detail = Get-ArsJobDetail $id }
    if ($null -eq $detail) { Send-ArsError $Client 404 'Job no encontrado.' 'not-found'; return }
    $detail.ok = $true
    Send-ArsJson $Client 200 $detail
}

$script:ArsRoutes['POST /api/job/cancel'] = {
    param($Client, $Req, $Body)
    $id = [string]$Body.id
    if ($id -notmatch '^\d{8}-\d{6}-[0-9a-f]{6}$') { Send-ArsError $Client 400 'Id no válido.' 'bad-id'; return }
    if (-not (Test-ArsConfirmed $Body)) { Send-ArsError $Client 409 'Confirma la cancelación.' 'confirm-required'; return }
    if (Stop-ArsJob $id) {
        Write-ArsAudit ([ordered]@{ event = 'action.cancel'; jobId = $id })
        Send-ArsJson $Client 200 ([ordered]@{ ok = $true })
    } else {
        Send-ArsError $Client 409 'El job no está en ejecución.' 'not-running'
    }
}

$script:ArsRoutes['GET /api/metrics'] = {
    param($Client, $Req, $Body)
    $m = Get-ArsMetrics
    $m.ok = $true
    Send-ArsJson $Client 200 $m
}

# Último job de cada acción (en orden de inicio): si hay una sesión abierta, prevalecen los de esa sesión.
function Get-ArsLastJobs([string[]]$Ids) {
    $sid = $script:ArsCurrentSessionId
    $last = [ordered]@{}
    foreach ($j in @($script:ArsJobs.Values)) {
        if ($Ids -notcontains $j.action) { continue }
        $cur = $last[$j.action]
        if ($null -eq $cur -or -not $sid -or [string]$j.sessionId -eq $sid -or [string]$cur.sessionId -ne $sid) { $last[$j.action] = $j }
    }
    return $last
}

# Estado del Repair Center: último resultado de cada paso (prioriza los de la sesión abierta).
$script:ArsRoutes['GET /api/repair/state'] = {
    param($Client, $Req, $Body)
    $ids = @('repair_precheck', 'restore_point_create', 'restore_point_list', 'dism_checkhealth', 'dism_scanhealth', 'dism_restorehealth', 'sfc_scannow', 'chkdsk_scan')
    $sid = $script:ArsCurrentSessionId
    $last = [ordered]@{}
    $lastJobs = Get-ArsLastJobs $ids
    foreach ($k in $lastJobs.Keys) { $last[$k] = Get-ArsJobSummary $lastJobs[$k] }
    $sfcRuns = New-Object System.Collections.ArrayList
    foreach ($j in @($script:ArsJobs.Values)) {
        if ($j.action -eq 'sfc_scannow' -and $j.state -eq 'COMPLETED' -and (-not $sid -or [string]$j.sessionId -eq $sid)) { [void]$sfcRuns.Add((Get-ArsJobSummary $j)) }
    }
    Send-ArsJson $Client 200 ([ordered]@{
        ok = $true; isAdmin = [bool]$script:ArsIsAdmin; pendingReboot = (Get-ArsPendingReboot); lastBoot = (Get-ArsBootTime)
        systemDrive = $env:SystemDrive; session = $script:ArsCurrentSessionInfo; readOnlyMode = [bool]$script:ArsConfig.readOnlyMode
        last = $last; sfcRuns = $sfcRuns
    })
}

# Estado de Diagnóstico: último resultado de cada módulo, con el recuento de hallazgos y los datos que usa la
# interfaz para decidir qué ofrecer (renovar IP solo con problema de DHCP, acciones de Defender solo si está activo…).
$script:ArsRoutes['GET /api/diag/state'] = {
    param($Client, $Req, $Body)
    $ids = @($script:ArsActions | Where-Object { $_.category -eq 'diag' } | ForEach-Object { $_.id })
    $last = [ordered]@{}
    $lastJobs = Get-ArsLastJobs $ids
    foreach ($k in $lastJobs.Keys) {
        $j = $lastJobs[$k]
        $s = Get-ArsJobSummary $j
        $counts = [ordered]@{ FAIL = 0; WARNING = 0; PASS = 0; INFO = 0; REQUIRES_ADMIN = 0 }
        $extra = [ordered]@{}
        if ($j.result) {
            foreach ($f in @($j.result.findings)) { if ($f -and $counts.Contains([string]$f.status)) { $counts[[string]$f.status]++ } }
            $m = $j.result.metrics
            if ($m) {
                foreach ($name in @('hints', 'dhcpProblem', 'failedLayer', 'nextSteps', 'symptom', 'defenderMode', 'days')) {
                    $v = $null
                    if ($m -is [System.Collections.IDictionary]) { if ($m.Contains($name)) { $v = $m[$name] } } else { $v = $m.$name }
                    if ($null -ne $v) { $extra[$name] = $v }
                }
            }
        }
        $s.counts = $counts
        $s.metrics = $extra
        $last[$k] = $s
    }
    Send-ArsJson $Client 200 ([ordered]@{
        ok = $true; isAdmin = [bool]$script:ArsIsAdmin; session = $script:ArsCurrentSessionInfo; readOnlyMode = [bool]$script:ArsConfig.readOnlyMode
        last = $last
    })
}

# Estado de Safe Cleanup (Fase 4): último análisis con sus categorías y archivos principales, y última limpieza.
$script:ArsRoutes['GET /api/cleanup/state'] = {
    param($Client, $Req, $Body)
    $last = Get-ArsLastJobs @('cleanup_scan', 'cleanup_run')
    $out = [ordered]@{ ok = $true; isAdmin = [bool]$script:ArsIsAdmin; session = $script:ArsCurrentSessionInfo; readOnlyMode = [bool]$script:ArsConfig.readOnlyMode; minAgeHours = 24; scan = $null; run = $null }
    foreach ($k in @('cleanup_scan', 'cleanup_run')) {
        $j = $last[$k]
        if (-not $j) { continue }
        $s = Get-ArsJobSummary $j
        if ($j.result) {
            $m = $j.result.metrics
            $s.metrics = $(if ($k -eq 'cleanup_scan') {
                    [ordered]@{ categories = $m.categories; informative = $m.informative; eligibleBytes = $m.eligibleBytes; systemDrive = $m.systemDrive; isAdmin = $m.isAdmin; minAgeHours = $m.minAgeHours }
                } else {
                    [ordered]@{ perCategory = $m.perCategory; freedBytes = $m.freedBytes; freedFiles = $m.freedFiles; freeDeltaBytes = $m.freeDeltaBytes }
                })
            $s.files = $j.result.files
        }
        $out[$(if ($k -eq 'cleanup_scan') { 'scan' } else { 'run' })] = $s
    }
    Send-ArsJson $Client 200 $out
}

$script:ArsRoutes['GET /api/audit'] = {
    param($Client, $Req, $Body)
    $limit = 200
    [void][int]::TryParse([string]$Req.Query['limit'], [ref]$limit)
    if ($limit -lt 1 -or $limit -gt 1000) { $limit = 200 }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; entries = (Get-ArsAuditTail $limit) })
}

$script:ArsRoutes['POST /api/relaunch-admin'] = {
    param($Client, $Req, $Body)
    if ($script:ArsIsAdmin) { Send-ArsError $Client 409 'ARSNET ya se está ejecutando como administrador.' 'already-admin'; return }
    if (-not (Test-ArsConfirmed $Body)) { Send-ArsError $Client 409 'Confirma el reinicio como administrador.' 'confirm-required'; return }
    if ((Get-ArsRunningJobs).Count -gt 0) { Send-ArsError $Client 409 'Hay acciones en curso. Espera a que terminen antes de reiniciar como administrador.' 'jobs-running'; return }
    $argLine = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File `"$script:ArsScriptPath`" -Port $script:ArsPort -StartDelayMs 1500 -ReuseTab"
    try {
        Start-Process -FilePath (Get-ArsSystemExe 'WindowsPowerShell\v1.0\powershell.exe') -Verb RunAs -ArgumentList $argLine | Out-Null
    } catch {
        Write-ArsAudit ([ordered]@{ event = 'server.elevation-denied' })
        Send-ArsError $Client 409 'La elevación fue cancelada o denegada (UAC). ARSNET sigue sin privilegios de administrador.' 'uac-denied'
        return
    }
    Write-ArsAudit ([ordered]@{ event = 'server.relaunch-admin' })
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; message = 'Se abrió una instancia elevada. Esta pestaña se reconectará automáticamente.' })
    $script:ArsRunning = $false
    $script:ArsExitMessage = 'Se abrió una instancia de ARSNET como administrador en otra ventana. Esta ventana se puede cerrar.'
}

$script:ArsRoutes['POST /api/shutdown'] = {
    param($Client, $Req, $Body)
    if (-not (Test-ArsConfirmed $Body)) { Send-ArsError $Client 409 'Confirma el cierre.' 'confirm-required'; return }
    $running = Get-ArsRunningJobs
    if ($running.Count -gt 0 -and -not ($Body.force -is [bool] -and $Body.force)) {
        Send-ArsError $Client 409 'Hay acciones en curso. Si cierras ARSNET, seguirán ejecutándose en segundo plano sin registrar el resultado.' 'jobs-running'
        return
    }
    Write-ArsAudit ([ordered]@{ event = 'server.shutdown-requested'; runningJobs = $running.Count })
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true })
    $script:ArsRunning = $false
    $script:ArsExitMessage = 'ARSNET se cerró desde la interfaz.'
}

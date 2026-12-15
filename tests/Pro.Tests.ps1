# Pruebas de la Fase 4 (funciones con datos y carpetas simuladas en %TEMP%): Safe Cleanup, temperaturas,
# herramientas de tools\, historial y fallos recurrentes, exportar/importar, recomendaciones y guía de perfiles.
# Se carga desde Run-Tests.ps1 (Unitarias), después de Diag.Tests.ps1 (Sessions.ps1 y Diag.Hardware.ps1 cargados).

Write-Section 'Fase 4: limpieza, herramientas, historial y recomendaciones'
. (Join-Path $Tk 'actions\Diag.Cleanup.ps1')
. (Join-Path $Tk 'lib\Tools.ps1')
. (Join-Path $Tk 'lib\History.ps1')
. (Join-Path $Tk 'lib\Recommendations.ps1')
# Auditoría y log no se inicializan en las unitarias.
function Write-ArsAudit($Entry) { }
function Write-ArsLog([string]$Level, [string]$Message) { }

$proTmp = Join-Path ([IO.Path]::GetTempPath()) ('arsnet-pro-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $proTmp -Force | Out-Null
function New-TestFile([string]$Path, [int]$Size, [int]$AgeDays) {
    $d = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    [IO.File]::WriteAllBytes($Path, (New-Object byte[] $Size))
    if ($AgeDays -gt 0) { $t = (Get-Date).AddDays(-$AgeDays); [IO.File]::SetCreationTime($Path, $t); [IO.File]::SetLastWriteTime($Path, $t) }
}

try {
    # ------------------------------------------------------------ Safe Cleanup: archivos
    $root = Join-Path $proTmp 'temp'
    $outside = Join-Path $proTmp 'outside'
    New-TestFile (Join-Path $root 'old1.tmp') 1000 3
    New-TestFile (Join-Path $root 'sub\old2.log') 2000 3
    [IO.Directory]::SetCreationTime((Join-Path $root 'sub'), (Get-Date).AddDays(-3))
    New-TestFile (Join-Path $root 'new.tmp') 500 0
    New-TestFile (Join-Path $root 'ro.tmp') 100 3
    (Get-Item (Join-Path $root 'ro.tmp')).Attributes = 'ReadOnly'
    New-TestFile (Join-Path $root 'locked.tmp') 100 3
    New-TestFile (Join-Path $root 'excl.tmp') 300 3
    New-TestFile (Join-Path $root 'arsnet-data\keep.txt') 100 3
    New-TestFile (Join-Path $outside 'victim.txt') 100 3
    $null = & cmd.exe /d /c "mklink /J `"$(Join-Path $root 'link')`" `"$outside`"" 2>&1
    $junctionOk = Test-Path -LiteralPath (Join-Path $root 'link\victim.txt')
    $cat = [ordered]@{ id = 'user_temp'; title = 'Prueba'; kind = 'files'; note = ''; roots = @(@{ path = $root; admin = $false; filter = '*'; recurse = $true }) }
    $protect = @((Join-Path $root 'arsnet-data') + '\')
    $cutoff = (Get-Date).AddHours(-24)
    $scan = Get-ArsCleanupScan $cat $cutoff $false $protect
    Assert-True ($scan.files -eq 6 -and $scan.eligibleFiles -eq 5 -and $scan.eligibleBytes -eq 3500) 'Safe Cleanup: análisis cuenta solo archivos de más de 24 h, sin seguir junctions ni entrar en datos protegidos' "$($scan.files) archivos, $($scan.eligibleFiles) elegibles, $($scan.eligibleBytes) B"
    Assert-True ($junctionOk) 'Safe Cleanup: junction de prueba creado (mklink /J)'
    $exKey = Get-ArsCleanupKey (Join-Path $root 'excl.tmp')
    Assert-True (@($scan.top | Where-Object { $_.key -eq $exKey }).Count -eq 1 -and $exKey -match '^[0-9a-f]{16}$') 'Safe Cleanup: los archivos listados llevan una clave para excluirlos'
    $ex = New-Object 'System.Collections.Generic.HashSet[string]'; [void]$ex.Add($exKey)
    $log = New-Object System.Collections.Generic.List[string]
    $fs = [IO.File]::Open((Join-Path $root 'locked.tmp'), 'Open', 'Read', 'None')
    try { $st = Invoke-ArsCleanupFiles $cat $cutoff $false $ex $protect $log } finally { $fs.Dispose() }
    Assert-True ($st.deletedFiles -eq 2 -and $st.deletedBytes -eq 3000 -and $st.readOnly -eq 1 -and $st.inUse -eq 1 -and $st.excluded -eq 1) 'Safe Cleanup: borra los antiguos y omite en uso, solo lectura y excluidos' "borrados $($st.deletedFiles) · en uso $($st.inUse) · ro $($st.readOnly) · excl $($st.excluded)"
    $survivors = @('new.tmp', 'ro.tmp', 'locked.tmp', 'excl.tmp', 'arsnet-data\keep.txt') | Where-Object { -not (Test-Path -LiteralPath (Join-Path $root $_)) }
    Assert-True (@($survivors).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $root 'old1.tmp'))) 'Safe Cleanup: conserva recientes, solo lectura, en uso, excluidos y datos de ARSNET' ($survivors -join ', ')
    Assert-True (Test-Path -LiteralPath (Join-Path $outside 'victim.txt')) 'Safe Cleanup: no borra nada fuera de la carpeta a través de un junction'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root 'sub')) -and $st.dirsRemoved -ge 1) 'Safe Cleanup: elimina carpetas antiguas que quedaron vacías'
    Assert-True ($log.Count -ge 5 -and @($log | Where-Object { $_ -match ';en-uso$' }).Count -eq 1) 'Safe Cleanup: registro CSV por archivo'

    $adminCat = [ordered]@{ id = 'win_temp'; title = 'Admin'; kind = 'files'; note = ''; roots = @(@{ path = $root; admin = $true; filter = '*'; recurse = $true }) }
    $s2 = Get-ArsCleanupScan $adminCat $cutoff $false $protect
    $r2 = Invoke-ArsCleanupFiles $adminCat $cutoff $false $null $protect $null
    Assert-True ($s2.skippedAdmin -and $s2.eligibleFiles -eq 0 -and @($r2.skippedAdmin).Count -eq 1 -and $r2.deletedFiles -eq 0 -and (Test-Path -LiteralPath (Join-Path $root 'excl.tmp'))) 'Safe Cleanup: sin administrador no analiza ni limpia carpetas de sistema'
    $cats = @(Get-ArsCleanupCategories)
    Assert-True ($cats.Count -eq 6 -and @($cats | Where-Object { $script:ArsCleanupIds -notcontains $_.id }).Count -eq 0) 'Safe Cleanup: 6 categorías con ID permitido'
    $runPattern = $script:ArsActionIndex['cleanup_run'].params.categories.pattern
    Assert-True ('user_temp,recycle' -match $runPattern -and 'user_temp;del' -notmatch $runPattern -and 'downloads' -notmatch $runPattern) 'Safe Cleanup: el parámetro de categorías solo admite la lista permitida (no Descargas)'

    # ------------------------------------------------------------ Safe Cleanup: Papelera
    function New-TestRecycleInfo([string]$Path, [datetime]$Deleted, [int64]$Size, [string]$Name) {
        $ms = New-Object IO.MemoryStream; $bw = New-Object IO.BinaryWriter($ms)
        $bw.Write([int64]2); $bw.Write($Size); $bw.Write($Deleted.ToFileTime()); $bw.Write([int32]($Name.Length + 1)); $bw.Write([Text.Encoding]::Unicode.GetBytes($Name + [char]0)); $bw.Flush()
        [IO.File]::WriteAllBytes($Path, $ms.ToArray()); $bw.Dispose()
    }
    $rb = Join-Path $proTmp 'bin'
    New-Item -ItemType Directory -Path $rb -Force | Out-Null
    New-TestRecycleInfo (Join-Path $rb '$IABC123.txt') (Get-Date).AddDays(-3) 1234 'C:\Users\x\doc.txt'
    New-TestFile (Join-Path $rb '$RABC123.txt') 1234 3
    New-TestRecycleInfo (Join-Path $rb '$IDEF456.txt') (Get-Date) 50 'C:\Users\x\hoy.txt'
    New-TestFile (Join-Path $rb '$RDEF456.txt') 50 0
    New-TestRecycleInfo (Join-Path $rb '$IGHI789') (Get-Date).AddDays(-5) 4000 'C:\Users\x\Carpeta'
    New-TestFile (Join-Path $rb '$RGHI789\a.bin') 4000 5
    $null = & cmd.exe /d /c "mklink /J `"$(Join-Path $rb '$RGHI789\enlace')`" `"$outside`"" 2>&1
    $info = Read-ArsRecycleInfo (Join-Path $rb '$IABC123.txt')
    Assert-True ($info.version -eq 2 -and $info.size -eq 1234 -and $info.name -eq 'C:\Users\x\doc.txt') 'Papelera: lee los metadatos $I (tamaño, fecha y ruta original)'
    $rcat = [ordered]@{ id = 'recycle'; title = 'Papelera'; kind = 'recycle'; note = ''; roots = @(@{ path = $rb; admin = $false; filter = '$I*'; recurse = $false }) }
    $rs = Get-ArsCleanupScan $rcat $cutoff $false @()
    Assert-True ($rs.files -eq 3 -and $rs.eligibleFiles -eq 2 -and $rs.eligibleBytes -eq 5234 -and @($rs.top | Where-Object { $_.path -eq 'C:\Users\x\doc.txt' }).Count -eq 1) 'Papelera: solo cuenta lo enviado hace más de 24 h y muestra la ruta original'
    $rr = Invoke-ArsCleanupRecycle $rcat $cutoff $null $null
    Assert-True ($rr.deletedFiles -eq 2 -and -not (Test-Path -LiteralPath (Join-Path $rb '$RABC123.txt')) -and -not (Test-Path -LiteralPath (Join-Path $rb '$IABC123.txt')) -and -not (Test-Path -LiteralPath (Join-Path $rb '$RGHI789'))) 'Papelera: vacía los elementos antiguos ($R y $I)'
    Assert-True ((Test-Path -LiteralPath (Join-Path $rb '$RDEF456.txt')) -and (Test-Path -LiteralPath (Join-Path $outside 'victim.txt'))) 'Papelera: conserva lo reciente y no sigue junctions de una carpeta borrada'

    # ------------------------------------------------------------ Temperaturas
    $sens = @(
        @{ hardware = 'Intel Core i7'; identifier = '/intelcpu/0/temperature/0'; name = 'CPU Package'; value = 97; max = 99 }
        @{ hardware = 'Intel Core i7'; identifier = '/intelcpu/0/temperature/1'; name = 'CPU Core #1 Distance to TjMax'; value = 3; max = 10 }
        @{ hardware = 'NVIDIA RTX'; identifier = '/gpu-nvidia/0/temperature/0'; name = 'GPU Core'; value = 70; max = 75 }
        @{ hardware = 'Samsung 980'; identifier = '/nvme/0/temperature/0'; name = 'Temperature'; value = 65; max = 66 })
    $tr = Complete-ArsResult (Get-ArsTempAnalysis $sens 'LibreHardwareMonitor')
    Assert-True ($tr.status -eq 'FAIL' -and $tr.metrics.maxCPU -eq 97 -and $tr.metrics.maxGPU -eq 70 -and $tr.metrics.maxDisco -eq 65) 'Temperaturas: CPU ≥ 95 °C = FAIL, métricas por componente' $tr.summary
    Assert-True (@($tr.tables[0].rows).Count -eq 3 -and @($tr.findings | Where-Object { $_.status -eq 'WARNING' -and $_.title -match 'Disco' }).Count -eq 1) 'Temperaturas: descarta "Distance to TjMax" y avisa del disco a 65 °C'
    Assert-True ($tr.metrics.hints.temps.status -eq 'FAIL' -and @($tr.findings | Where-Object { $_.evidence -match 'umbral|WARNING ≥' }).Count -ge 3) 'Temperaturas: umbrales visibles en la evidencia y hint para la checklist'
    $tn = Complete-ArsResult (Get-ArsTempAnalysis @() 'LibreHardwareMonitor')
    Assert-True ($tn.status -eq 'NOT_AVAILABLE') 'Temperaturas: sin sensores = NOT_AVAILABLE'

    # ------------------------------------------------------------ Herramientas de tools\
    $t = Get-ArsToolTrust 'Valid' 'Microsoft Corporation' 'Microsoft Corporation' 'AA' $null
    Assert-True ($t.trust -eq 'signed' -and $t.allowed) 'Herramientas: firma válida del editor esperado = se abre'
    $t = Get-ArsToolTrust 'Valid' 'Otra Empresa' 'Microsoft Corporation' 'AA' $null
    Assert-True ($t.trust -eq 'signer-mismatch' -and -not $t.allowed -and $t.approvable) 'Herramientas: firma de otro editor = requiere aprobación'
    $t = Get-ArsToolTrust 'NotSigned' $null '' 'AA' @{ sha256 = 'AA'; approvedAt = (Get-ArsNowIso) }
    Assert-True ($t.trust -eq 'approved' -and $t.allowed) 'Herramientas: sin firma pero con SHA256 aprobado = se abre'
    $t = Get-ArsToolTrust 'NotSigned' $null '' 'BB' @{ sha256 = 'AA'; approvedAt = (Get-ArsNowIso) }
    Assert-True ($t.trust -eq 'changed' -and -not $t.allowed) 'Herramientas: archivo cambiado tras aprobarlo = bloqueado'
    $t = Get-ArsToolTrust 'HashMismatch' 'Microsoft Corporation' 'Microsoft Corporation' 'AA' @{ sha256 = 'AA' }
    Assert-True ($t.trust -eq 'tampered' -and -not $t.allowed -and -not $t.approvable) 'Herramientas: firma que no coincide con el contenido = bloqueado y no aprobable'
    Assert-True ((Get-ArsCertName 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond') -eq 'Microsoft Corporation' -and (Get-ArsCertName 'CN="Foo, Inc.", O=Foo') -eq 'Foo, Inc.') 'Herramientas: nombre del firmante desde el certificado'
    $dataT = Join-Path $proTmp 'data'
    Initialize-ArsTools $Tk $dataT
    $catT = @(Get-ArsToolCatalog)
    $badT = @($catT | Where-Object { -not $_.url.StartsWith('https://') -or @($_.files | Where-Object { $_ -match '\\|\.\.' -or -not $_.EndsWith('.exe') }).Count })
    Assert-True ($catT.Count -eq 7 -and @($catT.id | Select-Object -Unique).Count -eq 7 -and $badT.Count -eq 0) 'Herramientas: catálogo de 7 herramientas con URL https y rutas relativas seguras'
    $script:ArsToolsDir = Join-Path $proTmp 'tools'
    New-Item -ItemType Directory -Path $script:ArsToolsDir -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $script:ArsToolsDir 'Autoruns64.exe'), 'no es un ejecutable real')
    $auto = $catT | Where-Object { $_.id -eq 'autoruns' }
    $s = Get-ArsToolState $auto @{}
    Assert-True ($s.found -and -not $s.allowed -and $s.approvable -and $s.sha256 -match '^[0-9A-F]{64}$') 'Herramientas: ejecutable sin firma encontrado y pendiente de aprobación' $s.trust
    Save-ArsToolTrustList @{ autoruns = [ordered]@{ sha256 = $s.sha256; approvedAt = (Get-ArsNowIso) } }
    $s = Get-ArsToolState $auto (Get-ArsToolTrustList)
    Assert-True ($s.trust -eq 'approved' -and $s.allowed) 'Herramientas: aprobación guardada en data\tools-trusted.json'
    [IO.File]::AppendAllText((Join-Path $script:ArsToolsDir 'Autoruns64.exe'), ' modificado')
    $s = Get-ArsToolState $auto (Get-ArsToolTrustList) -NoCache
    Assert-True ($s.trust -eq 'changed' -and -not $s.allowed) 'Herramientas: tras modificar el archivo queda bloqueado'
    Initialize-ArsTools $Tk $dataT

    # ------------------------------------------------------------ Historial y fallos recurrentes
    Assert-True ((Get-ArsFindingKey 'diag_x' 'Poco espacio: 9 %') -eq (Get-ArsFindingKey 'diag_x' 'Poco espacio: 12,5 %')) 'Historial: la clave de un hallazgo ignora los números'
    $entries = @(
        @{ id = 'S20261101-100000-aaaa'; openedAt = '2026-11-01T10:00:00+01:00'; findings = @(@{ key = 'a|disco'; title = 'Disco lleno'; status = 'WARNING'; source = 'Snapshot' }, @{ key = 'b|x'; title = 'Solo una vez'; status = 'FAIL'; source = 'X' }) }
        @{ id = 'S20261201-100000-bbbb'; openedAt = '2026-12-01T10:00:00+01:00'; findings = @(@{ key = 'a|disco'; title = 'Disco lleno'; status = 'FAIL'; source = 'Snapshot' }) }
        @{ id = 'S20261210-100000-cccc'; openedAt = '2026-12-10T10:00:00+01:00'; findings = @(@{ key = 'a|disco'; title = 'Disco lleno'; status = 'WARNING'; source = 'Snapshot' }) })
    $rec = (Get-ArsRecurringFindings $entries)
    Assert-True ($rec.Count -eq 1 -and $rec[0].count -eq 3 -and $rec[0].status -eq 'FAIL' -and $rec[0].last -match '2026-12-10') 'Historial: fallo recurrente en 3 sesiones (peor estado y última vez)'

    # ------------------------------------------------------------ Exportar / importar
    $A = Join-Path $proTmp 'A'; $B = Join-Path $proTmp 'B'
    $script:ArsVersion = 'test'
    $sid = 'S20261201-100000-abcd'
    $sessObj = [ordered]@{ id = $sid; equipoId = 'PC-TEST1'; state = 'CLOSED'; openedAt = '2026-12-01T10:00:00+01:00'; closedAt = $null; technician = 'Téc'; profile = 'quick'; authorization = @{ granted = $true }; openedBy = @{ computer = 'PC' }
        before = @{ status = 'WARNING'; findings = @(@{ status = 'WARNING'; title = 'Poco espacio libre: 12 %' }); metrics = @{ capturedAt = '2026-12-01T10:01:00+01:00'; sysDriveFreePct = 12; sysDriveFreeGB = 30; ramUsedPct = 60; startupCount = 9; reliability = @{ value = 6.5 } } }
        after = $null; actions = @(); tools = @(); checklists = @{}; report = $null }
    Write-ArsJsonFile (Join-Path $A "equipos\PC-TEST1\$sid\session.json") $sessObj
    [IO.File]::WriteAllText((Join-Path $A "equipos\PC-TEST1\$sid\ARSNET_PC-TEST1_reporte.html"), '<html>reporte</html>')
    [IO.File]::WriteAllText((Join-Path $A "equipos\PC-TEST1\$sid\notas.exe"), 'no se exporta')
    Write-ArsJsonFile (Join-Path $A 'equipos\PC-TEST1\equipo.json') ([ordered]@{ id = 'PC-TEST1'; computerName = 'PC'; model = 'Modelo X'; firstSeen = '2026-12-01T10:00:00+01:00'; lastSeen = '2026-12-01T10:00:00+01:00'; sessions = 1 })
    $script:ArsEquiposDir = Join-Path $A 'equipos'; Initialize-ArsHistory $A
    $e1 = Get-ArsHistoryEntry (Read-ArsJsonFile (Join-Path $A "equipos\PC-TEST1\$sid\session.json"))
    Assert-True (@($e1.points).Count -eq 1 -and $e1.points[0].freePct -eq 12 -and $e1.points[0].reliability -eq 6.5 -and @($e1.findings).Count -eq 1) 'Historial: puntos de las gráficas y hallazgos desde los snapshots'
    $ex1 = New-ArsExport 'equipo' 'PC-TEST1'
    Assert-True ($ex1.Ok -and (Test-Path -LiteralPath (Join-Path $A "exports\$($ex1.Name)")) -and $ex1.Files -eq 3 -and @($ex1.Skipped).Count -eq 1) 'Exportar: ZIP con equipo.json, sesión y reporte (omite extensiones no permitidas)' "$($ex1.Files) archivos · omitidos: $($ex1.Skipped -join ', ')"
    Assert-True (-not (New-ArsExport 'equipo' '..\x').Ok -and -not (New-ArsExport 'otra' 'PC-TEST1').Ok -and -not (New-ArsExport 'session' 'S20990101-000000-0000').Ok) 'Exportar: rechaza ID no válido, tipo desconocido o sesión inexistente'
    $zipA = Join-Path $A "exports\$($ex1.Name)"
    $script:ArsEquiposDir = Join-Path $B 'equipos'; New-Item -ItemType Directory -Path $script:ArsEquiposDir -Force | Out-Null; Initialize-ArsHistory $B
    New-Item -ItemType Directory -Path $script:ArsImportsDir -Force | Out-Null
    $im = Import-ArsArchive $zipA
    Assert-True ($im.Ok -and @($im.Imported).Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $B "equipos\PC-TEST1\$sid\ARSNET_PC-TEST1_reporte.html"))) 'Importar: sesión y reporte copiados en otro toolkit' $im.Error
    $eqB = Read-ArsJsonFile (Join-Path $B 'equipos\PC-TEST1\equipo.json')
    Assert-True ($eqB.model -eq 'Modelo X' -and [int]$eqB.sessions -eq 1) 'Importar: ficha del equipo creada con el recuento de sesiones'
    $im2 = Import-ArsArchive $zipA
    Assert-True ($im2.Ok -and @($im2.Imported).Count -eq 0 -and @($im2.Skipped).Count -eq 1) 'Importar: nunca sobrescribe una sesión que ya existe'
    Assert-True (@(Get-ChildItem -LiteralPath $script:ArsImportsDir -Directory -Filter '.staging-*').Count -eq 0) 'Importar: no deja carpetas temporales'

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    function New-TestZip([string]$Path, [hashtable]$Files, [string]$Equipo = 'PC-EVIL', [string[]]$Sessions = @('S20261201-100000-eeee'), [hashtable]$Override = @{}) {
        if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
        $z = [IO.Compression.ZipFile]::Open($Path, 'Create')
        $hashes = [ordered]@{}
        foreach ($k in $Files.Keys) {
            $bytes = [Text.Encoding]::UTF8.GetBytes([string]$Files[$k])
            $e = $z.CreateEntry($k); $s = $e.Open(); $s.Write($bytes, 0, $bytes.Length); $s.Dispose()
            $sha = [Security.Cryptography.SHA256]::Create(); $hashes[$k] = (-join ($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('X2') })); $sha.Dispose()
        }
        foreach ($k in $Override.Keys) { $hashes[$k] = $Override[$k] }
        $man = [ordered]@{ format = 'arsnet-export'; formatVersion = 1; equipoId = $Equipo; sessions = $Sessions; files = $hashes }
        $bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $man -Depth 5))
        $e = $z.CreateEntry('arsnet-export.json'); $s = $e.Open(); $s.Write($bytes, 0, $bytes.Length); $s.Dispose()
        $z.Dispose()
    }
    $evilSid = 'S20261201-100000-eeee'
    $okSession = (ConvertTo-Json ([ordered]@{ id = $evilSid; equipoId = 'PC-EVIL'; state = 'CLOSED' }))
    $evil = Join-Path $proTmp 'evil.zip'
    $cases = @(
        @{ name = 'ruta con ..'; files = @{ "equipos/PC-EVIL/$evilSid/session.json" = $okSession; "equipos/PC-EVIL/$evilSid/../../../evil.json" = 'x' } }
        @{ name = 'otro equipo'; files = @{ "equipos/PC-EVIL/$evilSid/session.json" = $okSession; 'equipos/OTRO/equipo.json' = '{}' } }
        @{ name = 'extensión .ps1'; files = @{ "equipos/PC-EVIL/$evilSid/session.json" = $okSession; "equipos/PC-EVIL/$evilSid/run.ps1" = 'x' } }
        @{ name = 'nombre reservado CON'; files = @{ "equipos/PC-EVIL/$evilSid/session.json" = $okSession; "equipos/PC-EVIL/$evilSid/con.json" = '{}' } }
        @{ name = 'ruta absoluta'; files = @{ "equipos/PC-EVIL/$evilSid/session.json" = $okSession; 'C:/Windows/evil.json' = '{}' } }
        @{ name = 'SHA256 alterado'; files = @{ "equipos/PC-EVIL/$evilSid/session.json" = $okSession }; override = @{ "equipos/PC-EVIL/$evilSid/session.json" = ('0' * 64) } }
        @{ name = 'session.json de otra sesión'; files = @{ "equipos/PC-EVIL/$evilSid/session.json" = (ConvertTo-Json @{ id = 'S20261201-100000-ffff'; equipoId = 'PC-EVIL'; state = 'CLOSED' }) } }
        @{ name = 'sesión no declarada'; files = @{ "equipos/PC-EVIL/$evilSid/session.json" = $okSession; 'equipos/PC-EVIL/S20261202-100000-1111/session.json' = '{}' } }
    )
    foreach ($c in $cases) {
        $ov = $(if ($c.override) { $c.override } else { @{} })
        New-TestZip $evil $c.files 'PC-EVIL' @($evilSid) $ov
        $res = Import-ArsArchive $evil
        Assert-True (-not $res.Ok -and -not (Test-Path -LiteralPath (Join-Path $B 'equipos\PC-EVIL')) -and -not (Test-Path -LiteralPath (Join-Path $proTmp 'evil.json'))) "Importar: rechaza ZIP con $($c.name) sin copiar nada" $res.Error
    }
    New-TestZip $evil @{ "equipos/PC-EVIL/$evilSid/session.json" = $okSession } 'PC-EVIL' @($evilSid) @{}
    $res = Import-ArsArchive $evil
    Assert-True ($res.Ok -and (Test-Path -LiteralPath (Join-Path $B "equipos\PC-EVIL\$evilSid\session.json"))) 'Importar: ZIP mínimo válido aceptado (control del caso anterior)' $res.Error
    Assert-True (-not (Test-ArsExportEntryName 'equipos/PC-1/S20261201-100000-abcd/a.html.' 'PC-1') -and -not (Test-ArsExportEntryName 'equipos/PC-1/S20261201-100000-abcd/./a.html' 'PC-1') -and (Test-ArsExportEntryName 'equipos/PC-1/S20261201-100000-abcd/Informe batería.html' 'PC-1')) 'Exportar/importar: nombres de archivo seguros (acentos sí; punto final y "." no)'

    # ------------------------------------------------------------ Recomendaciones
    $snap = [ordered]@{ sysDrive = 'C:'; sysDriveFreePct = 8; sysDriveFreeGB = 20; reliability = @{ value = 5 }; pendingReboot = @{ pending = $true; reasons = @('Windows Update') }
        uptimeHours = 200; lastBoot = '2026-12-01T08:00:00+01:00'; fastStartup = $true; antivirus = @{ available = $true; active = 'Windows Defender'; activeUpToDate = $false }
        firewall = @{ allEnabled = $true }; startupCount = 25; ramUsedPct = 95; ramTotalGB = 8 }
    $diag = @{
        diag_update = @{ title = 'Windows Update'; finishedAt = (Get-ArsNowIso); result = @{ findings = @(@{ status = 'FAIL'; title = 'Versión de Windows sin soporte' }, @{ status = 'PASS'; title = 'ok' }) } }
        diag_network = @{ title = 'Red'; finishedAt = (Get-ArsNowIso); result = @{ findings = @(@{ status = 'PASS'; title = 'ok' }) } }
        cleanup_scan = @{ title = 'Safe Cleanup: análisis'; finishedAt = (Get-ArsNowIso); result = @{ metrics = @{ eligibleBytes = 6GB }; findings = @() } }
    }
    $recs = (Get-ArsRecommendations $snap $diag @(@{ title = 'Disco lleno'; status = 'WARNING'; count = 3 }) 'PC-TEST1')
    $byId = @{}; foreach ($x in $recs) { $byId[$x.id] = $x }
    Assert-True ($byId.disk_free.status -eq 'FAIL' -and $byId.disk_free.threshold -match '10 %' -and $byId.disk_free.evidence -match '20 GB') 'Recomendaciones: espacio crítico con evidencia y umbral visibles'
    Assert-True ($byId.reliability.status -eq 'WARNING' -and $byId.pending_reboot.status -eq 'WARNING' -and $byId.uptime.status -eq 'WARNING' -and $byId.uptime.advice -match 'Fast Startup') 'Recomendaciones: estabilidad, reinicio pendiente y uptime (con Fast Startup)'
    Assert-True ($byId.antivirus.status -eq 'WARNING' -and $byId.firewall.status -eq 'PASS' -and $byId.startup.status -eq 'WARNING' -and $byId.ram.status -eq 'INFO') 'Recomendaciones: antivirus desactualizado, Firewall, inicio y RAM (solo informativa)'
    Assert-True ($byId['diag:diag_update'].status -eq 'FAIL' -and -not $byId.ContainsKey('diag:diag_network') -and $byId.cleanup.status -eq 'WARNING' -and $byId.recurring.status -eq 'WARNING') 'Recomendaciones: fallos de diagnóstico, limpieza recuperable y problemas repetidos'
    Assert-True ($recs[0].status -eq 'FAIL' -and $recs[$recs.Count - 1].status -eq 'PASS' -and @($recs | Where-Object { $_.status -ne 'PASS' -and -not $_.threshold }).Count -eq 0) 'Recomendaciones: ordenadas por gravedad y siempre con umbral'
    $recs0 = (Get-ArsRecommendations $null @{} @() '')
    $ids0 = @($recs0 | ForEach-Object { $_.id })
    Assert-True (@($recs0 | Where-Object { $_.id -eq 'disk_free' -and $_.status -eq 'NOT_TESTED' }).Count -eq 1 -and $ids0 -contains 'diag_none' -and $ids0 -notcontains 'recurring') 'Recomendaciones: sin datos = NOT_TESTED con qué ejecutar'
    $badActs = @($recs | ForEach-Object { $_.actions } | Where-Object { $_ -and -not $script:ArsActionIndex.ContainsKey($_) })
    Assert-True ($badActs.Count -eq 0) 'Recomendaciones: los botones apuntan a acciones de la allowlist' ($badActs -join ', ')

    # ------------------------------------------------------------ Guía de perfiles y métricas de la sesión
    $badSteps = New-Object System.Collections.ArrayList
    foreach ($k in $script:ArsProfiles.Keys) {
        foreach ($raw in @($script:ArsProfiles[$k].steps)) {
            $spec = $raw.TrimEnd('?'); $kind, $ref = $spec -split ':', 2
            $ok = $(switch ($kind) { 'snapshot' { @('before', 'after') -contains $ref } 'action' { $script:ArsActionIndex.ContainsKey($ref) } 'list' { $script:ArsChecklists.Contains($ref) } 'report' { $true } default { $false } })
            if (-not $ok) { [void]$badSteps.Add("$k/$raw") }
        }
        $lists = @($script:ArsProfiles[$k].steps | Where-Object { $_ -like 'list:*' } | ForEach-Object { $_.Substring(5) })
        if (@($script:ArsProfiles[$k].lists | Where-Object { $lists -notcontains $_ }).Count) { [void]$badSteps.Add("$k (faltan checklists del perfil)") }
    }
    Assert-True ($badSteps.Count -eq 0) 'Perfiles: todos los pasos apuntan a acciones, checklists o snapshots existentes' ($badSteps -join ', ')
    $gs = [pscustomobject]@{ id = $sid; profile = 'basic'; state = 'OPEN'; before = [pscustomobject]@{ state = 'COMPLETED'; status = 'PASS'; metrics = [pscustomobject]@{ capturedAt = (Get-ArsNowIso) } }; after = $null
        actions = @([pscustomobject]@{ action = 'diag_security'; state = 'COMPLETED'; resultStatus = 'PASS'; summary = 'ok'; jobId = 'j1' }, [pscustomobject]@{ action = 'diag_update'; state = 'TIMEOUT'; jobId = 'j2' })
        checklists = [pscustomobject]@{}; report = $null }
    $g = Get-ArsProfileGuide $gs $null
    $gUpd = @($g.steps | Where-Object { $_.id -eq 'action:diag_update' })[0]
    $gRun = @($g.steps | Where-Object { $_.id -eq 'action:cleanup_run' })[0]
    Assert-True ($g.done -eq 2 -and $g.next -eq 'action:diag_update' -and $gUpd.state -eq 'pending' -and $gUpd.detail -match 'TIMEOUT') 'Perfiles: guía con pasos hechos, siguiente paso y último intento fallido'
    Assert-True ($gRun.optional -and $gRun.mode -eq 'M' -and -not $gRun.auto -and @($g.steps | Where-Object { $_.id -eq 'action:diag_events' })[0].auto) 'Perfiles: las acciones que modifican Windows no se encadenan solas (opcionales y con confirmación)'
    $fakeJob = @{ id = 'j3'; action = 'cleanup_run'; title = 'Safe Cleanup'; mode = 'M'; category = 'cleanup'; state = 'COMPLETED'; startedAt = (Get-ArsNowIso); finishedAt = (Get-ArsNowIso); durationSec = 1; exitCode = 0; elevated = $false
        result = [ordered]@{ status = 'PASS'; summary = 'Liberados'; findings = @(); metrics = [ordered]@{ freedBytes = 100; perCategory = @(@{ id = 'user_temp'; deletedFiles = 1 }); audit = @(1); categories = @(1, 2, 3) } } }
    $ss = [pscustomobject]@{ actions = @() }
    Add-ArsSessionAction $ss $fakeJob
    $saved = @($ss.actions)[0]
    Assert-True ($saved.metrics.freedBytes -eq 100 -and $saved.metrics.Contains('perCategory') -and -not $saved.metrics.Contains('categories') -and -not $saved.metrics.Contains('audit')) 'Sesión: guarda solo las métricas clave de la acción (lista cerrada)'
} finally {
    Remove-Item -LiteralPath $proTmp -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $proTmp) { Get-ChildItem -LiteralPath $proTmp -Recurse -Force | ForEach-Object { try { $_.Attributes = 'Normal' } catch { } }; Remove-Item -LiteralPath $proTmp -Recurse -Force -ErrorAction SilentlyContinue }
}

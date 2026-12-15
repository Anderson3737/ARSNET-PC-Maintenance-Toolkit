# ARSNET - historial por equipo, inventario multi-equipo, fallos recurrentes y exportar/importar (Fase 4).
# Se carga después de Sessions.ps1 (usa sus rutas de datos y patrones de ID).
#
# Índice: resumen compacto de cada sesión en memoria, recalculado solo cuando cambia su session.json
# (tamaño o fecha). Las sesiones importadas aparecen solas.
# Exportar: ZIP en data\exports con arsnet-export.json (SHA256 de cada archivo).
# Importar: ZIP colocado en data\imports. Se valida TODO antes de copiar nada (rutas, extensiones, tamaños,
# SHA256, sesiones) y nunca se sobrescribe una sesión existente.

$script:ArsHistoryCache = @{}
$script:ArsExportExt = @('.json', '.html', '.pdf', '.txt', '.csv', '.xml', '.reg', '.log')
$script:ArsExportEntryPattern = '^equipos/([A-Za-z0-9][A-Za-z0-9_-]{1,39})/(equipo\.json|(S\d{8}-\d{6}-[0-9a-f]{4})/[\p{L}\p{N} _.()+-]{1,120}(/[\p{L}\p{N} _.()+-]{1,120}){0,4})$'
$script:ArsImportLimits = @{ Entries = 5000; EntryBytes = 200MB; TotalBytes = 1GB; Ratio = 1000 }

function Initialize-ArsHistory([string]$DataDir) {
    $script:ArsExportsDir = Join-Path $DataDir 'exports'
    $script:ArsImportsDir = Join-Path $DataDir 'imports'
    $script:ArsHistoryCache = @{}
}

# ------------------------------------------------------------ Índice de sesiones

function Get-ArsFindingKey([string]$Source, [string]$Title) {
    $t = (([string]$Title).ToLowerInvariant() -replace '\d+([.,]\d+)?', '#') -replace '\s+', ' '
    return ($Source + '|' + $t.Trim())
}

function Get-ArsHistoryEntry($S) {
    $points = New-Object System.Collections.ArrayList
    foreach ($w in @('before', 'after')) {
        $snap = $S.$w
        if (-not ($snap -and $snap.metrics)) { continue }
        $m = $snap.metrics
        $f = @($snap.findings | Where-Object { $_ })
        [void]$points.Add([ordered]@{
                which = $w; at = $(if ($m.capturedAt) { $m.capturedAt } else { $snap.finishedAt })
                reliability = $(if ($m.reliability) { $m.reliability.value } else { $null })
                freePct = $m.sysDriveFreePct; freeGB = $m.sysDriveFreeGB; ramPct = $m.ramUsedPct; startup = $m.startupCount
                fails = @($f | Where-Object { $_.status -eq 'FAIL' }).Count; warns = @($f | Where-Object { $_.status -eq 'WARNING' }).Count
            })
    }
    $events = $null
    foreach ($a in @($S.actions | Where-Object { $_ -and $_.action -eq 'diag_events' -and $_.state -eq 'COMPLETED' -and $_.metrics })) {
        $events = [ordered]@{ at = $a.finishedAt; days = $a.metrics.days; system = [int]$a.metrics.systemErrors; application = [int]$a.metrics.applicationErrors; errors = [int]$a.metrics.systemErrors + [int]$a.metrics.applicationErrors }
    }
    $sources = New-Object System.Collections.ArrayList
    foreach ($w in @('before', 'after')) { if ($S.$w) { [void]$sources.Add(@{ src = 'system_snapshot'; title = 'Snapshot del sistema'; findings = $S.$w.findings }) } }
    foreach ($a in @($S.actions | Where-Object { $_ -and $_.state -eq 'COMPLETED' })) { [void]$sources.Add(@{ src = [string]$a.action; title = [string]$a.title; findings = $a.findings }) }
    $seen = @{}
    $findings = New-Object System.Collections.ArrayList
    foreach ($x in $sources) {
        foreach ($f in @($x.findings)) {
            if (-not $f -or @('FAIL', 'WARNING') -notcontains [string]$f.status) { continue }
            $k = Get-ArsFindingKey $x.src ([string]$f.title)
            if ($seen.ContainsKey($k)) { if ($f.status -eq 'FAIL') { $seen[$k].status = 'FAIL' }; continue }
            $item = [ordered]@{ key = $k; source = $x.title; title = [string]$f.title; status = [string]$f.status }
            $seen[$k] = $item
            [void]$findings.Add($item)
        }
    }
    $e = Get-ArsSessionSummary $S
    $e.points = $points
    $e.events = $events
    $e.findings = $findings
    return $e
}

# Resúmenes de las sesiones (de un equipo o de todos), ordenados de la más antigua a la más reciente.
function Get-ArsHistoryEntries([string]$EquipoId = '') {
    $out = New-Object System.Collections.ArrayList
    $eqDirs = @()
    if ($EquipoId) {
        $d = Join-Path $script:ArsEquiposDir $EquipoId
        if (Test-Path -LiteralPath $d -PathType Container) { $eqDirs = @(Get-Item -LiteralPath $d) }
    } else {
        $eqDirs = @(Get-ChildItem -LiteralPath $script:ArsEquiposDir -Directory -ErrorAction SilentlyContinue)
    }
    foreach ($eq in $eqDirs) {
        foreach ($d in @(Get-ChildItem -LiteralPath $eq.FullName -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $script:ArsSessionIdPattern })) {
            $f = Join-Path $d.FullName 'session.json'
            $fi = Get-Item -LiteralPath $f -ErrorAction SilentlyContinue
            if (-not $fi) { continue }
            $stamp = "$($fi.Length)|$($fi.LastWriteTimeUtc.Ticks)"
            $c = $script:ArsHistoryCache[$f]
            if (-not $c -or $c.stamp -ne $stamp) {
                $s = $null
                try { $s = Read-ArsJsonFile $f } catch { }
                if (-not $s) { continue }
                $c = @{ stamp = $stamp; entry = (Get-ArsHistoryEntry $s) }
                $script:ArsHistoryCache[$f] = $c
            }
            [void]$out.Add($c.entry)
        }
    }
    $sorted = New-Object System.Collections.ArrayList
    foreach ($e in @($out | Sort-Object { [string]$_.id })) { [void]$sorted.Add($e) }
    return , $sorted
}

# Hallazgos FAIL/WARNING que se repiten en varias sesiones (mismo módulo y mismo título, sin contar números).
function Get-ArsRecurringFindings($Entries, [int]$MinSessions = 2) {
    $g = @{}
    foreach ($e in @($Entries)) {
        foreach ($f in @($e.findings)) {
            if (-not $f) { continue }
            if (-not $g.ContainsKey($f.key)) {
                $g[$f.key] = [ordered]@{ key = $f.key; title = $f.title; source = $f.source; status = $f.status; count = 0; sessions = New-Object System.Collections.ArrayList; first = $e.openedAt; last = $e.openedAt }
            }
            $x = $g[$f.key]
            if (-not $x.sessions.Contains([string]$e.id)) { [void]$x.sessions.Add([string]$e.id); $x.count = $x.sessions.Count; $x.last = $e.openedAt; $x.title = $f.title }
            if ($f.status -eq 'FAIL') { $x.status = 'FAIL' }
        }
    }
    $out = New-Object System.Collections.ArrayList
    $sel = @($g.Values | Where-Object { $_.count -ge $MinSessions } | Sort-Object @{ Expression = { $_.count }; Descending = $true }, @{ Expression = { if ($_.status -eq 'FAIL') { 0 } else { 1 } } }, @{ Expression = { $_.title } })
    foreach ($x in $sel) { [void]$out.Add($x) }
    return , $out
}

function Get-ArsSeries($Entries) {
    $out = New-Object System.Collections.ArrayList
    foreach ($e in @($Entries)) {
        foreach ($p in @($e.points)) {
            $x = [ordered]@{ sessionId = $e.id; openedAt = $e.openedAt }
            foreach ($k in $p.Keys) { $x[$k] = $p[$k] }
            [void]$out.Add($x)
        }
    }
    return , $out
}

function Get-ArsEquiposList {
    $all = Get-ArsHistoryEntries
    $by = @{}
    foreach ($e in $all) { if (-not $by.ContainsKey([string]$e.equipoId)) { $by[[string]$e.equipoId] = New-Object System.Collections.ArrayList }; [void]$by[[string]$e.equipoId].Add($e) }
    $list = New-Object System.Collections.ArrayList
    foreach ($eq in @(Get-ChildItem -LiteralPath $script:ArsEquiposDir -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $script:ArsEquipoIdPattern })) {
        $info = $null
        try { $info = Read-ArsJsonFile (Join-Path $eq.FullName 'equipo.json') } catch { }
        $entries = @($by[$eq.Name] | Where-Object { $_ })
        if (-not $info -and -not $entries.Count) { continue }
        $last = $(if ($entries.Count) { $entries[$entries.Count - 1] } else { $null })
        $lastPoint = $null
        foreach ($e in $entries) { foreach ($p in @($e.points)) { $lastPoint = $p } }
        [void]$list.Add([ordered]@{
                id = $eq.Name
                computerName = $(if ($info) { $info.computerName } else { $null }); manufacturer = $(if ($info) { $info.manufacturer } else { $null })
                model = $(if ($info) { $info.model } else { $null }); biosSerial = $(if ($info) { $info.biosSerial } else { $null })
                clientName = $(if ($info -and $info.clientName) { $info.clientName } elseif ($last) { $last.clientName } else { $null })
                firstSeen = $(if ($info) { $info.firstSeen } else { $null }); lastSeen = $(if ($info -and $info.lastSeen) { $info.lastSeen } elseif ($last) { $last.openedAt } else { $null })
                sessions = $entries.Count; open = (@($entries | Where-Object { $_.state -eq 'OPEN' }).Count -gt 0)
                lastSession = $(if ($last) { [ordered]@{ id = $last.id; openedAt = $last.openedAt; state = $last.state; technician = $last.technician; profile = $last.profile } } else { $null })
                lastPoint = $lastPoint
                recurring = (Get-ArsRecurringFindings $entries).Count
            })
    }
    $sorted = New-Object System.Collections.ArrayList
    foreach ($x in @($list | Sort-Object { [string]$_.lastSeen } -Descending)) { [void]$sorted.Add($x) }
    return , $sorted
}

# ------------------------------------------------------------ Exportar

function Test-ArsExportEntryName([string]$Name, [string]$EquipoId) {
    if (-not $Name -or $Name.Length -gt 260) { return $false }
    if ($Name -match '(^|/)\.{1,2}(/|$)' -or $Name.Contains('\') -or $Name.Contains(':')) { return $false }
    # Nombres reservados de Windows (CON, NUL, COM1…) y segmentos que acaban en punto o espacio (Windows los recorta).
    foreach ($seg in $Name.Split('/')) {
        if ($seg -match '^(?i:con|prn|aux|nul|com\d|lpt\d)(\..*)?$' -or $seg -match '[. ]$') { return $false }
    }
    $m = [regex]::Match($Name, $script:ArsExportEntryPattern)
    if (-not $m.Success) { return $false }
    if ($EquipoId -and $m.Groups[1].Value -cne $EquipoId) { return $false }
    if ($script:ArsExportExt -notcontains [IO.Path]::GetExtension($Name).ToLowerInvariant()) { return $false }
    return $true
}

function New-ArsExport([string]$Kind, [string]$Id) {
    $sessionIds = @()
    if ($Kind -eq 'session') {
        $dir = Find-ArsSessionDir $Id
        if (-not $dir) { return @{ Ok = $false; Code = 'not-found'; Error = 'Sesión no encontrada.' } }
        $equipoId = Split-Path -Leaf (Split-Path -Parent $dir)
        $sessionIds = @($Id)
    } elseif ($Kind -eq 'equipo') {
        if ($Id -notmatch $script:ArsEquipoIdPattern) { return @{ Ok = $false; Code = 'bad-equipo'; Error = 'ID de equipo no válido.' } }
        $equipoId = $Id
        $eqDir = Join-Path $script:ArsEquiposDir $equipoId
        if (-not (Test-Path -LiteralPath $eqDir -PathType Container)) { return @{ Ok = $false; Code = 'not-found'; Error = 'Equipo no encontrado.' } }
        $sessionIds = @(Get-ChildItem -LiteralPath $eqDir -Directory | Where-Object { $_.Name -match $script:ArsSessionIdPattern -and (Test-Path -LiteralPath (Join-Path $_.FullName 'session.json')) } | Sort-Object Name | ForEach-Object { $_.Name })
        if (-not $sessionIds.Count) { return @{ Ok = $false; Code = 'empty'; Error = 'El equipo no tiene sesiones que exportar.' } }
    } else {
        return @{ Ok = $false; Code = 'bad-kind'; Error = 'Indica session o equipo.' }
    }
    $eqDir = Join-Path $script:ArsEquiposDir $equipoId
    $files = New-Object System.Collections.ArrayList
    $skipped = New-Object System.Collections.ArrayList
    $eqFile = Join-Path $eqDir 'equipo.json'
    if (Test-Path -LiteralPath $eqFile) { [void]$files.Add(@{ Full = $eqFile; Rel = "equipos/$equipoId/equipo.json" }) }
    foreach ($sid in $sessionIds) {
        $sd = Join-Path $eqDir $sid
        $base = [IO.Path]::GetFullPath($sd).TrimEnd('\')
        foreach ($f in @(Get-ChildItem -LiteralPath $sd -Recurse -File -ErrorAction SilentlyContinue)) {
            if ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            $rel = "equipos/$equipoId/$sid/" + $f.FullName.Substring($base.Length + 1).Replace('\', '/')
            if (Test-ArsExportEntryName $rel $equipoId) { [void]$files.Add(@{ Full = $f.FullName; Rel = $rel }) } else { [void]$skipped.Add($rel) }
        }
    }
    if (-not (Test-Path -LiteralPath $script:ArsExportsDir)) { New-Item -ItemType Directory -Path $script:ArsExportsDir -Force | Out-Null }
    $tag = $(if ($Kind -eq 'session') { $Id } else { 'equipo' })
    $name = 'ARSNET_{0}_{1}_{2}.zip' -f $equipoId, $tag, (Get-Date).ToString('yyyyMMdd-HHmmss')
    $zipPath = Join-Path $script:ArsExportsDir $name
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $hashes = [ordered]@{}
    $zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($f in $files) {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.Full, $f.Rel, [IO.Compression.CompressionLevel]::Optimal)
            $hashes[$f.Rel] = (Get-FileHash -LiteralPath $f.Full -Algorithm SHA256).Hash
        }
        $manifest = [ordered]@{
            format = 'arsnet-export'; formatVersion = 1; toolkitVersion = $script:ArsVersion; kind = $Kind
            equipoId = $equipoId; sessions = $sessionIds; createdAt = (Get-ArsNowIso); createdOn = $env:COMPUTERNAME
            algorithm = 'SHA256'; files = $hashes
        }
        $entry = $zip.CreateEntry('arsnet-export.json')
        $w = New-Object IO.StreamWriter($entry.Open(), $script:Utf8NoBom)
        try { $w.Write((ConvertTo-ArsJson $manifest)) } finally { $w.Dispose() }
    } finally { $zip.Dispose() }
    $size = (Get-Item -LiteralPath $zipPath).Length
    Write-ArsAudit ([ordered]@{ event = 'data.export'; kind = $Kind; equipoId = $equipoId; sessions = $sessionIds.Count; file = $name; files = $files.Count; skipped = $skipped.Count })
    return @{ Ok = $true; Name = $name; Rel = "exports/$name"; Size = $size; Sessions = $sessionIds.Count; Files = $files.Count; Skipped = $skipped }
}

# ------------------------------------------------------------ Importar

function Read-ArsZipManifest($Zip) {
    $m = $Zip.GetEntry('arsnet-export.json')
    if (-not $m) { return @{ Ok = $false; Error = 'No es una exportación de ARSNET (falta arsnet-export.json).' } }
    if ($m.Length -gt 2MB) { return @{ Ok = $false; Error = 'arsnet-export.json demasiado grande.' } }
    $r = New-Object IO.StreamReader($m.Open(), [Text.Encoding]::UTF8)
    try { $text = $r.ReadToEnd() } finally { $r.Dispose() }
    $j = $null
    try { $j = $text | ConvertFrom-Json } catch { return @{ Ok = $false; Error = 'arsnet-export.json no es JSON válido.' } }
    if ([string]$j.format -ne 'arsnet-export' -or [int]$j.formatVersion -ne 1) { return @{ Ok = $false; Error = 'Formato de exportación no compatible.' } }
    if ([string]$j.equipoId -notmatch $script:ArsEquipoIdPattern) { return @{ Ok = $false; Error = 'ID de equipo no válido en la exportación.' } }
    foreach ($sid in @($j.sessions)) { if ([string]$sid -notmatch $script:ArsSessionIdPattern) { return @{ Ok = $false; Error = "ID de sesión no válido: $sid" } } }
    if (-not $j.files) { return @{ Ok = $false; Error = 'La exportación no lista archivos.' } }
    return @{ Ok = $true; Manifest = $j }
}

# Valida el ZIP completo sin extraer nada. Devuelve @{ Ok; Error; Manifest; Entries }.
function Test-ArsImportArchive($Zip) {
    $mr = Read-ArsZipManifest $Zip
    if (-not $mr.Ok) { return $mr }
    $man = $mr.Manifest
    $eq = [string]$man.equipoId
    $hashes = @{}
    foreach ($p in $man.files.PSObject.Properties) { $hashes[$p.Name] = ([string]$p.Value).ToUpperInvariant() }
    if ($Zip.Entries.Count -gt $script:ArsImportLimits.Entries) { return @{ Ok = $false; Error = 'Demasiados archivos en el ZIP.' } }
    $entries = New-Object System.Collections.ArrayList
    $total = [int64]0
    $seen = @{}
    foreach ($e in $Zip.Entries) {
        $name = $e.FullName
        if ($name -eq 'arsnet-export.json') { continue }
        if ($name.EndsWith('/') -and $e.Length -eq 0) { continue }
        if (-not (Test-ArsExportEntryName $name $eq)) { return @{ Ok = $false; Error = "Ruta no permitida en el ZIP: $name" } }
        if ($e.Length -gt $script:ArsImportLimits.EntryBytes) { return @{ Ok = $false; Error = "Archivo demasiado grande: $name" } }
        if ($e.CompressedLength -gt 0 -and $e.Length -gt 10MB -and ($e.Length / $e.CompressedLength) -gt $script:ArsImportLimits.Ratio) { return @{ Ok = $false; Error = "Compresión anómala (posible ZIP bomb): $name" } }
        $total += $e.Length
        if ($total -gt $script:ArsImportLimits.TotalBytes) { return @{ Ok = $false; Error = 'El contenido del ZIP supera 1 GB.' } }
        if (-not $hashes.ContainsKey($name)) { return @{ Ok = $false; Error = "Archivo no listado en el manifiesto: $name" } }
        if ($seen.ContainsKey($name.ToLowerInvariant())) { return @{ Ok = $false; Error = "Archivo duplicado en el ZIP: $name" } }
        $seen[$name.ToLowerInvariant()] = $true
        $m = [regex]::Match($name, $script:ArsExportEntryPattern)
        $sid = $m.Groups[3].Value
        if ($sid -and @($man.sessions) -notcontains $sid) { return @{ Ok = $false; Error = "Sesión no declarada en el manifiesto: $sid" } }
        [void]$entries.Add(@{ Entry = $e; Name = $name; Sha = $hashes[$name]; Session = $sid })
    }
    foreach ($k in $hashes.Keys) { if (-not $seen.ContainsKey($k.ToLowerInvariant())) { return @{ Ok = $false; Error = "Falta en el ZIP un archivo del manifiesto: $k" } } }
    foreach ($sid in @($man.sessions)) {
        if (-not $seen.ContainsKey(("equipos/$eq/$sid/session.json").ToLowerInvariant())) { return @{ Ok = $false; Error = "Falta session.json de la sesión $sid" } }
    }
    return @{ Ok = $true; Manifest = $man; Entries = $entries }
}

function Merge-ArsEquipoInfo($Local, $Imported) {
    if (-not $Local) { return $Imported }
    foreach ($k in @('computerName', 'biosSerial', 'manufacturer', 'model', 'clientName')) {
        if (-not $Local.$k -and $Imported.$k) { Set-ArsProp $Local $k $Imported.$k }
    }
    $lf = ConvertTo-ArsDateTime $Local.firstSeen; $if_ = ConvertTo-ArsDateTime $Imported.firstSeen
    if ($if_ -and (-not $lf -or $if_ -lt $lf)) { Set-ArsProp $Local 'firstSeen' $Imported.firstSeen }
    $ll = ConvertTo-ArsDateTime $Local.lastSeen; $il = ConvertTo-ArsDateTime $Imported.lastSeen
    if ($il -and (-not $ll -or $il -gt $ll)) { Set-ArsProp $Local 'lastSeen' $Imported.lastSeen }
    return $Local
}

function Import-ArsArchive([string]$ZipPath) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = $null
    try { $zip = [IO.Compression.ZipFile]::OpenRead($ZipPath) } catch { return @{ Ok = $false; Code = 'bad-zip'; Error = "No se pudo abrir el ZIP: $($_.Exception.Message)" } }
    $staging = Join-Path $script:ArsImportsDir ('.staging-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        $v = Test-ArsImportArchive $zip
        if (-not $v.Ok) { return @{ Ok = $false; Code = 'invalid'; Error = $v.Error } }
        $man = $v.Manifest
        $eq = [string]$man.equipoId
        $stageFull = [IO.Path]::GetFullPath($staging).TrimEnd('\')
        New-Item -ItemType Directory -Path $staging -Force | Out-Null
        foreach ($x in $v.Entries) {
            $dest = [IO.Path]::GetFullPath((Join-Path $staging ($x.Name -replace '/', '\')))
            if (-not $dest.StartsWith($stageFull + '\', [StringComparison]::OrdinalIgnoreCase)) { return @{ Ok = $false; Code = 'invalid'; Error = "Ruta no permitida: $($x.Name)" } }
            $dd = Split-Path -Parent $dest
            if (-not (Test-Path -LiteralPath $dd)) { New-Item -ItemType Directory -Path $dd -Force | Out-Null }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($x.Entry, $dest, $false)
            $h = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
            if ($h -ne $x.Sha) { return @{ Ok = $false; Code = 'invalid'; Error = "SHA256 no coincide (archivo dañado o modificado): $($x.Name)" } }
        }
        $stEq = Join-Path $staging "equipos\$eq"
        foreach ($sid in @($man.sessions)) {
            $s = $null
            try { $s = Read-ArsJsonFile (Join-Path $stEq "$sid\session.json") } catch { }
            if (-not $s -or [string]$s.id -ne $sid -or [string]$s.equipoId -ne $eq -or @('OPEN', 'CLOSED') -notcontains [string]$s.state) {
                return @{ Ok = $false; Code = 'invalid'; Error = "session.json no válido en la sesión $sid" }
            }
        }
        # Validado: se copian las sesiones nuevas (nunca se sobrescribe una existente).
        $imported = New-Object System.Collections.ArrayList
        $skipped = New-Object System.Collections.ArrayList
        $localEq = Join-Path $script:ArsEquiposDir $eq
        if (-not (Test-Path -LiteralPath $localEq)) { New-Item -ItemType Directory -Path $localEq -Force | Out-Null }
        foreach ($sid in @($man.sessions)) {
            if (Find-ArsSessionDir $sid) { [void]$skipped.Add([ordered]@{ id = $sid; reason = 'Ya existe en este toolkit' }); continue }
            [IO.Directory]::Move((Join-Path $stEq $sid), (Join-Path $localEq $sid))
            [void]$imported.Add($sid)
        }
        $impInfo = $null
        try { $impInfo = Read-ArsJsonFile (Join-Path $stEq 'equipo.json') } catch { }
        $localFile = Join-Path $localEq 'equipo.json'
        $local = $null
        try { $local = Read-ArsJsonFile $localFile } catch { }
        $merged = $null
        if ($impInfo) { $merged = Merge-ArsEquipoInfo $local $impInfo } elseif ($local) { $merged = $local }
        if (-not $merged) { $merged = [pscustomobject]([ordered]@{ id = $eq; firstSeen = $null; lastSeen = $null; sessions = 0 }) }
        Set-ArsProp $merged 'id' $eq
        Set-ArsProp $merged 'sessions' @(Get-ChildItem -LiteralPath $localEq -Directory | Where-Object { $_.Name -match $script:ArsSessionIdPattern }).Count
        Write-ArsJsonFile $localFile $merged
        Write-ArsAudit ([ordered]@{ event = 'data.import'; file = (Split-Path -Leaf $ZipPath); equipoId = $eq; imported = @($imported); skipped = @($skipped | ForEach-Object { $_.id }); from = [string]$man.createdOn })
        Write-ArsLog 'INFO' "Importación $((Split-Path -Leaf $ZipPath)): $($imported.Count) sesión(es) de $eq, $($skipped.Count) omitida(s)."
        return @{ Ok = $true; EquipoId = $eq; Imported = $imported; Skipped = $skipped; From = [string]$man.createdOn; CreatedAt = $man.createdAt }
    } finally {
        if ($zip) { $zip.Dispose() }
        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Get-ArsImportList {
    $list = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $script:ArsImportsDir)) { return , $list }
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    foreach ($f in @(Get-ChildItem -LiteralPath $script:ArsImportsDir -File -Filter '*.zip' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 50)) {
        $x = [ordered]@{ name = $f.Name; size = $f.Length; modified = (ConvertTo-ArsIso $f.LastWriteTime); valid = $false; error = $null; equipoId = $null; sessions = 0; createdAt = $null; createdOn = $null; kind = $null }
        if ($f.Name -notmatch '^[A-Za-z0-9_.()+ -]{1,120}\.zip$') { $x.error = 'Nombre de archivo no admitido (usa letras, números, guion y guion bajo).' }
        else {
            $zip = $null
            try {
                $zip = [IO.Compression.ZipFile]::OpenRead($f.FullName)
                $m = Read-ArsZipManifest $zip
                if ($m.Ok) {
                    $x.valid = $true; $x.equipoId = [string]$m.Manifest.equipoId; $x.sessions = @($m.Manifest.sessions).Count
                    $x.createdAt = $m.Manifest.createdAt; $x.createdOn = $m.Manifest.createdOn; $x.kind = $m.Manifest.kind
                } else { $x.error = $m.Error }
            } catch { $x.error = "ZIP no válido: $($_.Exception.Message)" } finally { if ($zip) { $zip.Dispose() } }
        }
        [void]$list.Add($x)
    }
    return , $list
}

# ------------------------------------------------------------ Rutas

$script:ArsRoutes['GET /api/equipos'] = {
    param($Client, $Req, $Body)
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; equipos = (Get-ArsEquiposList) })
}

$script:ArsRoutes['GET /api/equipo'] = {
    param($Client, $Req, $Body)
    $id = [string]$Req.Query['id']
    if ($id -notmatch $script:ArsEquipoIdPattern -or -not (Test-Path -LiteralPath (Join-Path $script:ArsEquiposDir $id) -PathType Container)) { Send-ArsError $Client 404 'Equipo no encontrado.' 'not-found'; return }
    $info = $null
    try { $info = Read-ArsJsonFile (Join-Path (Join-Path $script:ArsEquiposDir $id) 'equipo.json') } catch { }
    $entries = Get-ArsHistoryEntries $id
    $sessions = New-Object System.Collections.ArrayList
    foreach ($e in @($entries)) {
        $x = [ordered]@{}
        foreach ($k in $e.Keys) { if (@('points', 'findings') -notcontains $k) { $x[$k] = $e[$k] } }
        $x.findingCount = @($e.findings).Count
        [void]$sessions.Insert(0, $x)
    }
    Send-ArsJson $Client 200 ([ordered]@{
            ok = $true; equipo = $info; id = $id; sessions = $sessions; series = (Get-ArsSeries $entries)
            recurring = (Get-ArsRecurringFindings $entries); current = ($script:ArsCurrentSessionInfo -and [string]$script:ArsCurrentSessionInfo.equipoId -eq $id)
        })
}

$script:ArsRoutes['POST /api/export'] = {
    param($Client, $Req, $Body)
    $res = New-ArsExport ([string]$Body.kind) ([string]$Body.id)
    if (-not $res.Ok) { Send-ArsError $Client $(if ($res.Code -eq 'not-found') { 404 } else { 400 }) $res.Error $res.Code; return }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; name = $res.Name; file = $res.Rel; size = $res.Size; sessions = $res.Sessions; files = $res.Files; skipped = @($res.Skipped) })
}

$script:ArsRoutes['GET /api/imports'] = {
    param($Client, $Req, $Body)
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; folder = $script:ArsImportsDir; files = (Get-ArsImportList) })
}

$script:ArsRoutes['POST /api/import'] = {
    param($Client, $Req, $Body)
    $name = [string]$Body.name
    if ($name -notmatch '^[A-Za-z0-9_.()+ -]{1,120}\.zip$' -or $name -match '\.\.') { Send-ArsError $Client 400 'Nombre de archivo no válido.' 'bad-name'; return }
    $path = Join-Path $script:ArsImportsDir $name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { Send-ArsError $Client 404 'No está en la carpeta de importación.' 'not-found'; return }
    if (-not (Test-ArsConfirmed $Body)) { Send-ArsError $Client 409 'Confirma la importación.' 'confirm-required'; return }
    $res = Import-ArsArchive $path
    if (-not $res.Ok) {
        Write-ArsAudit ([ordered]@{ event = 'data.import-rejected'; file = $name; reason = $res.Error })
        Send-ArsError $Client 400 $res.Error $res.Code
        return
    }
    # El ZIP importado se archiva para no volver a ofrecerlo.
    $doneDir = Join-Path $script:ArsImportsDir 'importados'
    if (-not (Test-Path -LiteralPath $doneDir)) { New-Item -ItemType Directory -Path $doneDir -Force | Out-Null }
    $dest = Join-Path $doneDir $name
    if (Test-Path -LiteralPath $dest) { $dest = Join-Path $doneDir ([IO.Path]::GetFileNameWithoutExtension($name) + '_' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.zip') }
    try { Move-Item -LiteralPath $path -Destination $dest } catch { Write-ArsLog 'WARN' "No se pudo mover $name a importados: $($_.Exception.Message)" }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; equipoId = $res.EquipoId; imported = @($res.Imported); skipped = @($res.Skipped); from = $res.From })
}

$script:ArsRoutes['POST /api/data/open-folder'] = {
    param($Client, $Req, $Body)
    $which = [string]$Body.which
    $dir = $(switch ($which) { 'exports' { $script:ArsExportsDir } 'imports' { $script:ArsImportsDir } default { $null } })
    if (-not $dir) { Send-ArsError $Client 400 'Carpeta no válida.' 'bad-folder'; return }
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"' + $dir + '"')
    Write-ArsAudit ([ordered]@{ event = 'data.open-folder'; which = $which })
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true })
}

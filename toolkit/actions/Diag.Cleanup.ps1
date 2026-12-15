# ARSNET - Safe Cleanup (Fase 4): análisis por categoría (solo lectura) y limpieza de las categorías elegidas.
#
# Reglas de seguridad:
#  - Solo se borran archivos con más de 24 h (fecha de creación y de modificación anteriores al corte).
#  - No se siguen junctions ni symlinks (reparse points): nunca se sale de la carpeta de la categoría.
#  - Los archivos en uso o sin permiso se omiten y se cuentan; los de solo lectura no se tocan.
#  - Nunca se toca la carpeta de ARSNET ni la de sus datos (aunque estén dentro de %TEMP%).
#  - Descargas, Escritorio y Documentos son solo informativos. La caché de Windows Update solo vía Disk Cleanup.
#  - Las carpetas del sistema (Windows\Temp, Delivery Optimization, WER del sistema) requieren administrador.

$script:ArsCleanupMinAgeHours = 24
$script:ArsCleanupMaxFiles = 200000
$script:ArsCleanupTimeoutSec = 90
$script:ArsCleanupIds = @('user_temp', 'win_temp', 'recycle', 'do_cache', 'wer', 'thumbs')

# Identificador corto y estable de un archivo (para excluirlo desde la interfaz sin enviar rutas).
function Get-ArsCleanupKey([string]$Path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $h = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Path.ToLowerInvariant())) } finally { $sha.Dispose() }
    return (-join ($h[0..7] | ForEach-Object { $_.ToString('x2') }))
}

function Test-ArsUnderAny([string]$Path, [string[]]$Prefixes) {
    $p = $Path.TrimEnd('\') + '\'
    foreach ($x in $Prefixes) { if ($x -and $p.StartsWith($x, [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    return $false
}

function Get-ArsCleanupProtectedPaths {
    $out = New-Object System.Collections.ArrayList
    foreach ($p in @($script:ArsDataDir, $script:ArsRoot)) {
        if ($p) { try { [void]$out.Add([IO.Path]::GetFullPath($p).TrimEnd('\') + '\') } catch { } }
    }
    return , $out
}

# Categorías limpiables. Cada raíz: path, admin (requiere administrador), filter (comodín de nombre), recurse.
function Get-ArsCleanupCategories {
    $la = [Environment]::GetFolderPath('LocalApplicationData')
    $pd = [Environment]::GetFolderPath('CommonApplicationData')
    $win = $env:SystemRoot
    $sid = $null
    try { $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value } catch { }
    $bins = New-Object System.Collections.ArrayList
    $drives = @()
    try { $drives = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop | ForEach-Object { [string]$_.DeviceID }) } catch { $drives = @($env:SystemDrive) }
    if ($sid) { foreach ($d in $drives) { [void]$bins.Add(@{ path = ('{0}\$Recycle.Bin\{1}' -f $d, $sid); admin = $false; filter = '$I*'; recurse = $false }) } }
    return @(
        [ordered]@{ id = 'user_temp'; title = 'Temporales del usuario'; kind = 'files'
            roots = @(@{ path = [IO.Path]::GetTempPath(); admin = $false; filter = '*'; recurse = $true })
            note = 'Archivos temporales de programas e instaladores (%TEMP%). Los que usa un programa abierto se omiten.' }
        [ordered]@{ id = 'win_temp'; title = 'Temporales de Windows'; kind = 'files'
            roots = @(@{ path = (Join-Path $win 'Temp'); admin = $true; filter = '*'; recurse = $true })
            note = 'C:\Windows\Temp: temporales de servicios e instaladores. Requiere administrador.' }
        [ordered]@{ id = 'recycle'; title = 'Papelera de reciclaje'; kind = 'recycle'; roots = @($bins)
            note = 'Solo los elementos que se enviaron a la Papelera hace más de 24 h (del usuario actual, todas las unidades fijas). Confirma con el cliente antes de vaciarla.' }
        [ordered]@{ id = 'do_cache'; title = 'Caché de Delivery Optimization'; kind = 'do'
            roots = @(@{ path = (Join-Path $win 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'); admin = $true; filter = '*'; recurse = $true })
            note = 'Copias de actualizaciones que Windows comparte con otros equipos. Se vacía con el cmdlet oficial Delete-DeliveryOptimizationCache (Windows gestiona esos archivos, por eso no aplica el filtro de 24 h). Requiere administrador.' }
        [ordered]@{ id = 'wer'; title = 'Informes de errores (WER)'; kind = 'files'
            roots = @(
                @{ path = (Join-Path $la 'Microsoft\Windows\WER\ReportArchive'); admin = $false; filter = '*'; recurse = $true }
                @{ path = (Join-Path $la 'Microsoft\Windows\WER\ReportQueue'); admin = $false; filter = '*'; recurse = $true }
                @{ path = (Join-Path $pd 'Microsoft\Windows\WER\ReportArchive'); admin = $true; filter = '*'; recurse = $true }
                @{ path = (Join-Path $pd 'Microsoft\Windows\WER\ReportQueue'); admin = $true; filter = '*'; recurse = $true }
                @{ path = (Join-Path $pd 'Microsoft\Windows\WER\Temp'); admin = $true; filter = '*'; recurse = $true })
            note = 'Informes de cierres de aplicaciones ya enviados o en cola. Si investigas cierres inesperados, ejecuta antes el Event Log Analyzer. Las carpetas de sistema requieren administrador.' }
        [ordered]@{ id = 'thumbs'; title = 'Caché de miniaturas'; kind = 'files'
            roots = @(@{ path = (Join-Path $la 'Microsoft\Windows\Explorer'); admin = $false; filter = 'thumbcache_*.db'; recurse = $false })
            note = 'Windows la regenera al abrir carpetas con imágenes. Explorer bloquea los archivos que está usando: es normal que se omitan.' }
    )
}

# Recorre una carpeta sin seguir reparse points. Devuelve @{ Files; Dirs; Denied; Missing; Truncated }.
function Get-ArsCleanupFiles([string]$Root, [string]$Filter = '*', [bool]$Recurse = $true, [string[]]$Exclude = @(), [int]$Max = 0, [int]$TimeoutSec = 0) {
    if ($Max -le 0) { $Max = $script:ArsCleanupMaxFiles }
    if ($TimeoutSec -le 0) { $TimeoutSec = $script:ArsCleanupTimeoutSec }
    $files = New-Object System.Collections.Generic.List[System.IO.FileInfo]
    $dirs = New-Object System.Collections.Generic.List[System.IO.DirectoryInfo]
    $res = @{ Files = $files; Dirs = $dirs; Denied = 0; Missing = $false; Truncated = $false }
    if (-not $Root -or -not [IO.Directory]::Exists($Root)) { $res.Missing = $true; return $res }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $stack = New-Object System.Collections.Stack
    $stack.Push((New-Object IO.DirectoryInfo $Root))
    while ($stack.Count -gt 0) {
        $d = $stack.Pop()
        $items = $null
        try { $items = $d.GetFileSystemInfos() } catch { $res.Denied++; continue }
        foreach ($i in $items) {
            if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($i -is [IO.DirectoryInfo]) {
                if ($Recurse -and -not (Test-ArsUnderAny $i.FullName $Exclude)) { $stack.Push($i); $dirs.Add($i) }
            } elseif ($i.Name -like $Filter) {
                if (Test-ArsUnderAny $i.FullName $Exclude) { continue }
                $files.Add($i)
                if ($files.Count -ge $Max) { $res.Truncated = $true; break }
            }
        }
        if ($res.Truncated) { break }
        if ($sw.Elapsed.TotalSeconds -gt $TimeoutSec) { $res.Truncated = $true; break }
    }
    return $res
}

function Test-ArsCleanupEligible([IO.FileSystemInfo]$Item, [datetime]$Cutoff) {
    return ($Item.CreationTime -lt $Cutoff -and $Item.LastWriteTime -lt $Cutoff)
}

# ------------------------------------------------------------ Papelera ($I = metadatos, $R = contenido)

function Read-ArsRecycleInfo([string]$Path) {
    try { $b = [IO.File]::ReadAllBytes($Path) } catch { return $null }
    if ($b.Length -lt 24) { return $null }
    $ver = [BitConverter]::ToInt64($b, 0)
    if ($ver -ne 1 -and $ver -ne 2) { return $null }
    $deleted = $null
    try { $deleted = [DateTime]::FromFileTime([BitConverter]::ToInt64($b, 16)) } catch { return $null }
    $name = ''
    if ($ver -eq 2 -and $b.Length -ge 28) {
        $len = [BitConverter]::ToInt32($b, 24)
        $count = [Math]::Max(0, [Math]::Min($len * 2, $b.Length - 28))
        $name = [Text.Encoding]::Unicode.GetString($b, 28, $count).TrimEnd([char]0)
    } elseif ($ver -eq 1) {
        $name = ([Text.Encoding]::Unicode.GetString($b, 24, [Math]::Min(520, $b.Length - 24)) -split [char]0)[0]
    }
    return @{ version = $ver; size = [BitConverter]::ToInt64($b, 8); deleted = $deleted; name = $name }
}

function Get-ArsRecycleItems($Roots) {
    $items = New-Object System.Collections.ArrayList
    $denied = 0
    foreach ($root in @($Roots)) {
        if (-not [IO.Directory]::Exists($root.path)) { continue }
        $infos = $null
        try { $infos = (New-Object IO.DirectoryInfo $root.path).GetFiles('$I*') } catch { $denied++; continue }
        foreach ($i in $infos) {
            $meta = Read-ArsRecycleInfo $i.FullName
            if (-not $meta) { continue }
            $rPath = Join-Path $root.path ('$R' + $i.Name.Substring(2))
            [void]$items.Add([ordered]@{ key = (Get-ArsCleanupKey $rPath); path = $rPath; infoPath = $i.FullName; name = $meta.name; size = [int64]$meta.size; deleted = $meta.deleted })
        }
    }
    return @{ Items = $items; Denied = $denied }
}

# Borra una carpeta sin seguir reparse points: un junction o symlink se elimina como enlace, nunca su destino.
function Remove-ArsTreeSafe([string]$Dir) {
    $res = @{ Files = 0; Bytes = [int64]0; Failed = 0 }
    $di = New-Object IO.DirectoryInfo $Dir
    if (-not $di.Exists) { return $res }
    if ($di.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        try { [IO.Directory]::Delete($di.FullName, $false) } catch { $res.Failed++ }
        return $res
    }
    $children = @()
    try { $children = @($di.GetFileSystemInfos()) } catch { $res.Failed++; return $res }
    foreach ($i in $children) {
        if ($i -is [IO.DirectoryInfo]) {
            $sub = Remove-ArsTreeSafe $i.FullName
            $res.Files += $sub.Files; $res.Bytes += $sub.Bytes; $res.Failed += $sub.Failed
        } else {
            try {
                $len = [int64]$i.Length
                if ($i.Attributes -band [IO.FileAttributes]::ReadOnly) { $i.Attributes = $i.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly) }
                $i.Delete(); $res.Files++; $res.Bytes += $len
            } catch { $res.Failed++ }
        }
    }
    try { [IO.Directory]::Delete($di.FullName, $false) } catch { $res.Failed++ }
    return $res
}

# ------------------------------------------------------------ Análisis

function New-ArsCleanupTop($List, [int]$Top) {
    $out = New-Object System.Collections.ArrayList
    foreach ($x in @($List | Sort-Object { [int64]$_.size } -Descending | Select-Object -First $Top)) { [void]$out.Add($x) }
    return , $out
}

function Get-ArsCleanupScan($Category, [datetime]$Cutoff, [bool]$IsAdmin, [string[]]$Protect, [int]$Top = 15) {
    $s = [ordered]@{
        id = $Category.id; title = $Category.title; kind = $Category.kind; note = $Category.note
        roots = New-Object System.Collections.ArrayList
        files = 0; bytes = [int64]0; eligibleFiles = 0; eligibleBytes = [int64]0
        requiresAdmin = $false; skippedAdmin = $false; truncated = $false; denied = 0
        top = $null
    }
    $cands = New-Object System.Collections.ArrayList
    if ($Category.kind -eq 'recycle') {
        $rb = Get-ArsRecycleItems $Category.roots
        foreach ($root in @($Category.roots)) { [void]$s.roots.Add([ordered]@{ path = $root.path; admin = $false; exists = [IO.Directory]::Exists($root.path); scanned = $true }) }
        $s.denied = $rb.Denied
        foreach ($it in $rb.Items) {
            $s.files++; $s.bytes += $it.size
            if ($it.deleted -lt $Cutoff) {
                $s.eligibleFiles++; $s.eligibleBytes += $it.size
                [void]$cands.Add([ordered]@{ key = $it.key; path = $it.name; size = $it.size; date = (ConvertTo-ArsIso $it.deleted) })
            }
        }
    } else {
        foreach ($root in @($Category.roots)) {
            $info = [ordered]@{ path = $root.path; admin = [bool]$root.admin; exists = [IO.Directory]::Exists($root.path); scanned = $false }
            [void]$s.roots.Add($info)
            if ($root.admin) { $s.requiresAdmin = $true }
            if (-not $info.exists) { continue }
            if ($root.admin -and -not $IsAdmin) { $s.skippedAdmin = $true; continue }
            $w = Get-ArsCleanupFiles $root.path $root.filter ([bool]$root.recurse) $Protect
            $info.scanned = $true
            $s.denied += $w.Denied
            if ($w.Truncated) { $s.truncated = $true }
            foreach ($f in $w.Files) {
                $len = [int64]$f.Length
                $s.files++; $s.bytes += $len
                if (Test-ArsCleanupEligible $f $Cutoff) {
                    $s.eligibleFiles++; $s.eligibleBytes += $len
                    [void]$cands.Add([ordered]@{ key = (Get-ArsCleanupKey $f.FullName); path = $f.FullName; size = $len; date = (ConvertTo-ArsIso $f.LastWriteTime) })
                }
            }
        }
    }
    $s.top = New-ArsCleanupTop $cands $Top
    return $s
}

# Carpeta solo informativa: tamaño, número de archivos y los más grandes.
function Get-ArsFolderSummary([string]$Path, [int]$Top = 0, [int]$TimeoutSec = 30) {
    $o = [ordered]@{ path = $Path; exists = $false; files = 0; bytes = [int64]0; truncated = $false; top = @() }
    if (-not $Path -or -not [IO.Directory]::Exists($Path)) { return $o }
    $o.exists = $true
    $w = Get-ArsCleanupFiles $Path '*' $true @() 150000 $TimeoutSec
    $o.truncated = $w.Truncated
    $list = New-Object System.Collections.ArrayList
    foreach ($f in $w.Files) {
        $o.files++; $o.bytes += [int64]$f.Length
        if ($Top -gt 0) { [void]$list.Add([ordered]@{ path = $f.FullName; size = [int64]$f.Length; date = (ConvertTo-ArsIso $f.LastWriteTime) }) }
    }
    if ($Top -gt 0) { $o.top = New-ArsCleanupTop $list $Top }
    return $o
}

function Get-ArsDownloadsPath {
    try {
        $v = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders' -Name '{374DE290-123F-4565-9164-39C4925E467B}' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'
        if ($v) { return [string]$v }
    } catch { }
    return (Join-Path $env:USERPROFILE 'Downloads')
}

function Get-ArsSystemDriveSpace {
    try {
        $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'" -ErrorAction Stop
        return [ordered]@{ drive = $env:SystemDrive; freeBytes = [int64]$d.FreeSpace; sizeBytes = [int64]$d.Size; freePct = [Math]::Round(100.0 * $d.FreeSpace / [Math]::Max(1, $d.Size), 1) }
    } catch { return $null }
}

function Invoke-DiagCleanupScan($Params, $JobDir) {
    $isAdmin = [bool]$script:ArsIsAdmin
    $cutoff = (Get-Date).AddHours(-$script:ArsCleanupMinAgeHours)
    $protect = Get-ArsCleanupProtectedPaths
    $r = New-ArsResult
    $cats = New-Object System.Collections.ArrayList
    $total = [int64]0; $withData = 0; $adminSkipped = @()
    foreach ($c in (Get-ArsCleanupCategories)) {
        Write-ArsProgress "Analizando: $($c.title)…"
        $s = Get-ArsCleanupScan $c $cutoff $isAdmin $protect
        [void]$cats.Add($s)
        $total += $s.eligibleBytes
        $where = (@($s.roots | Where-Object { $_.exists } | ForEach-Object { $_.path }) | Select-Object -First 2) -join ' · '
        if ($s.eligibleFiles -gt 0) {
            $withData++
            Add-ArsFinding $r 'INFO' "$($s.title): $(Format-ArsSize $s.eligibleBytes) recuperables" $s.note "$($s.eligibleFiles) elemento(s) de más de 24 h · $where"
        }
        if ($s.skippedAdmin) {
            $adminSkipped += $s.title
            $full = @($s.roots | Where-Object { $_.exists -and -not $_.admin }).Count -eq 0
            if ($full) { Add-ArsFinding $r 'REQUIRES_ADMIN' "$($s.title): requiere administrador" 'Ejecuta ARSNET como administrador para analizar y limpiar esta categoría.' $where }
        }
    }

    Write-ArsProgress 'Revisando carpetas del usuario (solo informativo)…'
    $info = New-Object System.Collections.ArrayList
    $dl = Get-ArsFolderSummary (Get-ArsDownloadsPath) 10
    [void]$info.Add([ordered]@{ id = 'downloads'; title = 'Descargas'; summary = $dl; note = 'Revisa con el cliente: instaladores y archivos antiguos que ya no necesita. ARSNET no los borra.' })
    [void]$info.Add([ordered]@{ id = 'desktop'; title = 'Escritorio'; summary = (Get-ArsFolderSummary ([Environment]::GetFolderPath('Desktop'))); note = 'Archivos del cliente: solo informativo.' })
    [void]$info.Add([ordered]@{ id = 'documents'; title = 'Documentos'; summary = (Get-ArsFolderSummary ([Environment]::GetFolderPath('MyDocuments'))); note = 'Archivos del cliente: solo informativo. Con OneDrive, el tamaño incluye archivos que pueden estar solo en la nube.' })
    $wu = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
    $wuSum = $(if ($isAdmin) { Get-ArsFolderSummary $wu } else { [ordered]@{ path = $wu; exists = [IO.Directory]::Exists($wu); files = $null; bytes = $null; truncated = $false; top = @() } })
    [void]$info.Add([ordered]@{ id = 'wu_cache'; title = 'Caché de Windows Update'; summary = $wuSum; note = 'Solo se limpia con Disk Cleanup (Windows Update Cleanup / Temporary files), que sabe qué archivos siguen en uso.' + $(if (-not $isAdmin) { ' Tamaño: requiere administrador.' } else { '' }) })
    $old = Join-Path $env:SystemDrive 'Windows.old'
    if ([IO.Directory]::Exists($old)) {
        [void]$info.Add([ordered]@{ id = 'windows_old'; title = 'Windows.old'; summary = [ordered]@{ path = $old; exists = $true; files = $null; bytes = $null; truncated = $false; top = @() }; note = 'Instalación anterior de Windows: permite volver atrás durante unos días. Se elimina con Disk Cleanup (Previous Windows installation(s)).' })
    }

    $space = Get-ArsSystemDriveSpace
    if ($space) {
        $ev = "$($space.drive) $(Format-ArsSize $space.freeBytes) libres ($($space.freePct) %)"
        if ($space.freePct -lt 15) { Add-ArsFinding $r 'WARNING' 'Poco espacio libre en el disco del sistema' 'Además de esta limpieza, revisa Descargas, programas sin uso (Installed apps) y Disk Cleanup.' "$ev · umbral < 15 %" }
        else { Add-ArsFinding $r 'INFO' 'Espacio libre del disco del sistema' '' $ev }
    }

    $rows = foreach ($s in $cats) {
        $where = (@($s.roots | Where-Object { $_.exists } | ForEach-Object { $_.path }) | Select-Object -First 2) -join ' · '
        $st = $(if ($s.skippedAdmin -and $s.eligibleFiles -eq 0) { 'REQUIRES_ADMIN' } elseif ($s.eligibleFiles -gt 0) { 'INFO' } else { 'PASS' })
        , @($s.title, $where, $s.files, (Format-ArsSize $s.bytes), "$(Format-ArsSize $s.eligibleBytes) ($($s.eligibleFiles))", $st)
    }
    Add-ArsTable $r 'Categorías (se borran solo los elementos de más de 24 h)' @('Categoría', 'Ubicación', 'Archivos', 'Tamaño total', 'Recuperable', 'Estado') $rows
    $rows = foreach ($i in $info) {
        $sum = $i.summary
        , @($i.title, $sum.path, $(if ($null -ne $sum.files) { $sum.files } else { '—' }), $(if ($null -ne $sum.bytes) { Format-ArsSize $sum.bytes } elseif ($sum.exists) { 'presente' } else { 'no existe' }), $i.note)
    }
    Add-ArsTable $r 'Solo informativo (ARSNET no lo borra)' @('Carpeta', 'Ubicación', 'Archivos', 'Tamaño', 'Nota') $rows
    if (@($dl.top).Count) {
        $topRows = New-Object System.Collections.ArrayList
        foreach ($t in @($dl.top)) { [void]$topRows.Add(@($t.path, (Format-ArsSize $t.size), $t.date)) }
        Add-ArsTable $r 'Descargas: archivos más grandes' @('Archivo', 'Tamaño', 'Modificado') $topRows
    }

    $r.status = $(if (@($r.findings | Where-Object { $_.status -eq 'WARNING' }).Count) { 'WARNING' } elseif ($withData) { 'INFO' } else { 'PASS' })
    $r.summary = $(if ($withData) { "Recuperable ahora: $(Format-ArsSize $total) en $withData categoría(s)" } else { 'No hay archivos temporales antiguos que limpiar' }) + $(if ($adminSkipped.Count) { " · $($adminSkipped.Count) categoría(s) requieren administrador" } else { '' })
    if (-not $withData) { Add-ArsFinding $r 'PASS' 'Sin temporales antiguos en las categorías analizadas' '' '' }
    $r.metrics.categories = $cats
    $r.metrics.informative = $info
    $r.metrics.eligibleBytes = $total
    $r.metrics.systemDrive = $space
    $r.metrics.isAdmin = $isAdmin
    $r.metrics.minAgeHours = $script:ArsCleanupMinAgeHours
    $r.metrics.hints = [ordered]@{ cleanup = [ordered]@{ status = $(if ($total -ge 5GB) { 'WARNING' } elseif ($withData) { 'INFO' } else { 'PASS' }); text = "Recuperables $(Format-ArsSize $total) (archivos de más de 24 h)" } }
    return $r
}

# ------------------------------------------------------------ Limpieza

function New-ArsCleanupStat($Category) {
    return [ordered]@{ id = $Category.id; title = $Category.title; deletedFiles = 0; deletedBytes = [int64]0; inUse = 0; denied = 0; excluded = 0; readOnly = 0; dirsRemoved = 0; skippedAdmin = @(); method = 'files' }
}

function Add-ArsCleanupLog($Log, [string]$Category, [string]$Path, $Bytes, [string]$Result) {
    if ($null -eq $Log -or $Log.Count -ge 100000) { return }
    $Log.Add(('{0};"{1}";{2};{3}' -f $Category, ($Path -replace '"', "'"), $Bytes, $Result))
}

function Invoke-ArsCleanupFiles($Category, [datetime]$Cutoff, [bool]$IsAdmin, $ExcludeKeys, [string[]]$Protect, $Log) {
    $st = New-ArsCleanupStat $Category
    foreach ($root in @($Category.roots)) {
        if (-not [IO.Directory]::Exists($root.path)) { continue }
        if ($root.admin -and -not $IsAdmin) { $st.skippedAdmin += $root.path; continue }
        $w = Get-ArsCleanupFiles $root.path $root.filter ([bool]$root.recurse) $Protect
        foreach ($f in $w.Files) {
            if (-not (Test-ArsCleanupEligible $f $Cutoff)) { continue }
            $len = [int64]$f.Length
            if ($ExcludeKeys -and $ExcludeKeys.Contains((Get-ArsCleanupKey $f.FullName))) { $st.excluded++; Add-ArsCleanupLog $Log $Category.id $f.FullName $len 'excluido'; continue }
            if ($f.Attributes -band [IO.FileAttributes]::ReadOnly) { $st.readOnly++; Add-ArsCleanupLog $Log $Category.id $f.FullName $len 'solo-lectura'; continue }
            try {
                [IO.File]::Delete($f.FullName)
                $st.deletedFiles++; $st.deletedBytes += $len
                Add-ArsCleanupLog $Log $Category.id $f.FullName $len 'borrado'
            } catch [System.IO.IOException] {
                $st.inUse++; Add-ArsCleanupLog $Log $Category.id $f.FullName $len 'en-uso'
            } catch {
                $st.denied++; Add-ArsCleanupLog $Log $Category.id $f.FullName $len 'sin-permiso'
            }
        }
        # Carpetas que quedaron vacías (las más profundas primero), solo si se crearon antes del corte.
        foreach ($d in @($w.Dirs | Sort-Object { $_.FullName.Length } -Descending)) {
            try {
                $d.Refresh()
                if (-not $d.Exists -or $d.CreationTime -ge $Cutoff) { continue }
                if ([IO.Directory]::EnumerateFileSystemEntries($d.FullName).GetEnumerator().MoveNext()) { continue }
                [IO.Directory]::Delete($d.FullName, $false)
                $st.dirsRemoved++
            } catch { }
        }
    }
    return $st
}

function Invoke-ArsCleanupRecycle($Category, [datetime]$Cutoff, $ExcludeKeys, $Log) {
    $st = New-ArsCleanupStat $Category
    $st.method = 'recycle'
    $rb = Get-ArsRecycleItems $Category.roots
    $st.denied += $rb.Denied
    foreach ($it in $rb.Items) {
        if ($it.deleted -ge $Cutoff) { continue }
        if ($ExcludeKeys -and $ExcludeKeys.Contains($it.key)) { $st.excluded++; Add-ArsCleanupLog $Log $Category.id $it.name $it.size 'excluido'; continue }
        $ok = $true
        if ([IO.Directory]::Exists($it.path)) {
            $t = Remove-ArsTreeSafe $it.path
            if ($t.Failed -gt 0) { $ok = $false; $st.inUse++ }
        } elseif ([IO.File]::Exists($it.path)) {
            try { [IO.File]::Delete($it.path) } catch [System.IO.IOException] { $ok = $false; $st.inUse++ } catch { $ok = $false; $st.denied++ }
        }
        if ($ok) {
            try { [IO.File]::Delete($it.infoPath) } catch { }
            $st.deletedFiles++; $st.deletedBytes += $it.size
            Add-ArsCleanupLog $Log $Category.id $it.name $it.size 'borrado'
        } else {
            Add-ArsCleanupLog $Log $Category.id $it.name $it.size 'no-borrado'
        }
    }
    return $st
}

function Invoke-ArsCleanupDo($Category, [datetime]$Cutoff, [bool]$IsAdmin, $ExcludeKeys, [string[]]$Protect, $Log) {
    if (-not $IsAdmin) { $st = New-ArsCleanupStat $Category; $st.skippedAdmin = @($Category.roots | ForEach-Object { $_.path }); return $st }
    if (-not (Get-Command 'Delete-DeliveryOptimizationCache' -ErrorAction SilentlyContinue)) {
        $st = Invoke-ArsCleanupFiles $Category $Cutoff $IsAdmin $ExcludeKeys $Protect $Log
        $st.method = 'files'
        return $st
    }
    $st = New-ArsCleanupStat $Category
    $st.method = 'Delete-DeliveryOptimizationCache'
    $root = $Category.roots[0].path
    $before = Get-ArsCleanupFiles $root '*' $true $Protect
    $bb = [int64]0; foreach ($f in $before.Files) { $bb += [int64]$f.Length }
    try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop | Out-Null } catch { $st.denied++; Add-ArsCleanupLog $Log $Category.id $root 0 ("error: " + $_.Exception.Message) }
    $after = Get-ArsCleanupFiles $root '*' $true $Protect
    $ab = [int64]0; foreach ($f in $after.Files) { $ab += [int64]$f.Length }
    $st.deletedFiles = [Math]::Max(0, $before.Files.Count - $after.Files.Count)
    $st.deletedBytes = [Math]::Max([int64]0, $bb - $ab)
    $st.inUse = $after.Files.Count
    Add-ArsCleanupLog $Log $Category.id $root $st.deletedBytes 'cmdlet'
    return $st
}

function Invoke-ArsCleanupCategory($Category, [datetime]$Cutoff, [bool]$IsAdmin, $ExcludeKeys, [string[]]$Protect, $Log) {
    switch ($Category.kind) {
        'recycle' { return (Invoke-ArsCleanupRecycle $Category $Cutoff $ExcludeKeys $Log) }
        'do' { return (Invoke-ArsCleanupDo $Category $Cutoff $IsAdmin $ExcludeKeys $Protect $Log) }
        default { return (Invoke-ArsCleanupFiles $Category $Cutoff $IsAdmin $ExcludeKeys $Protect $Log) }
    }
}

function Invoke-DiagCleanupRun($Params, $JobDir) {
    $isAdmin = [bool]$script:ArsIsAdmin
    $cutoff = (Get-Date).AddHours(-$script:ArsCleanupMinAgeHours)
    $protect = Get-ArsCleanupProtectedPaths
    $ids = @(([string]$Params.categories) -split ',' | Where-Object { $script:ArsCleanupIds -contains $_ } | Select-Object -Unique)
    $exclude = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($k in @(([string]$Params.exclude) -split ',')) { if ($k -match '^[0-9a-f]{16}$') { [void]$exclude.Add($k) } }
    $r = New-ArsResult
    if (-not $ids.Count) {
        $r.status = 'NOT_TESTED'; $r.summary = 'No se eligió ninguna categoría.'
        Add-ArsFinding $r 'INFO' 'Nada que limpiar' 'Elige al menos una categoría.' ''
        return $r
    }
    $log = New-Object System.Collections.Generic.List[string]
    $log.Add('categoria;ruta;bytes;resultado')
    $spaceBefore = Get-ArsSystemDriveSpace
    $stats = New-Object System.Collections.ArrayList
    $cats = @(Get-ArsCleanupCategories | Where-Object { $ids -contains $_.id })
    foreach ($c in $cats) {
        Write-ArsProgress "Limpiando: $($c.title)…"
        $st = Invoke-ArsCleanupCategory $c $cutoff $isAdmin $exclude $protect $log
        [void]$stats.Add($st)
        Write-ArsProgress "  $($st.deletedFiles) elemento(s), $(Format-ArsSize $st.deletedBytes) · en uso $($st.inUse) · sin permiso $($st.denied)"
    }
    $spaceAfter = Get-ArsSystemDriveSpace
    Write-ArsTextFile (Join-Path $JobDir 'cleanup-log.csv') (($log -join "`r`n") + "`r`n")
    if ($script:ArsJobInput -and $script:ArsJobInput.id) { Add-ArsFile $r 'Registro de la limpieza (CSV)' "jobs/$($script:ArsJobInput.id)/cleanup-log.csv" }

    $freed = [int64]0; $files = 0
    $audit = New-Object System.Collections.ArrayList
    $rows = New-Object System.Collections.ArrayList
    foreach ($st in $stats) {
        $freed += $st.deletedBytes; $files += $st.deletedFiles
        $ev = "omitidos: en uso $($st.inUse) · sin permiso $($st.denied) · solo lectura $($st.readOnly) · excluidos $($st.excluded)" + $(if ($st.method -ne 'files' -and $st.method -ne 'recycle') { " · método: $($st.method)" } else { '' })
        if (@($st.skippedAdmin).Count -and $st.deletedFiles -eq 0) {
            Add-ArsFinding $r 'REQUIRES_ADMIN' "$($st.title): no se limpió (requiere administrador)" 'No se ejecutó nada en esta categoría.' (@($st.skippedAdmin) -join ' · ')
        } else {
            Add-ArsFinding $r 'PASS' "$($st.title): $(Format-ArsSize $st.deletedBytes) liberados ($($st.deletedFiles) elemento(s))" $(if (@($st.skippedAdmin).Count) { 'Las carpetas de sistema de esta categoría requieren administrador y no se limpiaron.' } else { '' }) $ev
        }
        [void]$rows.Add(@($st.title, $st.deletedFiles, (Format-ArsSize $st.deletedBytes), $st.inUse, $st.denied, $st.excluded, $st.dirsRemoved))
        [void]$audit.Add([ordered]@{ category = $st.id; deletedFiles = $st.deletedFiles; deletedBytes = $st.deletedBytes; inUse = $st.inUse; denied = $st.denied; excluded = $st.excluded; skippedAdmin = @($st.skippedAdmin).Count; method = $st.method })
    }
    Add-ArsTable $r 'Resultado por categoría' @('Categoría', 'Borrados', 'Liberado', 'En uso', 'Sin permiso', 'Excluidos', 'Carpetas vacías') $rows
    $delta = $null
    if ($spaceBefore -and $spaceAfter) { $delta = $spaceAfter.freeBytes - $spaceBefore.freeBytes }
    $r.summary = "Liberados $(Format-ArsSize $freed) ($files elemento(s)) en $($stats.Count) categoría(s)" + $(if ($null -ne $delta) { " · espacio libre en $($spaceAfter.drive): $(if ($delta -ge 0) { '+' } else { '' })$(Format-ArsSize ([Math]::Abs($delta)))$(if ($delta -lt 0) { ' menos' } else { '' })" } else { '' })
    $r.metrics.perCategory = $stats
    $r.metrics.freedBytes = $freed
    $r.metrics.freedFiles = $files
    $r.metrics.freeDeltaBytes = $delta
    $r.metrics.audit = $audit
    $r.metrics.hints = [ordered]@{ cleanup = [ordered]@{ status = 'PASS'; text = "Liberados $(Format-ArsSize $freed) ($files elemento(s))" } }
    return $r
}

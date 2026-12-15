# ARSNET PC Maintenance Toolkit - funciones comunes (servidor y worker)
# Compatible con Windows PowerShell 5.1. Sin dependencias externas.

$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-ArsIsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($id)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Devuelve la ruta real de un ejecutable de System32, también desde un proceso de 32 bits.
function Get-ArsSystemExe([string]$Name) {
    $sysDir = Join-Path $env:SystemRoot 'System32'
    if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
        $sysDir = Join-Path $env:SystemRoot 'Sysnative'
    }
    return (Join-Path $sysDir $Name)
}

function ConvertTo-ArsJson($InputObject, [switch]$Compress) {
    if ($Compress) { return (ConvertTo-Json -InputObject $InputObject -Depth 12 -Compress) }
    return (ConvertTo-Json -InputObject $InputObject -Depth 12)
}

function Write-ArsTextFile([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom)
}

function Write-ArsJsonFile([string]$Path, $Object) {
    Write-ArsTextFile -Path $Path -Text (ConvertTo-ArsJson $Object)
}

function Read-ArsJsonFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $text = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    return ($text | ConvertFrom-Json)
}

function ConvertTo-ArsIso($Date) {
    if ($null -eq $Date) { return $null }
    if ($Date -is [datetime]) { return $Date.ToString('yyyy-MM-ddTHH:mm:sszzz') }
    return [string]$Date
}

function Get-ArsNowIso { return (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz') }

function Format-ArsGB($Bytes, [int]$Decimals = 1) {
    if ($null -eq $Bytes) { return $null }
    return [Math]::Round(([double]$Bytes / 1GB), $Decimals)
}

# Tamaño legible en español: 1,2 GB · 350 MB · 12 KB.
function Format-ArsSize($Bytes) {
    $es = [Globalization.CultureInfo]::GetCultureInfo('es-ES')
    $b = [double]$Bytes
    if ($b -ge 1GB) { return [string]::Format($es, '{0:N1} GB', $b / 1GB) }
    if ($b -ge 1MB) { return [string]::Format($es, '{0:N0} MB', $b / 1MB) }
    if ($b -ge 1KB) { return [string]::Format($es, '{0:N0} KB', $b / 1KB) }
    return "$([int64]$b) B"
}

# Fecha ISO (con zona) -> texto local dd/MM/yyyy HH:mm. Devuelve '—' si no hay fecha.
function Format-ArsDate($Iso, [string]$Format = 'dd/MM/yyyy HH:mm') {
    if (-not $Iso) { return '—' }
    try { return ([datetimeoffset]::Parse([string]$Iso, [Globalization.CultureInfo]::InvariantCulture)).LocalDateTime.ToString($Format) }
    catch { return [string]$Iso }
}

function ConvertTo-ArsDateTime($Iso) {
    if (-not $Iso) { return $null }
    try { return ([datetimeoffset]::Parse([string]$Iso, [Globalization.CultureInfo]::InvariantCulture)).LocalDateTime } catch { return $null }
}

# Texto recibido de la interfaz: sin caracteres de control, recortado y con longitud máxima.
function Get-ArsCleanText($Value, [int]$Max = 300, [switch]$SingleLine) {
    if ($null -eq $Value) { return '' }
    $t = [string]$Value
    if ($SingleLine) { $t = $t -replace '[\r\n\t]+', ' ' }
    $t = [regex]::Replace($t, '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '')
    $t = $t.Trim()
    if ($t.Length -gt $Max) { $t = $t.Substring(0, $Max).Trim() }
    return $t
}

# Asigna (o crea) una propiedad en un objeto leído de JSON (PSCustomObject) o en un diccionario.
function Set-ArsProp($Object, [string]$Name, $Value) {
    if ($Object -is [System.Collections.IDictionary]) { $Object[$Name] = $Value; return }
    $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

# Añade un elemento a una propiedad lista (tolera $null y arrays vacíos de ConvertFrom-Json).
function Add-ArsListItem($Object, [string]$Name, $Item) {
    $list = New-Object System.Collections.ArrayList
    foreach ($x in @($Object.$Name)) { if ($null -ne $x) { [void]$list.Add($x) } }
    [void]$list.Add($Item)
    Set-ArsProp $Object $Name $list
}

# Reinicio pendiente (Windows Update / Component Based Servicing). Lectura de registro, sin admin.
function Get-ArsPendingReboot {
    $reasons = New-Object System.Collections.ArrayList
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { [void]$reasons.Add('Component Based Servicing (actualizaciones de componentes)') }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { [void]$reasons.Add('Windows Update') }
    $pfro = $false
    try {
        $v = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations' -ErrorAction Stop
        if ($v.PendingFileRenameOperations) { $pfro = $true }
    } catch { }
    return [ordered]@{ pending = ($reasons.Count -gt 0); reasons = $reasons; pendingFileRename = $pfro }
}

# Eventos de Windows por FilterHashtable. Sin coincidencias devuelve @(): Get-WinEvent lanza en ese caso un error
# con texto localizado, así que se identifica por su FullyQualifiedErrorId (NoMatchingEventsFound/Providers/Logs).
function Get-ArsWinEvents([hashtable]$Filter, [int]$Max = 1000) {
    try { return @(Get-WinEvent -FilterHashtable $Filter -MaxEvents $Max -ErrorAction Stop) }
    catch {
        if ([string]$_.FullyQualifiedErrorId -like 'NoMatching*') { return @() }
        throw
    }
}

# Evento -> registro simple (independiente del idioma: proveedor, ID, nivel y datos estructurados).
function ConvertTo-ArsEventRecord($E, [switch]$WithData) {
    $props = @()
    try { $props = @($E.Properties | ForEach-Object { [string]$_.Value }) } catch { }
    $data = $null
    if ($WithData) {
        $data = @{}
        try {
            $x = [xml]$E.ToXml()
            foreach ($d in @($x.Event.EventData.Data)) { if ($d -is [System.Xml.XmlElement] -and $d.GetAttribute('Name')) { $data[$d.GetAttribute('Name')] = [string]$d.InnerText } }
        } catch { }
    }
    return [pscustomobject]@{ Time = $E.TimeCreated; Provider = [string]$E.ProviderName; Id = [int]$E.Id; Level = [int]$E.Level; Log = [string]$E.LogName; Props = $props; Data = $data; Source = $E }
}

# Ejecutable de un comando de inicio (Run keys, tareas, servicios): expande variables, respeta comillas y
# rutas con espacios sin comillas. Devuelve @{ Path; Args; Host } (Host = intérprete si el comando lo es).
function Get-ArsCommandPath([string]$Command) {
    $out = @{ Path = $null; Args = ''; Host = $null }
    if ([string]::IsNullOrWhiteSpace($Command)) { return $out }
    $c = [Environment]::ExpandEnvironmentVariables($Command.Trim())
    if ($c.StartsWith('"')) {
        $end = $c.IndexOf('"', 1)
        if ($end -gt 1) { $out.Path = $c.Substring(1, $end - 1); $out.Args = $c.Substring($end + 1).Trim() }
        else { $out.Path = $c.Trim('"') }
    } else {
        $m = [regex]::Match($c, '^(.+?\.(exe|com|bat|cmd|vbs|vbe|js|jse|wsf|ps1|lnk|scr|pif|msc|cpl|dll))(?=\s|,|$)', 'IgnoreCase')
        if ($m.Success) { $out.Path = $m.Groups[1].Value; $out.Args = $c.Substring($m.Length).Trim() }
        else {
            $parts = $c.Split(' ', 2)
            $out.Path = $parts[0]
            if ($parts.Count -gt 1) { $out.Args = $parts[1] }
        }
    }
    # Ruta sin carpeta (p. ej. "rundll32.exe x.dll,Entry"): se busca en System32 / Windows.
    if ($out.Path -and -not [IO.Path]::IsPathRooted($out.Path)) {
        foreach ($dir in @((Join-Path $env:SystemRoot 'System32'), $env:SystemRoot)) {
            $cand = Join-Path $dir $out.Path
            if (-not [IO.Path]::HasExtension($cand)) { $cand += '.exe' }
            if (Test-Path -LiteralPath $cand) { $out.Path = $cand; break }
        }
    }
    $leaf = ''
    if ($out.Path) { $leaf = [IO.Path]::GetFileName($out.Path).ToLowerInvariant() }
    if (@('rundll32.exe') -contains $leaf) {
        $out.Host = 'rundll32'
        $dm = [regex]::Match($out.Args, '^"?([^",]+\.(dll|cpl|ocx))"?', 'IgnoreCase')
        if ($dm.Success) {
            $dll = $dm.Groups[1].Value
            if (-not [IO.Path]::IsPathRooted($dll)) { $dll = Join-Path (Join-Path $env:SystemRoot 'System32') $dll }
            $out.Path = $dll
        }
    } elseif (@('wscript.exe', 'cscript.exe', 'mshta.exe', 'powershell.exe', 'pwsh.exe', 'cmd.exe') -contains $leaf) {
        $out.Host = $leaf -replace '\.exe$', ''
    }
    return $out
}

# Progreso de un diagnóstico (salida en vivo del job). Escribe directo en stdout: con Write-Output el texto se
# mezclaría con el valor que devuelve el handler.
function Write-ArsProgress([string]$Message) {
    try { [Console]::Out.WriteLine($Message); [Console]::Out.Flush() } catch { }
}

# Ejecuta un programa de System32 con argumentos fijos y devuelve @{ Exit; Output } (stdout + stderr).
# Usa Process en vez de "& exe 2>&1": en PowerShell 5.1 con ErrorActionPreference=Stop (worker), una línea en
# stderr lanzaría una excepción aunque el programa termine bien.
function Invoke-ArsNative([string]$Exe, [string[]]$Arguments, [int]$TimeoutSec = 120) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = (@($Arguments | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $ms = New-Object System.IO.MemoryStream
    $es = New-Object System.IO.MemoryStream
    $errTask = $p.StandardError.BaseStream.CopyToAsync($es)
    $p.StandardOutput.BaseStream.CopyTo($ms)
    if (-not $p.WaitForExit($TimeoutSec * 1000)) { try { $p.Kill() } catch { }; return @{ Exit = $null; Output = 'Tiempo de espera agotado.' } }
    try { [void]$errTask.Wait(5000) } catch { }
    $out = ConvertFrom-ArsOutputBytes $ms.ToArray()
    $err = ConvertFrom-ArsOutputBytes $es.ToArray()
    if ($err.Trim()) { $out = ($out.TrimEnd() + "`r`n" + $err).Trim() }
    return @{ Exit = $p.ExitCode; Output = $out }
}

# Decodifica la salida de un comando: UTF-16 (sfc), UTF-8 o la página de códigos OEM (chkdsk localizado).
function ConvertFrom-ArsOutputBytes([byte[]]$Bytes) {
    if ($null -eq $Bytes -or $Bytes.Length -eq 0) { return '' }
    $sample = [Math]::Min($Bytes.Length, 4000)
    $zeros = 0
    for ($i = 1; $i -lt $sample; $i += 2) { if ($Bytes[$i] -eq 0) { $zeros++ } }
    if ($sample -ge 4 -and $zeros -gt (($sample / 2) * 0.3)) {
        $start = 0
        if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) { $start = 2 }
        $text = [Text.Encoding]::Unicode.GetString($Bytes, $start, $Bytes.Length - $start)
        return $text.Replace([string][char]0, '')
    }
    $skip = 0
    while ($skip -lt $Bytes.Length -and $skip -lt 3 -and (($Bytes[$skip] -band 0xC0) -eq 0x80)) { $skip++ }
    try {
        $strict = New-Object System.Text.UTF8Encoding($false, $true)
        $text = $strict.GetString($Bytes, $skip, $Bytes.Length - $skip)
        return $text.TrimStart([char]0xFEFF)
    } catch {
        $oem = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
        return $oem.GetString($Bytes)
    }
}

# Lee los últimos bytes de un archivo que otro proceso puede estar escribiendo.
function Read-ArsFileTail([string]$Path, [int]$MaxBytes = 32768) {
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $fs = $null
    try {
        $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        $len = $fs.Length
        $count = [int][Math]::Min($len, [long]$MaxBytes)
        $offset = $len - $count
        if (($offset % 2) -ne 0) { $offset++; $count-- }
        if ($count -le 0) { return '' }
        [void]$fs.Seek($offset, [IO.SeekOrigin]::Begin)
        $buf = New-Object byte[] $count
        $read = 0
        while ($read -lt $count) {
            $n = $fs.Read($buf, $read, $count - $read)
            if ($n -le 0) { break }
            $read += $n
        }
        if ($read -lt $count) {
            $trimmed = New-Object byte[] $read
            [Array]::Copy($buf, $trimmed, $read)
            $buf = $trimmed
        }
        return (ConvertFrom-ArsOutputBytes $buf)
    } catch {
        return ''
    } finally {
        if ($fs) { $fs.Dispose() }
    }
}

# ---------------------------------------------------------------- Resultados estándar
# {status, summary, findings[], tables[], metrics{}, files[]}

function New-ArsResult([string]$Status = '', [string]$Summary = '') {
    return [ordered]@{
        status   = $Status
        summary  = $Summary
        findings = New-Object System.Collections.ArrayList
        tables   = New-Object System.Collections.ArrayList
        metrics  = [ordered]@{}
        files    = New-Object System.Collections.ArrayList
    }
}

function Add-ArsFinding($Result, [string]$Status, [string]$Title, [string]$Detail = '', [string]$Evidence = '') {
    [void]$Result.findings.Add([ordered]@{ status = $Status; title = $Title; detail = $Detail; evidence = $Evidence })
}

function Add-ArsTable($Result, [string]$Title, [string[]]$Columns, $Rows) {
    $list = New-Object System.Collections.ArrayList
    if ($null -ne $Rows) {
        foreach ($row in $Rows) {
            $cells = New-Object System.Collections.ArrayList
            foreach ($c in @($row)) {
                if ($null -eq $c) { [void]$cells.Add('') }
                elseif ($c -is [datetime]) { [void]$cells.Add((ConvertTo-ArsIso $c)) }
                elseif ($c -is [bool] -or $c -is [int] -or $c -is [long] -or $c -is [double] -or $c -is [decimal]) { [void]$cells.Add($c) }
                else { [void]$cells.Add([string]$c) }
            }
            [void]$list.Add($cells)
        }
    }
    [void]$Result.tables.Add([ordered]@{ title = $Title; columns = $Columns; rows = $list })
}

function Add-ArsFile($Result, [string]$Name, [string]$RelativePath) {
    [void]$Result.files.Add([ordered]@{ name = $Name; path = $RelativePath })
}

# Estado global a partir de los hallazgos, si la acción no lo fijó.
function Complete-ArsResult($Result) {
    if (-not $Result.status) {
        $statuses = @($Result.findings | ForEach-Object { $_.status })
        if ($statuses -contains 'FAIL' -or $statuses -contains 'ERROR') { $Result.status = 'FAIL' }
        elseif ($statuses -contains 'WARNING') { $Result.status = 'WARNING' }
        elseif ($statuses -contains 'PASS') { $Result.status = 'PASS' }
        elseif ($statuses -contains 'REQUIRES_ADMIN') { $Result.status = 'REQUIRES_ADMIN' }
        elseif ($statuses -contains 'NOT_AVAILABLE' -and $statuses.Count -eq @($statuses | Where-Object { $_ -eq 'NOT_AVAILABLE' }).Count) { $Result.status = 'NOT_AVAILABLE' }
        else { $Result.status = 'INFO' }
    }
    if (-not $Result.summary) {
        $c = @{}
        foreach ($f in $Result.findings) { $c[$f.status] = 1 + [int]$c[$f.status] }
        $parts = @()
        foreach ($k in @('FAIL', 'WARNING', 'PASS', 'REQUIRES_ADMIN', 'NOT_AVAILABLE', 'INFO')) { if ($c[$k]) { $parts += "$($c[$k]) $k" } }
        $Result.summary = ($parts -join ' · ')
    }
    return $Result
}

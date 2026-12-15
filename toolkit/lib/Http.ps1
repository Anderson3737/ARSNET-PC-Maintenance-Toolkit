# ARSNET - servidor HTTP mínimo sobre TcpListener ligado SOLO a 127.0.0.1 (loopback).
# No usa http.sys: el socket no es accesible desde la red, ni siquiera con el Firewall desactivado.

$script:ArsHttpReasons = @{
    200 = 'OK'; 204 = 'No Content'; 400 = 'Bad Request'; 403 = 'Forbidden'; 404 = 'Not Found'
    405 = 'Method Not Allowed'; 408 = 'Request Timeout'; 409 = 'Conflict'; 411 = 'Length Required'
    413 = 'Payload Too Large'; 415 = 'Unsupported Media Type'; 429 = 'Too Many Requests'
    431 = 'Request Header Fields Too Large'; 500 = 'Internal Server Error'; 503 = 'Service Unavailable'
}

$script:ArsCspApp = "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; connect-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
$script:ArsCspReport = "default-src 'none'; img-src 'self' data:; style-src 'unsafe-inline'; frame-ancestors 'self'; base-uri 'none'; form-action 'none'"

function Start-ArsListener([int]$PreferredPort, [int]$EndPort, [int]$RetryPreferredSeconds = 0) {
    $deadline = (Get-Date).AddSeconds($RetryPreferredSeconds)
    do {
        $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $PreferredPort)
        $l.ExclusiveAddressUse = $true
        try { $l.Start(); return @{ Listener = $l; Port = $PreferredPort } }
        catch { try { $l.Stop() } catch { } }
        if ((Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
    } while ((Get-Date) -lt $deadline)

    for ($p = $PreferredPort + 1; $p -le $EndPort; $p++) {
        $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $p)
        $l.ExclusiveAddressUse = $true
        try { $l.Start(); return @{ Listener = $l; Port = $p } }
        catch { try { $l.Stop() } catch { } }
    }
    return $null
}

function Read-ArsHttpRequest([System.Net.Sockets.TcpClient]$Client, [int]$MaxBody) {
    $stream = $Client.GetStream()
    $stream.ReadTimeout = 5000
    $buffer = New-Object byte[] 8192
    $ms = New-Object System.IO.MemoryStream
    $headerEnd = -1
    while ($headerEnd -lt 0) {
        $n = $stream.Read($buffer, 0, $buffer.Length)
        if ($n -le 0) { return $null }
        $ms.Write($buffer, 0, $n)
        if ($ms.Length -gt 32768) { return @{ Error = 431 } }
        $text = [Text.Encoding]::ASCII.GetString($ms.GetBuffer(), 0, [int]$ms.Length)
        $headerEnd = $text.IndexOf("`r`n`r`n")
    }
    $all = $ms.ToArray()
    $headerText = [Text.Encoding]::ASCII.GetString($all, 0, $headerEnd)
    $lines = $headerText -split "`r`n"
    $first = $lines[0] -split ' '
    if ($first.Count -ne 3 -or $first[2] -notmatch '^HTTP/1\.[01]$') { return @{ Error = 400 } }

    $req = @{
        Method  = $first[0].ToUpperInvariant()
        Target  = $first[1]
        Path    = '/'
        Query   = @{}
        Headers = @{}
        Body    = ''
    }
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $idx = $lines[$i].IndexOf(':')
        if ($idx -gt 0) { $req.Headers[$lines[$i].Substring(0, $idx).Trim()] = $lines[$i].Substring($idx + 1).Trim() }
    }

    $target = $first[1]
    $qs = ''
    $qi = $target.IndexOf('?')
    if ($qi -ge 0) { $qs = $target.Substring($qi + 1); $target = $target.Substring(0, $qi) }
    try { $req.Path = [Uri]::UnescapeDataString($target) } catch { return @{ Error = 400 } }
    foreach ($pair in ($qs -split '&')) {
        if (-not $pair) { continue }
        $kv = $pair -split '=', 2
        try {
            $k = [Uri]::UnescapeDataString($kv[0])
            $v = ''
            if ($kv.Count -gt 1) { $v = [Uri]::UnescapeDataString($kv[1].Replace('+', ' ')) }
            $req.Query[$k] = $v
        } catch { return @{ Error = 400 } }
    }

    if ($req.Headers.ContainsKey('Transfer-Encoding')) { return @{ Error = 411 } }
    $len = 0
    if ($req.Headers.ContainsKey('Content-Length')) {
        if (-not [int]::TryParse($req.Headers['Content-Length'], [ref]$len) -or $len -lt 0) { return @{ Error = 400 } }
    }
    if ($len -gt $MaxBody) { return @{ Error = 413 } }
    if ($len -gt 0) {
        $bodyStart = $headerEnd + 4
        $have = [Math]::Min($all.Length - $bodyStart, $len)
        $body = New-Object byte[] $len
        if ($have -gt 0) { [Array]::Copy($all, $bodyStart, $body, 0, $have) }
        $got = [Math]::Max($have, 0)
        while ($got -lt $len) {
            $n = $stream.Read($body, $got, $len - $got)
            if ($n -le 0) { break }
            $got += $n
        }
        if ($got -lt $len) { return @{ Error = 400 } }
        $req.Body = [Text.Encoding]::UTF8.GetString($body, 0, $got)
    }
    return $req
}

function Send-ArsHttpResponse {
    param(
        [System.Net.Sockets.TcpClient]$Client,
        [int]$Status,
        [string]$ContentType = 'text/plain; charset=utf-8',
        [byte[]]$Body = $null,
        [string]$Csp = $script:ArsCspApp,
        [hashtable]$ExtraHeaders = $null
    )
    if ($null -eq $Body) { $Body = New-Object byte[] 0 }
    $reason = $script:ArsHttpReasons[$Status]
    if (-not $reason) { $reason = 'Status' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("HTTP/1.1 $Status $reason`r`n")
    [void]$sb.Append("Content-Type: $ContentType`r`n")
    [void]$sb.Append("Content-Length: $($Body.Length)`r`n")
    [void]$sb.Append("Connection: close`r`n")
    [void]$sb.Append("Cache-Control: no-store`r`n")
    [void]$sb.Append("X-Content-Type-Options: nosniff`r`n")
    [void]$sb.Append("Referrer-Policy: no-referrer`r`n")
    [void]$sb.Append("Cross-Origin-Opener-Policy: same-origin`r`n")
    [void]$sb.Append("Cross-Origin-Resource-Policy: same-origin`r`n")
    if ($Csp -eq $script:ArsCspApp) { [void]$sb.Append("X-Frame-Options: DENY`r`n") }
    if ($Csp) { [void]$sb.Append("Content-Security-Policy: $Csp`r`n") }
    if ($ExtraHeaders) { foreach ($k in $ExtraHeaders.Keys) { [void]$sb.Append("${k}: $($ExtraHeaders[$k])`r`n") } }
    [void]$sb.Append("`r`n")
    $head = [Text.Encoding]::ASCII.GetBytes($sb.ToString())
    $stream = $Client.GetStream()
    $stream.WriteTimeout = 10000
    $stream.Write($head, 0, $head.Length)
    if ($Body.Length -gt 0) { $stream.Write($Body, 0, $Body.Length) }
    $stream.Flush()
}

function Send-ArsJson([System.Net.Sockets.TcpClient]$Client, [int]$Status, $Object) {
    $bytes = $script:Utf8NoBom.GetBytes((ConvertTo-ArsJson $Object -Compress))
    Send-ArsHttpResponse -Client $Client -Status $Status -ContentType 'application/json; charset=utf-8' -Body $bytes
}

function Send-ArsError([System.Net.Sockets.TcpClient]$Client, [int]$Status, [string]$Message, [string]$Code = '') {
    Send-ArsJson $Client $Status ([ordered]@{ ok = $false; error = $Message; code = $Code })
}

function Get-ArsMimeType([string]$Path) {
    switch ([IO.Path]::GetExtension($Path).ToLowerInvariant()) {
        '.html' { return 'text/html; charset=utf-8' }
        '.css'  { return 'text/css; charset=utf-8' }
        '.js'   { return 'application/javascript; charset=utf-8' }
        '.json' { return 'application/json; charset=utf-8' }
        '.svg'  { return 'image/svg+xml' }
        '.png'  { return 'image/png' }
        '.ico'  { return 'image/x-icon' }
        '.pdf'  { return 'application/pdf' }
        '.txt'  { return 'text/plain; charset=utf-8' }
        '.csv'  { return 'text/csv; charset=utf-8' }
        '.zip'  { return 'application/zip' }
        default { return 'application/octet-stream' }
    }
}

# Resuelve una ruta relativa dentro de una carpeta base, impidiendo salir de ella.
function Resolve-ArsSafePath([string]$BaseDir, [string]$Relative) {
    if (-not $Relative -or $Relative -notmatch '^[A-Za-z0-9_\-./ ]+$' -or $Relative -match '\.\.' -or $Relative.StartsWith('/')) { return $null }
    $base = [IO.Path]::GetFullPath($BaseDir).TrimEnd('\')
    $full = [IO.Path]::GetFullPath((Join-Path $base ($Relative -replace '/', '\')))
    if (-not $full.StartsWith($base + '\', [StringComparison]::OrdinalIgnoreCase)) { return $null }
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { return $null }
    return $full
}

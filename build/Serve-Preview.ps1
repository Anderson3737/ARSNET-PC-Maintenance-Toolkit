<#
  Servidor estático mínimo para previsualizar páginas de docs\ (por ejemplo la muestra de temas) en
  http://127.0.0.1:<Port>/. Solo desarrollo: solo GET, solo 127.0.0.1, sin listados y sin salir de la carpeta raíz.
  No forma parte del paquete de ARSNET.
#>
param(
    [int]$Port = 8899,
    [string]$Root = (Join-Path (Split-Path -Parent $PSScriptRoot) 'docs')
)

$ErrorActionPreference = 'Stop'
$rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\')
$mime = @{
    '.html' = 'text/html; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'
    '.json' = 'application/json; charset=utf-8'; '.svg' = 'image/svg+xml'; '.png' = 'image/png'; '.jpg' = 'image/jpeg'
    '.woff2' = 'font/woff2'; '.txt' = 'text/plain; charset=utf-8'
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
$listener.Start()
Write-Host "Previsualización: http://127.0.0.1:$Port/  (raíz: $rootFull)  Ctrl+C para salir"

try {
    while ($listener.IsListening) {
        $ctx = $listener.GetContext()
        $res = $ctx.Response
        try {
            $rel = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath).TrimStart('/')
            if ($rel -eq '') { $rel = 'index.html' }
            $full = [IO.Path]::GetFullPath((Join-Path $rootFull ($rel -replace '/', '\')))
            $ok = $ctx.Request.HttpMethod -eq 'GET' -and $rel -notmatch '\.\.' -and $full.StartsWith($rootFull + '\', [StringComparison]::OrdinalIgnoreCase) -and [IO.File]::Exists($full)
            if (-not $ok) {
                $res.StatusCode = 404
                $b = [Text.Encoding]::UTF8.GetBytes('404')
            } else {
                $ext = [IO.Path]::GetExtension($full).ToLowerInvariant()
                $res.ContentType = $(if ($mime.ContainsKey($ext)) { $mime[$ext] } else { 'application/octet-stream' })
                $res.Headers.Add('Cache-Control', 'no-store')
                $b = [IO.File]::ReadAllBytes($full)
            }
            $res.ContentLength64 = $b.Length
            $res.OutputStream.Write($b, 0, $b.Length)
        } catch {
            Write-Host "Error: $($_.Exception.Message)"
        } finally {
            $res.Close()
        }
    }
} finally {
    $listener.Stop()
}

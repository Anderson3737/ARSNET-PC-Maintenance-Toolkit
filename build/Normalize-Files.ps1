# Normaliza codificación y fin de línea de los archivos del toolkit:
#  - .ps1 / .psm1  -> UTF-8 con BOM (Windows PowerShell 5.1 lee como ANSI los archivos sin BOM)
#  - .bat / .cmd   -> CRLF y ASCII
param([string]$Path = (Split-Path -Parent $PSScriptRoot))

$utf8Bom = New-Object System.Text.UTF8Encoding($true)
$changed = 0
# Nota: -Include no funciona con -LiteralPath en Windows PowerShell 5.1; se filtra por extensión.
$all = @(Get-ChildItem -LiteralPath $Path -Recurse -File | Where-Object { $_.FullName -notmatch '\\(data|dist|stage)\\' })
$all | Where-Object { @('.ps1', '.psm1') -contains $_.Extension.ToLowerInvariant() } | ForEach-Object {
    $bytes = [IO.File]::ReadAllBytes($_.FullName)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $text = [IO.File]::ReadAllText($_.FullName, [Text.Encoding]::UTF8)
    $norm = ($text -replace "`r?`n", "`r`n")
    if (-not $hasBom -or $norm -ne $text) {
        [IO.File]::WriteAllText($_.FullName, $norm, $utf8Bom)
        $changed++
    }
}
$all | Where-Object { @('.bat', '.cmd') -contains $_.Extension.ToLowerInvariant() } | ForEach-Object {
    $text = [IO.File]::ReadAllText($_.FullName)
    if ($text -match '[^\x00-\x7F]') { Write-Warning "$($_.Name) contiene caracteres no ASCII" }
    $norm = ($text -replace "`r?`n", "`r`n")
    if ($norm -ne $text) { [IO.File]::WriteAllText($_.FullName, $norm, [Text.Encoding]::ASCII); $changed++ }
}
Write-Host "Normalize-Files: $changed archivo(s) actualizado(s)."

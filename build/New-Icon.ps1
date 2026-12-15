<#
.SYNOPSIS
    Genera toolkit\static\img\arsnet.ico (icono de los accesos directos del instalador) con el mismo dibujo que
    logo-mark.svg: hexágono grafito con borde cian → azul, "A" clara y punto magenta. Solo usa System.Drawing.
.PARAMETER Preview
    Ruta opcional de un PNG con todos los tamaños sobre fondo oscuro y claro, para revisarlo.
#>
param(
    [string]$Out = (Join-Path (Split-Path -Parent $PSScriptRoot) 'toolkit\static\img\arsnet.ico'),
    [string]$Preview = ''
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function ConvertTo-IconColor([string]$Hex) { return [System.Drawing.ColorTranslator]::FromHtml($Hex) }

function New-IconBitmap([int]$Size) {
    $bmp = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $g.Clear([System.Drawing.Color]::Transparent)
        # En tamaños pequeños los trazos se engrosan un poco y el dibujo se reduce para que el borde no se corte.
        $boost = 1.0; $fit = 1.0
        if ($Size -le 16) { $boost = 1.35; $fit = 0.95 } elseif ($Size -le 24) { $boost = 1.2; $fit = 0.96 } elseif ($Size -le 32) { $boost = 1.1; $fit = 0.98 }
        $k = $Size / 40.0 * $fit
        $off = ($Size - 40 * $k) / 2
        function Get-P([double]$X, [double]$Y) { return New-Object System.Drawing.PointF([single]($off + $X * $k), [single]($off + $Y * $k)) }

        $hex = [System.Drawing.PointF[]]@((Get-P 20 1.5), (Get-P 36.5 11), (Get-P 36.5 29), (Get-P 20 38.5), (Get-P 3.5 29), (Get-P 3.5 11))
        $fill = New-Object System.Drawing.SolidBrush (ConvertTo-IconColor '#161617')
        $g.FillPolygon($fill, $hex)
        $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush((Get-P 0 0), (Get-P 40 40), (ConvertTo-IconColor '#22d3ee'), (ConvertTo-IconColor '#3b82f6'))
        $edge = New-Object System.Drawing.Pen($grad, [single](2.8 * $k * $boost))
        $edge.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $g.DrawPolygon($edge, $hex)

        $ink = New-Object System.Drawing.Pen((ConvertTo-IconColor '#ececef'), [single](3 * $k * $boost))
        $ink.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $ink.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
        $ink.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $g.DrawLines($ink, [System.Drawing.PointF[]]@((Get-P 12.5 29), (Get-P 20 11.5), (Get-P 27.5 29)))
        $g.DrawLine($ink, (Get-P 15.6 22.3), (Get-P 24.4 22.3))

        $r = 2.4 * $k * [Math]::Sqrt($boost)
        $c = Get-P 20 11.5
        $dot = New-Object System.Drawing.SolidBrush (ConvertTo-IconColor '#ec4aa8')
        $g.FillEllipse($dot, [single]($c.X - $r), [single]($c.Y - $r), [single](2 * $r), [single](2 * $r))
        foreach ($o in @($fill, $grad, $edge, $ink, $dot)) { $o.Dispose() }
    } finally { $g.Dispose() }
    return $bmp
}

$sizes = @(16, 20, 24, 32, 40, 48, 64, 256)
$pngs = New-Object System.Collections.ArrayList
$bitmaps = @{}
foreach ($s in $sizes) {
    $bmp = New-IconBitmap $s
    $ms = New-Object IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    [void]$pngs.Add($ms.ToArray())
    $ms.Dispose()
    $bitmaps[$s] = $bmp
}

# ICO con imágenes PNG (Windows Vista y posteriores): ICONDIR + ICONDIRENTRY por tamaño + datos.
$icoStream = New-Object IO.MemoryStream
$bw = New-Object IO.BinaryWriter($icoStream)
$bw.Write([UInt16]0); $bw.Write([UInt16]1); $bw.Write([UInt16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]
    $dim = if ($s -ge 256) { 0 } else { $s }
    $bw.Write([byte]$dim); $bw.Write([byte]$dim); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([UInt16]1); $bw.Write([UInt16]32)
    $bw.Write([UInt32]$pngs[$i].Length); $bw.Write([UInt32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $bw.Write([byte[]]$p) }
$bw.Flush()
[IO.File]::WriteAllBytes($Out, $icoStream.ToArray())
$bw.Dispose()
Write-Host "Icono: $Out ($([Math]::Round((Get-Item -LiteralPath $Out).Length / 1KB, 1)) KB, tamaños $($sizes -join ', '))"

if ($Preview) {
    $w = 0; foreach ($s in $sizes) { $w += $s + 16 }
    $sheetW = $w + 16; $sheetH = 2 * (256 + 32)
    $sheet = New-Object System.Drawing.Bitmap($sheetW, $sheetH)
    $g = [System.Drawing.Graphics]::FromImage($sheet)
    $g.Clear((ConvertTo-IconColor '#0b0b0c'))
    $light = New-Object System.Drawing.SolidBrush (ConvertTo-IconColor '#f3f3f3')
    $g.FillRectangle($light, 0, 288, $sheet.Width, 288)
    $x = 16
    foreach ($s in $sizes) {
        $g.DrawImageUnscaled($bitmaps[$s], $x, 16)
        $g.DrawImageUnscaled($bitmaps[$s], $x, 304)
        $x += $s + 16
    }
    $g.Dispose(); $light.Dispose()
    $sheet.Save($Preview, [System.Drawing.Imaging.ImageFormat]::Png)
    $sheet.Dispose()
    Write-Host "Vista previa: $Preview"
}
foreach ($b in $bitmaps.Values) { $b.Dispose() }

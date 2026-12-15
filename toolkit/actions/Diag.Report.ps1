# ARSNET - PDF del reporte con Microsoft Edge en modo headless (sin dependencias).
# Usa un perfil temporal propio para no interferir con el Edge del usuario.

function Find-ArsEdge {
    $candidates = New-Object System.Collections.ArrayList
    try {
        $ap = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe' -ErrorAction Stop).'(default)'
        if ($ap) { [void]$candidates.Add($ap.Trim('"')) }
    } catch { }
    foreach ($p in @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe", "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe")) { [void]$candidates.Add($p) }
    foreach ($p in $candidates) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return $null
}

function Test-ArsPdfFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        $fs = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -lt 1000) { return $false }
            $b = New-Object byte[] 4
            [void]$fs.Read($b, 0, 4)
            return ([Text.Encoding]::ASCII.GetString($b) -eq '%PDF')
        } finally { $fs.Dispose() }
    } catch { return $false }
}

function Invoke-DiagReportPdf($Params, $JobDir) {
    $r = New-ArsResult
    $dir = Join-Path (Join-Path (Join-Path $script:ArsDataDir 'equipos') $Params.equipo) $Params.session
    $html = Join-Path $dir ($Params.file + '.html')
    $pdf = Join-Path $dir ($Params.file + '.pdf')
    $rel = 'equipos/{0}/{1}/{2}.pdf' -f $Params.equipo, $Params.session, $Params.file
    if (-not (Test-Path -LiteralPath $html)) {
        $r.status = 'ERROR'; $r.summary = 'No existe el reporte HTML.'
        return $r
    }
    $edge = Find-ArsEdge
    if (-not $edge) {
        $r.status = 'NOT_AVAILABLE'; $r.summary = 'Microsoft Edge no está disponible: no se generó el PDF.'
        Add-ArsFinding $r 'NOT_AVAILABLE' 'PDF no generado' 'Abre el reporte HTML en el navegador y usa Imprimir → Guardar como PDF.' ''
        return $r
    }
    if (Test-Path -LiteralPath $pdf) { Remove-Item -LiteralPath $pdf -Force -ErrorAction SilentlyContinue }
    $profileDir = Join-Path $JobDir 'edge-profile'
    $uri = ([Uri]$html).AbsoluteUri
    $argList = @('--headless', '--disable-gpu', '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--disable-sync',
        '--no-pdf-header-footer', '--print-to-pdf-no-header', "--user-data-dir=`"$profileDir`"", "--print-to-pdf=`"$pdf`"", "`"$uri`"")
    Write-ArsProgress "[ARSNET] Edge: $edge"
    $proc = Start-Process -FilePath $edge -ArgumentList $argList -PassThru -WindowStyle Hidden
    if (-not $proc.WaitForExit(90000)) {
        try { & (Get-ArsSystemExe 'taskkill.exe') /T /F /PID $proc.Id 2>&1 | Out-Null } catch { }
    }
    # Si ARSNET está elevado, Edge puede relanzarse sin privilegios: se espera a que aparezca el archivo.
    for ($i = 0; $i -lt 90 -and -not (Test-ArsPdfFile $pdf); $i++) { Start-Sleep -Milliseconds 500 }
    for ($i = 0; $i -lt 6 -and (Test-Path -LiteralPath $profileDir); $i++) {
        try { Remove-Item -LiteralPath $profileDir -Recurse -Force -ErrorAction Stop } catch { Start-Sleep -Milliseconds 700 }
    }
    if (Test-ArsPdfFile $pdf) {
        $size = [Math]::Round((Get-Item -LiteralPath $pdf).Length / 1KB, 1)
        $r.status = 'PASS'; $r.summary = "PDF generado ($size KB)."
        Add-ArsFinding $r 'PASS' 'PDF generado con Microsoft Edge' (Split-Path -Leaf $pdf) "$size KB"
        Add-ArsFile $r 'Reporte PDF' $rel
    } else {
        $r.status = 'FAIL'; $r.summary = 'Edge no generó el PDF.'
        Add-ArsFinding $r 'FAIL' 'PDF no generado' 'Abre el reporte HTML y usa Imprimir → Guardar como PDF (destino "Microsoft Print to PDF" o "Guardar como PDF").' "Edge: $edge"
    }
    return $r
}

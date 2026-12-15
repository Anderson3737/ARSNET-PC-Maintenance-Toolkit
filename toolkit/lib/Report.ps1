# ARSNET - reporte de mantenimiento (HTML autocontenido; el PDF lo genera Edge headless en un job).
# Todo dato se codifica con HtmlEncode. Sin scripts: la página se sirve con la CSP de reportes.

$script:ArsReportStatusLabel = @{
    PASS = 'Correcto'; WARNING = 'Atención'; FAIL = 'Fallo'; INFO = 'Información'; NOT_TESTED = 'No ejecutado'
    RUNNING = 'En curso'; REQUIRES_ADMIN = 'Requiere admin'; NOT_AVAILABLE = 'No disponible'; NOT_INTERPRETED = 'Sin interpretar'
    CANCELLED = 'Cancelado'; TIMEOUT = 'Tiempo agotado'; ERROR = 'Error'; COMPLETED = 'Completado'; INTERRUPTED = 'Interrumpido'
}
$script:ArsChecklistLabel = @{ done = 'Hecho'; issue = 'Problema'; na = 'No aplica'; pending = 'No ejecutado' }
$script:ArsChecklistBadge = @{ done = 'PASS'; issue = 'WARNING'; na = 'NOT_AVAILABLE'; pending = 'NOT_TESTED' }

function ConvertTo-ArsHtml($Value) {
    if ($null -eq $Value) { return '' }
    return [System.Net.WebUtility]::HtmlEncode([string]$Value)
}

function ConvertTo-ArsHtmlMultiline($Value) {
    return ((ConvertTo-ArsHtml $Value) -replace "`r?`n", '<br>')
}

function Get-ArsReportBadge([string]$Status, [string]$Text = '') {
    $s = $Status
    if (-not $s) { $s = 'NOT_TESTED' }
    if (-not $Text) { $Text = $script:ArsReportStatusLabel[$s]; if (-not $Text) { $Text = $s } }
    return ('<span class="b {0}">{1}</span>' -f (ConvertTo-ArsHtml $s), (ConvertTo-ArsHtml $Text))
}

function Get-ArsReportRows($Rows) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($row in $Rows) {
        [void]$sb.Append('<tr>')
        foreach ($cell in $row) { [void]$sb.Append('<td>' + $cell + '</td>') }
        [void]$sb.Append('</tr>')
    }
    return $sb.ToString()
}

function Get-ArsReportTable([string[]]$Headers, $Rows, [string]$Class = '') {
    $h = ($Headers | ForEach-Object { '<th>' + (ConvertTo-ArsHtml $_) + '</th>' }) -join ''
    return "<table class=`"$Class`"><thead><tr>$h</tr></thead><tbody>$(Get-ArsReportRows $Rows)</tbody></table>"
}

function Get-ArsReportKv($Pairs) {
    $rows = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $Pairs.Count; $i += 2) {
        $v = $Pairs[$i + 1]
        if ($null -eq $v -or [string]$v -eq '') { $v = '—' }
        [void]$rows.Add(@((ConvertTo-ArsHtml $Pairs[$i]), (ConvertTo-ArsHtml $v)))
    }
    return "<table class=`"kv`"><tbody>$(Get-ArsReportRows $rows)</tbody></table>"
}

$script:ArsReportCss = @'
@page { size: A4; margin: 12mm 12mm 14mm; }
* { box-sizing: border-box; }
html { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
body { margin: 0; background: #e9eef5; color: #1e293b; font: 10pt/1.45 "Segoe UI", Arial, sans-serif; }
.page { max-width: 200mm; margin: 0 auto; padding: 14px; background: #fff; }
@media print { body { background: #fff; } .page { padding: 0; max-width: none; } }
.r-head { background: #0a0f1c; color: #e6edf7; border-radius: 8px; padding: 14px 18px; display: flex; justify-content: space-between; align-items: center; gap: 16px; }
.r-head img { height: 46px; display: block; }
.r-title { text-align: right; }
.r-title h1 { margin: 0; font-size: 15pt; color: #fff; font-weight: 600; }
.r-title div { color: #8a9abb; font-size: 8.5pt; margin-top: 2px; }
.company { margin: 6px 4px 0; font-size: 8.5pt; color: #64748b; }
h2 { font-size: 11.5pt; margin: 18px 0 8px; padding-bottom: 4px; border-bottom: 2px solid #22d3ee; color: #0f172a; break-after: avoid; page-break-after: avoid; }
h3 { font-size: 10pt; margin: 12px 0 6px; color: #334155; break-after: avoid; }
table { width: 100%; border-collapse: collapse; font-size: 8.8pt; margin-bottom: 4px; }
th, td { text-align: left; padding: 4px 7px; border-bottom: 1px solid #e2e8f0; vertical-align: top; }
th { background: #f1f5f9; color: #475569; font-weight: 600; }
tr { break-inside: avoid; page-break-inside: avoid; }
table.kv td:first-child { color: #64748b; width: 36%; }
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; }
.b { display: inline-block; padding: 0 6px; border-radius: 4px; font: 600 7.8pt/1.7 Consolas, "Courier New", monospace; border: 1px solid; white-space: nowrap; }
.b.PASS, .b.COMPLETED { color: #166534; background: #dcfce7; border-color: #86efac; }
.b.WARNING { color: #92400e; background: #fef3c7; border-color: #fcd34d; }
.b.FAIL, .b.ERROR { color: #991b1b; background: #fee2e2; border-color: #fca5a5; }
.b.INFO { color: #1e40af; background: #dbeafe; border-color: #93c5fd; }
.b.REQUIRES_ADMIN { color: #5b21b6; background: #ede9fe; border-color: #c4b5fd; }
.b.NOT_TESTED, .b.NOT_AVAILABLE, .b.NOT_INTERPRETED, .b.CANCELLED, .b.TIMEOUT, .b.INTERRUPTED, .b.RUNNING { color: #475569; background: #f1f5f9; border-color: #cbd5e1; }
.boxes { display: grid; grid-template-columns: repeat(5, 1fr); gap: 8px; margin-top: 10px; }
.box { border: 1px solid #e2e8f0; border-radius: 6px; padding: 7px 9px; }
.box .l { font-size: 7.5pt; color: #64748b; text-transform: uppercase; letter-spacing: .04em; }
.box .v { font-size: 12pt; font-weight: 600; margin-top: 2px; }
.note { font-size: 8.3pt; color: #64748b; }
.muted { color: #64748b; }
ul.f { list-style: none; margin: 0; padding: 0; }
ul.f li { padding: 5px 0; border-bottom: 1px solid #f1f5f9; break-inside: avoid; }
ul.f .t { font-weight: 600; margin-left: 6px; }
ul.f .d { color: #475569; margin-top: 2px; }
ul.f .e { color: #94a3b8; font: 7.8pt Consolas, monospace; margin-top: 1px; word-break: break-word; }
.notes { border: 1px solid #e2e8f0; border-radius: 6px; padding: 8px 10px; min-height: 40px; }
.sign { display: grid; grid-template-columns: 1fr 1fr; gap: 40px; margin-top: 36px; break-inside: avoid; }
.sign div { border-top: 1px solid #94a3b8; padding-top: 4px; font-size: 8.5pt; color: #475569; }
footer { margin-top: 18px; font-size: 7.8pt; color: #94a3b8; border-top: 1px solid #e2e8f0; padding-top: 6px; }
'@

function Get-ArsReportLogo {
    try {
        $svg = [IO.File]::ReadAllBytes((Join-Path $script:ArsRoot 'static\img\logo.svg'))
        return 'data:image/svg+xml;base64,' + [Convert]::ToBase64String($svg)
    } catch { return '' }
}

function Get-ArsReportFindingsList($Findings) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<ul class="f">')
    foreach ($f in $Findings) {
        [void]$sb.Append('<li>' + (Get-ArsReportBadge $f.status) + '<span class="t">' + (ConvertTo-ArsHtml $f.title) + '</span>')
        if ($f.detail) { [void]$sb.Append('<div class="d">' + (ConvertTo-ArsHtml $f.detail) + '</div>') }
        if ($f.evidence) { [void]$sb.Append('<div class="e">' + (ConvertTo-ArsHtml $f.evidence) + '</div>') }
        [void]$sb.Append('</li>')
    }
    [void]$sb.Append('</ul>')
    return $sb.ToString()
}

# Genera el HTML del reporte en la carpeta de la sesión. Devuelve @{ Html = ruta relativa (para /files/); Base = nombre sin extensión }.
function New-ArsSessionReport($S) {
    $opened = ConvertTo-ArsDateTime $S.openedAt
    if (-not $opened) { $opened = Get-Date }
    $base = 'ARSNET_{0}_{1}' -f $S.equipoId, $opened.ToString('yyyyMMdd-HHmm')
    $dir = Get-ArsSessionDir $S.equipoId $S.id
    $file = Join-Path $dir ($base + '.html')
    $html = Get-ArsSessionReportHtml $S
    Write-ArsTextFile $file $html
    return @{ Html = (Get-ArsSessionRel $S ($base + '.html')); Base = $base; Path = $file }
}

function Get-ArsSessionReportHtml($S) {
    $c = $script:ArsConfig.company
    $m = $null
    if ($S.after -and $S.after.metrics) { $m = $S.after.metrics } elseif ($S.before -and $S.before.metrics) { $m = $S.before.metrics }
    $mach = $S.machine
    $cmp = Get-ArsSessionComparison $S
    $progress = Get-ArsChecklistProgress $S
    $actions = @($S.actions | Where-Object { $_ })
    $profileLabel = $(if ($script:ArsProfiles.Contains([string]$S.profile)) { $script:ArsProfiles[[string]$S.profile].label } else { $S.profile })
    $sb = New-Object System.Text.StringBuilder
    $title = "Reporte de mantenimiento · $($S.equipoId) · $(Format-ArsDate $S.openedAt 'dd/MM/yyyy')"

    [void]$sb.Append("<!DOCTYPE html><html lang=`"es`"><head><meta charset=`"utf-8`"><meta name=`"viewport`" content=`"width=device-width, initial-scale=1`"><title>$(ConvertTo-ArsHtml $title)</title><style>$script:ArsReportCss</style></head><body><div class=`"page`">")

    # Cabecera
    $logo = Get-ArsReportLogo
    [void]$sb.Append('<header class="r-head"><div>')
    if ($logo) { [void]$sb.Append("<img src=`"$logo`" alt=`"ARSNET`">") } else { [void]$sb.Append('<strong>ARSNET</strong>') }
    [void]$sb.Append('</div><div class="r-title"><h1>Reporte de mantenimiento</h1>')
    [void]$sb.Append('<div>Sesión ' + (ConvertTo-ArsHtml $S.id) + ' · ' + (ConvertTo-ArsHtml (Format-ArsDate $S.openedAt)) + '</div></div></header>')
    $contact = @($c.name, $c.slogan, $c.phone, $c.email, $c.website, $c.address) | Where-Object { $_ -and [string]$_ -ne '' }
    if ($contact) { [void]$sb.Append('<div class="company">' + (ConvertTo-ArsHtml ($contact -join ' · ')) + '</div>') }

    # Resumen
    $listKeys = Get-ArsSessionListKeys $S $progress
    $doneItems = 0; $totalItems = 0
    foreach ($k in $listKeys) { $doneItems += $progress[$k].done + $progress[$k].na + $progress[$k].issue; $totalItems += $progress[$k].total }
    $freed = $(if ($cmp) { $(if ($cmp.freedGB -gt 0) { "+$($cmp.freedGB) GB" } else { "$($cmp.freedGB) GB" }) } else { '—' })
    [void]$sb.Append('<div class="boxes">')
    [void]$sb.Append('<div class="box"><div class="l">Estado inicial</div><div class="v">' + $(if ($S.before) { Get-ArsReportBadge $S.before.status } else { Get-ArsReportBadge 'NOT_TESTED' }) + '</div></div>')
    [void]$sb.Append('<div class="box"><div class="l">Estado final</div><div class="v">' + $(if ($S.after) { Get-ArsReportBadge $S.after.status } else { Get-ArsReportBadge 'NOT_TESTED' 'Sin After' }) + '</div></div>')
    [void]$sb.Append('<div class="box"><div class="l">Acciones</div><div class="v">' + $actions.Count + '</div></div>')
    [void]$sb.Append('<div class="box"><div class="l">Checklists</div><div class="v">' + "$doneItems / $totalItems" + '</div></div>')
    [void]$sb.Append('<div class="box"><div class="l">Espacio (Before→After)</div><div class="v">' + (ConvertTo-ArsHtml $freed) + '</div></div>')
    [void]$sb.Append('</div>')

    # Equipo y servicio
    $win = $(if ($mach) { "$($mach.osName) $($mach.osDisplayVersion) · build $($mach.osBuild)" } else { '' })
    $hw = $(if ($mach) { "$($mach.manufacturer) $($mach.model)" } else { '' })
    $cpu = $(if ($mach) { "$($mach.cpuName) ($($mach.cpuCores)C/$($mach.cpuLogical)T)" } else { '' })
    $ram = $(if ($mach) { "$($mach.ramTotalGB) GB" } else { '' })
    $disk = $(if ($mach) { "$($mach.sysDrive) $($mach.sysDriveSizeGB) GB" } else { '' })
    $auth = $(if ($S.authorization.granted) { 'Sí · ' + (Format-ArsDate $S.authorization.at) + $(if ($S.authorization.note) { ' · ' + $S.authorization.note } else { '' }) } else { 'No registrada' })
    [void]$sb.Append('<h2>Equipo y servicio</h2><div class="grid2">')
    [void]$sb.Append((Get-ArsReportKv @('ID de equipo', $S.equipoId, 'Nombre', $(if ($mach) { $mach.computerName } else { $S.openedBy.computer }), 'Fabricante / modelo', $hw, 'Serial (BIOS)', $(if ($mach) { $mach.biosSerial }), 'Windows', $win, 'CPU', $cpu, 'RAM', $ram, 'Disco del sistema', $disk)))
    [void]$sb.Append((Get-ArsReportKv @('Cliente', $S.clientName, 'Contacto', $S.clientContact, 'Técnico', $S.technician, 'Perfil', $profileLabel, 'Motivo', $S.reason, 'Apertura', (Format-ArsDate $S.openedAt), 'Cierre', $(if ($S.closedAt) { Format-ArsDate $S.closedAt } else { 'Sesión abierta' }), 'Autorización de cambios', $auth)))
    [void]$sb.Append('</div>')

    # Before / After
    [void]$sb.Append('<h2>Before / After</h2>')
    if ($cmp) {
        $rows = New-Object System.Collections.ArrayList
        foreach ($row in $cmp.rows) {
            [void]$rows.Add(@((ConvertTo-ArsHtml $row.label), (ConvertTo-ArsHtml $row.before), (ConvertTo-ArsHtml $row.after), (ConvertTo-ArsHtml $row.change), $(if ($row.comparable) { 'Sí' } else { 'Referencia' }), ((Get-ArsReportBadge $row.status) + ' <span class="note">' + (ConvertTo-ArsHtml $row.note) + '</span>')))
        }
        [void]$sb.Append((Get-ArsReportTable @('Medición', 'Before', 'After', 'Cambio', 'Comparable', 'Interpretación') $rows))
        [void]$sb.Append('<p class="note">' + (ConvertTo-ArsHtml $cmp.summary) + ' Before: ' + (ConvertTo-ArsHtml (Format-ArsDate $S.before.capturedAt)) + ' · After: ' + (ConvertTo-ArsHtml (Format-ArsDate $S.after.capturedAt)) + '.</p>')
    } elseif ($S.before -and $S.before.metrics) {
        [void]$sb.Append('<p class="note">Solo se tomó el snapshot Before (' + (ConvertTo-ArsHtml (Format-ArsDate $S.before.capturedAt)) + '). Sin snapshot After no hay comparación.</p>')
    } else {
        [void]$sb.Append('<p class="note">No hay snapshots completados en esta sesión.</p>')
    }

    # Diagnóstico (Fase 3): último resultado de cada módulo de lectura ejecutado en la sesión
    $diagLast = [ordered]@{}
    foreach ($a in @($actions | Where-Object { $_.category -eq 'diag' -and $_.mode -eq 'R' })) { $diagLast[[string]$a.action] = $a }
    if ($diagLast.Count) {
        [void]$sb.Append('<h2>Diagnóstico</h2>')
        $rows = New-Object System.Collections.ArrayList
        foreach ($a in $diagLast.Values) {
            [void]$rows.Add(@((ConvertTo-ArsHtml $a.title), (Get-ArsReportBadge $(if ($a.resultStatus) { $a.resultStatus } else { $a.state })), (ConvertTo-ArsHtml $a.summary), (ConvertTo-ArsHtml (Format-ArsDate $a.startedAt))))
        }
        [void]$sb.Append((Get-ArsReportTable @('Módulo', 'Estado', 'Resumen', 'Fecha') $rows))
        foreach ($a in $diagLast.Values) {
            $bad = @($a.findings | Where-Object { $_ -and @('FAIL', 'WARNING') -contains [string]$_.status })
            if (-not $bad.Count) { continue }
            [void]$sb.Append('<h3>' + (ConvertTo-ArsHtml "$($a.title) · $(Format-ArsDate $a.startedAt)") + '</h3>')
            [void]$sb.Append((Get-ArsReportFindingsList $bad))
        }
        [void]$sb.Append('<p class="note">Diagnósticos de solo lectura. Se muestran los fallos y avisos; el detalle completo (tablas y evidencia) queda en el historial de ARSNET.</p>')
    }

    # Safe Cleanup (Fase 4): lo liberado por categoría en cada limpieza de la sesión
    $cleanups = @($actions | Where-Object { $_.action -eq 'cleanup_run' -and $_.state -eq 'COMPLETED' })
    if ($cleanups.Count) {
        [void]$sb.Append('<h2>Limpieza (Safe Cleanup)</h2>')
        $rows = New-Object System.Collections.ArrayList
        foreach ($a in $cleanups) {
            $per = @(); if ($a.metrics -and $a.metrics.perCategory) { $per = @($a.metrics.perCategory) }
            foreach ($c in $per) {
                [void]$rows.Add(@((ConvertTo-ArsHtml (Format-ArsDate $a.startedAt)), (ConvertTo-ArsHtml $c.title), (ConvertTo-ArsHtml $c.deletedFiles), (ConvertTo-ArsHtml (Format-ArsSize $c.deletedBytes)), (ConvertTo-ArsHtml ("en uso $($c.inUse) · sin permiso $($c.denied) · excluidos $($c.excluded)"))))
            }
            if (-not $per.Count) { [void]$rows.Add(@((ConvertTo-ArsHtml (Format-ArsDate $a.startedAt)), (ConvertTo-ArsHtml $a.title), '', '', (ConvertTo-ArsHtml $a.summary))) }
        }
        [void]$sb.Append((Get-ArsReportTable @('Fecha', 'Categoría', 'Elementos', 'Liberado', 'Omitidos') $rows))
        [void]$sb.Append('<p class="note">Solo se borraron archivos temporales con más de 24 h de las categorías autorizadas. Los archivos personales (Descargas, Escritorio, Documentos) no se tocan. El detalle archivo por archivo queda en el registro CSV de ARSNET.</p>')
    }

    # Reparación de Windows (pasos estándar)
    $steps = @(
        @('restore_point_create', 'Restore Point'), @('dism_checkhealth', 'DISM CheckHealth'), @('dism_scanhealth', 'DISM ScanHealth'),
        @('dism_restorehealth', 'DISM RestoreHealth'), @('sfc_scannow', 'SFC /scannow'), @('chkdsk_scan', 'CHKDSK /scan')
    )
    $rows = New-Object System.Collections.ArrayList
    foreach ($st in $steps) {
        $runs = @($actions | Where-Object { $_.action -eq $st[0] })
        if ($runs.Count -eq 0) {
            [void]$rows.Add(@((ConvertTo-ArsHtml $st[1]), (Get-ArsReportBadge 'NOT_TESTED'), '<span class="muted">No ejecutado en esta sesión</span>', '', ''))
        } else {
            $last = $runs[$runs.Count - 1]
            $sum = $last.summary
            if ($runs.Count -gt 1) { $sum = "$sum (ejecutado $($runs.Count) veces; se muestra el último)" }
            [void]$rows.Add(@((ConvertTo-ArsHtml $st[1]), (Get-ArsReportBadge $(if ($last.resultStatus) { $last.resultStatus } else { $last.state })), (ConvertTo-ArsHtml $sum), (ConvertTo-ArsHtml (Format-ArsDate $last.startedAt)), (ConvertTo-ArsHtml $(if ($null -ne $last.exitCode) { $last.exitCode } else { '' }))))
        }
    }
    [void]$sb.Append('<h2>Reparación de Windows</h2>')
    [void]$sb.Append((Get-ArsReportTable @('Paso', 'Estado', 'Resultado', 'Fecha', 'Exit code') $rows))

    # Acciones ejecutadas
    [void]$sb.Append('<h2>Acciones ejecutadas</h2>')
    if ($actions.Count) {
        $rows = New-Object System.Collections.ArrayList
        foreach ($a in $actions) {
            $mode = @{ R = 'Lectura'; M = 'Modifica'; O = 'Herramienta' }[[string]$a.mode]
            $dur = $(if ($null -ne $a.durationSec) { "$([Math]::Round([double]$a.durationSec)) s" } else { '' })
            [void]$rows.Add(@((ConvertTo-ArsHtml (Format-ArsDate $a.startedAt)), (ConvertTo-ArsHtml $a.title), (ConvertTo-ArsHtml $mode), (Get-ArsReportBadge $(if ($a.resultStatus) { $a.resultStatus } else { $a.state })), (ConvertTo-ArsHtml $dur), (ConvertTo-ArsHtml $a.summary)))
        }
        [void]$sb.Append((Get-ArsReportTable @('Fecha', 'Acción', 'Tipo', 'Resultado', 'Duración', 'Resumen') $rows))
        $mods = @($actions | Where-Object { ($_.mode -eq 'M' -or $_.category -eq 'repair') -and $_.findings })
        foreach ($a in $mods) {
            [void]$sb.Append('<h3>' + (ConvertTo-ArsHtml "$($a.title) · $(Format-ArsDate $a.startedAt)") + '</h3>')
            [void]$sb.Append((Get-ArsReportFindingsList @($a.findings | Where-Object { $_ })))
        }
    } else {
        [void]$sb.Append('<p class="note">No se ejecutaron acciones automatizadas en esta sesión.</p>')
    }
    $tools = @($S.tools | Where-Object { $_ })
    if ($tools.Count) {
        $names = @($tools | ForEach-Object { $_.title } | Select-Object -Unique)
        [void]$sb.Append('<p class="note">Herramientas de Windows abiertas (trabajo manual del técnico): ' + (ConvertTo-ArsHtml ($names -join ', ')) + '.</p>')
    }

    # Checklists
    [void]$sb.Append('<h2>Checklists</h2>')
    $anyList = $false
    foreach ($k in $listKeys) {
        $p = $progress[$k]
        $anyList = $true
        $def = $script:ArsChecklists[$k]
        [void]$sb.Append('<h3>' + (ConvertTo-ArsHtml $def.title) + ' <span class="note">· ' + "$($p.done) hechos · $($p.issue) con problema · $($p.na) no aplican · $($p.pending) no ejecutados" + '</span></h3>')
        $rows = New-Object System.Collections.ArrayList
        foreach ($it in $def.items) {
            $v = $null
            if ($S.checklists -and $S.checklists.$k) { $v = $S.checklists.$k.($it.id) }
            $state = $(if ($v -and $v.state) { [string]$v.state } else { 'pending' })
            [void]$rows.Add(@((ConvertTo-ArsHtml $it.text), (Get-ArsReportBadge $script:ArsChecklistBadge[$state] $script:ArsChecklistLabel[$state]), (ConvertTo-ArsHtml $(if ($v) { $v.note } else { '' }))))
        }
        [void]$sb.Append((Get-ArsReportTable @('Tarea', 'Estado', 'Nota') $rows))
    }
    if (-not $anyList) { [void]$sb.Append('<p class="note">Sin checklists registradas.</p>') }

    # Pendientes y recomendaciones
    [void]$sb.Append('<h2>Pendientes y recomendaciones</h2>')
    $pend = New-Object System.Collections.ArrayList
    $finalSnap = $(if ($S.after -and $S.after.metrics) { $S.after } elseif ($S.before) { $S.before } else { $null })
    if ($finalSnap) { foreach ($f in @($finalSnap.findings | Where-Object { $_ -and @('FAIL', 'WARNING') -contains $_.status })) { [void]$pend.Add($f) } }
    foreach ($a in $actions) {
        if (@('FAIL', 'ERROR', 'WARNING', 'NOT_INTERPRETED') -contains [string]$a.resultStatus -and $a.category -eq 'repair') {
            $latest = @($actions | Where-Object { $_.action -eq $a.action } | Select-Object -Last 1)[0]
            if ($latest.jobId -eq $a.jobId) { [void]$pend.Add([ordered]@{ status = $a.resultStatus; title = $a.title; detail = $a.summary; evidence = '' }) }
        }
    }
    $seen = @{}
    foreach ($p in $pend) { $seen[[string]$p.title] = $true }
    foreach ($a in $diagLast.Values) {
        foreach ($f in @($a.findings | Where-Object { $_ -and @('FAIL', 'WARNING') -contains [string]$_.status })) {
            if ($seen.ContainsKey([string]$f.title)) { continue }
            $seen[[string]$f.title] = $true
            [void]$pend.Add([ordered]@{ status = $f.status; title = $f.title; detail = $f.detail; evidence = "$($a.title) · $($f.evidence)".Trim(' ', '·') })
        }
    }
    foreach ($k in $script:ArsChecklists.Keys) {
        foreach ($it in $script:ArsChecklists[$k].items) {
            $v = $null
            if ($S.checklists -and $S.checklists.$k) { $v = $S.checklists.$k.($it.id) }
            if ($v -and $v.state -eq 'issue') { [void]$pend.Add([ordered]@{ status = 'WARNING'; title = $it.text; detail = $v.note; evidence = $script:ArsChecklists[$k].title }) }
        }
    }
    if ($pend.Count) {
        [void]$sb.Append((Get-ArsReportFindingsList $pend))
        if ($finalSnap) { [void]$sb.Append('<p class="note">Hallazgos según el snapshot ' + $(if ($finalSnap -eq $S.after) { 'After' } else { 'Before (no se tomó After)' }) + '. Cada uno indica el umbral aplicado.</p>') }
    } else {
        [void]$sb.Append('<p class="note">Sin pendientes detectados por las reglas de ARSNET ni por el técnico.</p>')
    }

    # Observaciones
    [void]$sb.Append('<h2>Observaciones del técnico</h2><div class="notes">' + $(if ($S.notes) { ConvertTo-ArsHtmlMultiline $S.notes } else { '<span class="muted">Sin observaciones.</span>' }) + '</div>')

    # Firmas y pie
    [void]$sb.Append('<div class="sign"><div>Técnico: ' + (ConvertTo-ArsHtml $S.technician) + '</div><div>Cliente' + $(if ($S.clientName) { ': ' + (ConvertTo-ArsHtml $S.clientName) } else { '' }) + '</div></div>')
    [void]$sb.Append('<footer>Generado por ARSNET PC Maintenance Toolkit ' + (ConvertTo-ArsHtml $script:ArsVersion) + ' el ' + (ConvertTo-ArsHtml (Get-Date).ToString('dd/MM/yyyy HH:mm')) + '. ')
    [void]$sb.Append('Los estados se basan en reglas transparentes descritas en cada hallazgo; "No ejecutado" indica pruebas que no se realizaron. ')
    [void]$sb.Append('RAM, CPU y Reliability Index son lecturas de referencia y no se usan para afirmar mejoras. Un Restore Point no sustituye un backup de archivos.</footer>')
    [void]$sb.Append('</div></body></html>')
    return $sb.ToString()
}

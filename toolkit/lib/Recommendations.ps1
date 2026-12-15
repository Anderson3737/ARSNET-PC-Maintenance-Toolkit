# ARSNET - motor de recomendaciones (Fase 4). Reglas transparentes: cada recomendación muestra la evidencia
# (el dato medido) y el umbral que la dispara. Sin datos, la regla queda NOT_TESTED y dice qué ejecutar.
# Fuentes: el snapshot más reciente (de la sesión abierta o del Dashboard), el último resultado de cada
# diagnóstico y los fallos recurrentes del equipo de la sesión abierta.

$script:ArsRecOrder = @{ FAIL = 0; WARNING = 1; INFO = 2; NOT_TESTED = 3; PASS = 4 }

function New-ArsRec([string]$Id, [string]$Status, [string]$Title, [string]$Evidence, [string]$Threshold, [string]$Advice, [string[]]$Actions = @(), [string]$View = '') {
    return [ordered]@{ id = $Id; status = $Status; title = $Title; evidence = $Evidence; threshold = $Threshold; advice = $Advice; actions = @($Actions | Where-Object { $_ }); view = $View }
}

function Get-ArsMetricValue($Obj, [string]$Name) {
    if ($null -eq $Obj) { return $null }
    if ($Obj -is [System.Collections.IDictionary]) { if ($Obj.Contains($Name)) { return $Obj[$Name] } return $null }
    $p = $Obj.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

# Snapshot: métricas de system_snapshot. Diag: @{ actionId = @{ title; result; finishedAt } }. Recurring: lista.
function Get-ArsRecommendations($Snapshot, $Diag, $Recurring, [string]$EquipoId = '') {
    $out = New-Object System.Collections.ArrayList
    $m = $Snapshot
    $noSnap = 'Sin snapshot: pulsa «Actualizar snapshot» en el Dashboard.'

    # --- Espacio libre
    $thr = 'FAIL < 10 % o < 10 GB · WARNING < 15 % o < 20 GB'
    if ($m -and $null -ne $m.sysDriveFreePct) {
        $pct = [double]$m.sysDriveFreePct; $gb = [double]$m.sysDriveFreeGB
        $ev = "$($m.sysDrive) $gb GB libres ($pct %)"
        if ($pct -lt 10 -or $gb -lt 10) { [void]$out.Add((New-ArsRec 'disk_free' 'FAIL' 'Espacio libre crítico en el disco del sistema' $ev $thr 'Windows Update y las reparaciones pueden fallar. Analiza Safe Cleanup, revisa Descargas con el cliente y desinstala programas sin uso.' @('open_storage', 'open_appsfeatures') '#/cleanup')) }
        elseif ($pct -lt 15 -or $gb -lt 20) { [void]$out.Add((New-ArsRec 'disk_free' 'WARNING' 'Poco espacio libre en el disco del sistema' $ev $thr 'Libera espacio con Safe Cleanup y Storage settings.' @('open_storage') '#/cleanup')) }
        else { [void]$out.Add((New-ArsRec 'disk_free' 'PASS' 'Espacio libre suficiente' $ev $thr '' @() '')) }
    } else { [void]$out.Add((New-ArsRec 'disk_free' 'NOT_TESTED' 'Espacio libre del disco del sistema' $noSnap $thr '' @() '#/dashboard')) }

    # --- Reliability Index
    $thr = 'FAIL < 4 · WARNING < 7 (sobre 10)'
    $rel = $(if ($m) { $m.reliability } else { $null })
    if ($rel -and $null -ne $rel.value) {
        $v = [double]$rel.value; $ev = "Reliability Index $v / 10"
        if ($v -lt 4) { [void]$out.Add((New-ArsRec 'reliability' 'FAIL' 'Estabilidad muy baja (Reliability Index)' $ev $thr 'Revisa en Reliability Monitor qué falla (aplicaciones, Windows, hardware) y ejecuta el Event Log Analyzer y el análisis de pantallas azules.' @('open_reliability', 'diag_events', 'diag_bsod') '#/diag')) }
        elseif ($v -lt 7) { [void]$out.Add((New-ArsRec 'reliability' 'WARNING' 'Estabilidad mejorable (Reliability Index)' $ev $thr 'Revisa en Reliability Monitor los fallos recientes y ejecuta el Event Log Analyzer.' @('open_reliability', 'diag_events') '#/diag')) }
        else { [void]$out.Add((New-ArsRec 'reliability' 'PASS' 'Estabilidad correcta' $ev $thr '' @() '')) }
    } else { [void]$out.Add((New-ArsRec 'reliability' 'NOT_TESTED' 'Reliability Index' $(if ($m) { 'Windows no tiene datos de estabilidad en este equipo.' } else { $noSnap }) $thr '' @() '')) }

    # --- Reinicio pendiente y uptime
    if ($m -and $m.pendingReboot) {
        $pend = [bool]$m.pendingReboot.pending
        $ev = $(if ($pend) { 'Pendiente: ' + (@($m.pendingReboot.reasons) -join ', ') } else { 'Sin reinicio pendiente' })
        [void]$out.Add((New-ArsRec 'pending_reboot' $(if ($pend) { 'WARNING' } else { 'PASS' }) $(if ($pend) { 'Reinicio pendiente' } else { 'Sin reinicio pendiente' }) $ev 'Claves de Windows Update y Component Based Servicing' $(if ($pend) { 'Reinicia antes de DISM, SFC o instalar actualizaciones: con un reinicio pendiente los resultados no son fiables.' } else { '' }) @() $(if ($pend) { '#/repair' } else { '' })))
    } else { [void]$out.Add((New-ArsRec 'pending_reboot' 'NOT_TESTED' 'Reinicio pendiente' $noSnap 'Claves de Windows Update y Component Based Servicing' '' @() '')) }
    if ($m -and $null -ne $m.uptimeHours) {
        $d = [Math]::Round([double]$m.uptimeHours / 24, 1)
        $thr = 'WARNING ≥ 7 días sin reiniciar'
        if ([double]$m.uptimeHours -ge 168) { [void]$out.Add((New-ArsRec 'uptime' 'WARNING' "Sin reiniciar desde hace $d días" "Último arranque $(Format-ArsDate $m.lastBoot)" $thr $(if ($m.fastStartup) { 'Con Fast Startup activo, apagar no equivale a reiniciar: usa «Reiniciar».' } else { 'Reinicia para aplicar actualizaciones y liberar recursos.' }) @() '')) }
        else { [void]$out.Add((New-ArsRec 'uptime' 'PASS' "Reiniciado hace $d días" "Último arranque $(Format-ArsDate $m.lastBoot)" $thr '' @() '')) }
    }

    # --- Antivirus y Firewall
    $thr = 'FAIL sin antivirus activo · WARNING definiciones desactualizadas (Security Center)'
    $av = $(if ($m) { $m.antivirus } else { $null })
    if ($av -and $av.available) {
        if (-not $av.active) { [void]$out.Add((New-ArsRec 'antivirus' 'FAIL' 'Ningún antivirus activo' 'Security Center no informa de un antivirus activo' $thr 'Activa Microsoft Defender o el antivirus del cliente y actualiza sus definiciones. ARSNET nunca desactiva el antivirus.' @('open_windows_security', 'diag_security') '#/diag')) }
        elseif (-not $av.activeUpToDate) { [void]$out.Add((New-ArsRec 'antivirus' 'WARNING' 'Antivirus con definiciones desactualizadas' "$($av.active)" $thr 'Actualiza las definiciones desde el propio antivirus (o «Actualizar firmas de Defender»).' @('open_windows_security', 'diag_security') '#/diag')) }
        else { [void]$out.Add((New-ArsRec 'antivirus' 'PASS' 'Antivirus activo y al día' "$($av.active)" $thr '' @() '')) }
    } else { [void]$out.Add((New-ArsRec 'antivirus' 'NOT_TESTED' 'Antivirus' $(if ($m) { 'Security Center no disponible en este equipo.' } else { $noSnap }) $thr '' @('diag_security') '')) }
    $fw = $(if ($m) { $m.firewall } else { $null })
    $thr = 'WARNING si algún perfil (Domain, Private, Public) está desactivado'
    if ($fw -and $null -ne $fw.allEnabled) {
        if ($fw.allEnabled) { [void]$out.Add((New-ArsRec 'firewall' 'PASS' 'Windows Firewall activo' 'Todos los perfiles activos' $thr '' @() '')) }
        else { [void]$out.Add((New-ArsRec 'firewall' 'WARNING' 'Windows Firewall desactivado en algún perfil' 'Algún perfil desactivado' $thr 'Actívalo salvo que el cliente use otro firewall gestionado (compruébalo en Windows Security).' @('open_firewall') '')) }
    }

    # --- Inicio y RAM
    $thr = 'WARNING > 20 elementos (Run keys + carpeta Startup)'
    if ($m -and $null -ne $m.startupCount) {
        $n = [int]$m.startupCount
        if ($n -gt 20) { [void]$out.Add((New-ArsRec 'startup' 'WARNING' "Muchos programas al inicio ($n)" "$n elementos" $thr 'Revisa con el cliente cuáles necesita; deshabilita el resto desde Startup Apps (manual, reversible).' @('diag_startup', 'open_startupapps') '#/diag')) }
        else { [void]$out.Add((New-ArsRec 'startup' 'PASS' "Programas al inicio: $n" "$n elementos" $thr '' @() '')) }
    }
    if ($m -and $null -ne $m.ramUsedPct -and [double]$m.ramUsedPct -ge 90) {
        [void]$out.Add((New-ArsRec 'ram' 'INFO' "Memoria muy ocupada ($($m.ramUsedPct) %)" "RAM en uso $($m.ramUsedPct) % de $($m.ramTotalGB) GB (lectura puntual)" 'INFO ≥ 90 % (no es un fallo por sí solo)' 'Si el cliente nota lentitud, ejecuta PC lento con el síntoma Memoria.' @() '#/slowpc'))
    }

    # --- Diagnósticos (último resultado de cada módulo)
    $diagCount = 0
    foreach ($id in @($Diag.Keys | Sort-Object)) {
        if (@('cleanup_scan', 'cleanup_run') -contains $id) { continue }
        $x = $Diag[$id]
        $res = $x.result
        if (-not $res) { continue }
        $diagCount++
        $fails = @($res.findings | Where-Object { $_ -and $_.status -eq 'FAIL' })
        $warns = @($res.findings | Where-Object { $_ -and $_.status -eq 'WARNING' })
        if (-not ($fails.Count + $warns.Count)) { continue }
        $st = $(if ($fails.Count) { 'FAIL' } else { 'WARNING' })
        $tops = @(@($fails) + @($warns) | Select-Object -First 3 | ForEach-Object { $_.title })
        $parts = @(); if ($fails.Count) { $parts += "$($fails.Count) fallo(s)" }; if ($warns.Count) { $parts += "$($warns.Count) aviso(s)" }
        $view = $(if ($id -eq 'diag_slowpc') { '#/slowpc' } else { '#/diag' })
        [void]$out.Add((New-ArsRec "diag:$id" $st "$($x.title): $($parts -join ', ')" ($tops -join ' · ') "Hallazgos FAIL/WARNING del último análisis ($(Format-ArsDate $x.finishedAt))" 'Abre el resultado del módulo: cada hallazgo explica qué revisar.' @() $view))
    }
    if (-not $diagCount) { [void]$out.Add((New-ArsRec 'diag_none' 'NOT_TESTED' 'Sin diagnósticos recientes' 'No hay resultados de Diagnóstico en esta ejecución de ARSNET' 'Ejecuta el Diagnóstico completo' 'Lanza «Ejecutar todos» en Diagnóstico para evaluar eventos, seguridad, actualizaciones, red y hardware.' @() '#/diag')) }

    # --- Safe Cleanup
    $thr = 'WARNING ≥ 5 GB recuperables · INFO ≥ 1 GB'
    $cs = $Diag['cleanup_scan']
    if ($cs -and $cs.result) {
        $b = [double](Get-ArsMetricValue $cs.result.metrics 'eligibleBytes')
        $ev = "$(Format-ArsSize $b) en archivos temporales de más de 24 h ($(Format-ArsDate $cs.finishedAt))"
        if ($b -ge 5GB) { [void]$out.Add((New-ArsRec 'cleanup' 'WARNING' "Se pueden liberar $(Format-ArsSize $b)" $ev $thr 'Revisa las categorías en Safe Cleanup y limpia las que el cliente autorice.' @() '#/cleanup')) }
        elseif ($b -ge 1GB) { [void]$out.Add((New-ArsRec 'cleanup' 'INFO' "Se pueden liberar $(Format-ArsSize $b)" $ev $thr 'Limpieza opcional desde Safe Cleanup.' @() '#/cleanup')) }
        else { [void]$out.Add((New-ArsRec 'cleanup' 'PASS' 'Pocos archivos temporales' $ev $thr '' @() '')) }
    } else {
        [void]$out.Add((New-ArsRec 'cleanup' 'NOT_TESTED' 'Archivos temporales' 'Sin análisis de Safe Cleanup en esta ejecución' $thr 'Ejecuta el análisis de Safe Cleanup (no borra nada).' @() '#/cleanup'))
    }

    # --- Fallos recurrentes del equipo
    $rec = @($Recurring | Where-Object { $_ })
    if ($EquipoId) {
        if ($rec.Count) {
            $st = $(if (@($rec | Where-Object { $_.status -eq 'FAIL' }).Count) { 'FAIL' } else { 'WARNING' })
            $ev = (@($rec | Select-Object -First 3 | ForEach-Object { "$($_.title) (×$($_.count))" }) -join ' · ')
            [void]$out.Add((New-ArsRec 'recurring' $st "$($rec.Count) problema(s) repetido(s) en varias sesiones de $EquipoId" $ev 'Mismo hallazgo FAIL/WARNING en 2 o más sesiones' 'Un problema que vuelve tras repararlo apunta a una causa de fondo (hardware, driver, uso). Revisa el historial del equipo.' @() ('#/equipo?id=' + $EquipoId)))
        } else {
            [void]$out.Add((New-ArsRec 'recurring' 'PASS' "Sin problemas repetidos en $EquipoId" 'Comparado con las sesiones anteriores del equipo' 'Mismo hallazgo FAIL/WARNING en 2 o más sesiones' '' @() ''))
        }
    }

    $sorted = New-Object System.Collections.ArrayList
    foreach ($x in @($out | Sort-Object { $script:ArsRecOrder[[string]$_.status] }, { [string]$_.id })) { [void]$sorted.Add($x) }
    return , $sorted
}

# Contexto real: snapshot más reciente, último diagnóstico de cada módulo y fallos recurrentes.
function Get-ArsRecommendationContext {
    $snap = $null; $snapAt = $null; $from = $null
    $sess = $null
    if ($script:ArsCurrentSessionId) { $sess = Read-ArsSession $script:ArsCurrentSessionId }
    foreach ($j in @($script:ArsJobs.Values)) {
        if ($j.action -eq 'system_snapshot' -and $j.state -eq 'COMPLETED' -and $j.result -and $j.result.metrics -and $j.result.metrics.osName) { $snap = $j.result.metrics; $snapAt = $j.finishedAt; $from = 'dashboard' }
    }
    if ($sess) {
        foreach ($w in @('before', 'after')) {
            if ($sess.$w -and $sess.$w.metrics) {
                $at = ConvertTo-ArsDateTime $sess.$w.metrics.capturedAt
                if (-not $snap -or -not $snapAt -or ($at -and $at -ge (ConvertTo-ArsDateTime $snapAt))) { $snap = $sess.$w.metrics; $snapAt = $sess.$w.metrics.capturedAt; $from = "session-$w" }
            }
        }
    }
    $ids = @($script:ArsActions | Where-Object { $_.category -eq 'diag' -or $_.category -eq 'cleanup' } | ForEach-Object { $_.id })
    $diag = @{}
    $last = Get-ArsLastJobs $ids
    foreach ($k in $last.Keys) {
        $j = $last[$k]
        if ($j.state -eq 'COMPLETED' -and $j.result) { $diag[$k] = @{ title = $j.title; result = $j.result; finishedAt = $j.finishedAt } }
    }
    $recurring = @(); $eq = ''
    if ($sess) {
        $eq = [string]$sess.equipoId
        $recurring = Get-ArsRecurringFindings (Get-ArsHistoryEntries $eq)
    }
    return @{ Snapshot = $snap; SnapshotAt = $snapAt; From = $from; Diag = $diag; Recurring = $recurring; EquipoId = $eq }
}

$script:ArsRoutes['GET /api/recommendations'] = {
    param($Client, $Req, $Body)
    $ctx = Get-ArsRecommendationContext
    $items = Get-ArsRecommendations $ctx.Snapshot $ctx.Diag $ctx.Recurring $ctx.EquipoId
    $counts = [ordered]@{ FAIL = 0; WARNING = 0; INFO = 0; NOT_TESTED = 0; PASS = 0 }
    foreach ($i in $items) { $counts[[string]$i.status]++ }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; snapshotAt = $ctx.SnapshotAt; from = $ctx.From; equipoId = $ctx.EquipoId; counts = $counts; items = $items })
}

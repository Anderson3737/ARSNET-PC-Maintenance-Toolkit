# Pruebas de los intérpretes del Repair Center (DISM, SFC/CBS.log, CHKDSK), de las checklists,
# de la comparación Before/After y del reporte. Se carga desde Run-Tests.ps1 (sección Unitarias)
# con Common/Http/Security/Actions ya cargados. Las salidas son copias de las reales de Windows (en/es).

Write-Section 'Repair Center: intérpretes'
. (Join-Path $Tk 'lib\Parsers.ps1')

function New-TestJob([string]$Action, $Params = $null, [string]$Id = $null) {
    return [ordered]@{ id = $Id; action = $Action; params = $Params; startedAt = (Get-ArsNowIso); cbsOffset = $null }
}

# ------------------------------------------------------------ DISM (/English)
$dismHead = "`r`nDeployment Image Servicing and Management tool`r`nVersion: 10.0.26100.1`r`n`r`nImage Version: 10.0.26100.2033`r`n`r`n"
$r = ConvertFrom-ArsOutput_Dism ($dismHead + "No component store corruption detected.`r`nThe operation completed successfully.`r`n") 0 (New-TestJob 'dism_checkhealth')
Assert-True ($r.status -eq 'PASS' -and @($r.findings | Where-Object { $_.status -eq 'INFO' }).Count -eq 1) 'DISM CheckHealth sano = PASS (+ alcance de CheckHealth)'
Assert-True ($r.findings[0].evidence -match 'Image Version 10\.0\.26100\.2033') 'DISM: la evidencia incluye exit code e Image Version'
$r = ConvertFrom-ArsOutput_Dism ($dismHead + "[==========================100.0%==========================] The component store is repairable.`r`nThe operation completed successfully.`r`n") 0 (New-TestJob 'dism_scanhealth')
Assert-True ($r.status -eq 'WARNING') 'DISM ScanHealth reparable = WARNING'
$r = ConvertFrom-ArsOutput_Dism ($dismHead + "[==========================100.0%==========================] The restore operation completed successfully.`r`nThe operation completed successfully.`r`n") 0 (New-TestJob 'dism_restorehealth')
Assert-True ($r.status -eq 'PASS' -and $r.findings[0].title -eq 'RestoreHealth completado') 'DISM RestoreHealth completado = PASS'
$r = ConvertFrom-ArsOutput_Dism ($dismHead + "[===========================84.9%=================         ]`r`n`r`nError: 0x800f081f`r`n`r`nThe source files could not be found.`r`nUse the ""Source"" option to specify the location of the files that are required to restore the feature.`r`n") -2146498529 (New-TestJob 'dism_restorehealth')
Assert-True ($r.status -eq 'FAIL' -and $r.findings[0].title -match '0x800f081f' -and $r.findings[0].detail -match '/Source') 'DISM 0x800f081f = FAIL con explicación y alternativa /Source'
Assert-True ($r.findings[0].evidence -match '0x800F081F') 'DISM: exit code negativo mostrado en hexadecimal'
$r = ConvertFrom-ArsOutput_Dism ($dismHead + "The component store cannot be repaired.`r`n") 0 (New-TestJob 'dism_scanhealth')
Assert-True ($r.status -eq 'FAIL') 'DISM component store no reparable = FAIL'
$r = ConvertFrom-ArsOutput_Dism "`r`nError: 740`r`n`r`nElevated permissions are required to run DISM.`r`nUse an elevated command prompt to complete these tasks.`r`n" 740 (New-TestJob 'dism_checkhealth')
Assert-True ($r.status -eq 'REQUIRES_ADMIN') 'DISM sin elevar (740) = REQUIRES_ADMIN'
$r = ConvertFrom-ArsOutput_Dism ($dismHead + "The restore operation completed successfully.`r`nThe operation completed successfully.`r`n") 3010 (New-TestJob 'dism_restorehealth')
Assert-True ($r.status -eq 'PASS' -and @($r.findings | Where-Object { $_.title -eq 'Reinicio necesario' }).Count -eq 1) 'DISM 3010 = PASS con aviso de reinicio'
$r = ConvertFrom-ArsOutput_Dism ($dismHead + "Error: 1726`r`n") 1726 (New-TestJob 'dism_scanhealth')
Assert-True ($r.status -eq 'FAIL' -and $r.summary -match '0x000006BE') 'DISM error no catalogado = FAIL con código'
$r = ConvertFrom-ArsOutput_Dism 'texto inesperado' 0 (New-TestJob 'dism_checkhealth')
Assert-True ($r.status -eq 'NOT_INTERPRETED') 'DISM salida desconocida = NOT_INTERPRETED (nunca PASS sin evidencia)'

# ------------------------------------------------------------ SFC (texto en/es + CBS.log [SR])
$ptmp = Join-Path ([IO.Path]::GetTempPath()) ('arsnet-ptest-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $ptmp -Force | Out-Null
$script:ArsJobsDir = Join-Path $ptmp 'jobs'
$script:ArsCbsLogPath = Join-Path $ptmp 'CBS.log'
$cbsPad = 'Info                  CSI    0000abcd'
function Add-TestCbs([string[]]$Lines, [datetime]$At = (Get-Date)) {
    $ts = $At.ToString('yyyy-MM-dd HH:mm:ss')
    [IO.File]::AppendAllText($script:ArsCbsLogPath, (($Lines | ForEach-Object { "$ts, $cbsPad $_" }) -join "`r`n") + "`r`n")
}
function ConvertTo-TestSfcOutput([string]$Text) {
    # sfc.exe escribe UTF-16 cuando se redirige: se reproduce el camino real (bytes → decodificador → parser).
    return (ConvertFrom-ArsOutputBytes ([Text.Encoding]::Unicode.GetBytes($Text)))
}
$sfcBegin = "`r`nBeginning system scan.  This process will take some time.`r`n`r`nBeginning verification phase of system scan.`r`nVerification 100% complete.`r`n`r`n"
Add-TestCbs @('[SR] Cannot repair member file [l:9]"viejo.dll" of Old-Component, version 10.0.1, arch amd64') ((Get-Date).AddHours(-2))

$job = New-TestJob 'sfc_scannow'; $job.cbsOffset = Get-ArsCbsLogLength
Add-TestCbs @('[SR] Verifying 100 components', '[SR] Beginning Verify and Repair transaction', '[SR] Verify complete')
$r = ConvertFrom-ArsOutput_Sfc (ConvertTo-TestSfcOutput ($sfcBegin + 'Windows Resource Protection did not find any integrity violations.')) 0 $job
Assert-True ($r.status -eq 'PASS' -and $r.findings[0].detail -match 'CBS\.log') 'SFC limpio (en) = PASS con evidencia de CBS.log'
Assert-True ($r.findings[0].evidence -match '0 sin reparar') 'SFC ignora líneas [SR] anteriores al análisis (desplazamiento de CBS.log)'

$job = New-TestJob 'sfc_scannow'; $job.cbsOffset = Get-ArsCbsLogLength
$r = ConvertFrom-ArsOutput_Sfc (ConvertTo-TestSfcOutput "`r`nIniciando examen del sistema. Este proceso tardará algún tiempo.`r`n`r`nProtección de recursos de Windows no encontró ninguna infracción de integridad.") 0 $job
Assert-True ($r.status -eq 'PASS') 'SFC limpio (es, UTF-16) = PASS'

$job = New-TestJob 'sfc_scannow' $null '20261211-100000-abcdef'; $job.cbsOffset = Get-ArsCbsLogLength
Add-TestCbs @('[SR] Verifying 100 components', '[SR] Repairing corrupted file \??\C:\WINDOWS\System32\foo.dll from store', '[SR] Repair complete')
$r = ConvertFrom-ArsOutput_Sfc (ConvertTo-TestSfcOutput ($sfcBegin + "Windows Resource Protection found corrupt files and successfully repaired them.`r`nFor online repairs, details are included in the CBS log file located at`r`nwindir\Logs\CBS\CBS.log.")) 0 $job
Assert-True ($r.status -eq 'WARNING' -and $r.summary -match 'Reinicia') 'SFC reparó archivos = WARNING (reiniciar y repetir)'
Assert-True (@($r.tables | Where-Object { @($_.rows | ForEach-Object { $_[0] }) -contains 'C:\WINDOWS\System32\foo.dll' }).Count -eq 1) 'SFC lista los archivos reparados desde CBS.log'
Assert-True ((@($r.files).Count -eq 1) -and (Test-Path -LiteralPath (Join-Path $script:ArsJobsDir '20261211-100000-abcdef\sfc-details.txt'))) 'SFC guarda sfc-details.txt con las líneas [SR]'

$job = New-TestJob 'sfc_scannow'; $job.cbsOffset = Get-ArsCbsLogLength
Add-TestCbs @('[SR] Cannot repair member file [l:12]"wbemcomn.dll" of Microsoft-Windows-WMI-Core, version 10.0.26100.1, arch amd64')
$r = ConvertFrom-ArsOutput_Sfc (ConvertTo-TestSfcOutput ($sfcBegin + 'Windows Resource Protection did not find any integrity violations.')) 0 $job
Assert-True ($r.status -eq 'FAIL' -and @($r.findings | Where-Object { $_.title -match 'Discrepancia' }).Count -eq 1) 'SFC: CBS.log prevalece sobre el texto de pantalla (FAIL + discrepancia)'
Assert-True (@($r.tables | Where-Object { @($_.rows | ForEach-Object { $_[0] }) -contains 'wbemcomn.dll' }).Count -eq 1) 'SFC lista los archivos sin reparar'

$job = New-TestJob 'sfc_scannow'; $job.cbsOffset = Get-ArsCbsLogLength
$r = ConvertFrom-ArsOutput_Sfc (ConvertTo-TestSfcOutput "`r`nProtección de recursos de Windows encontró archivos dañados, pero no pudo reparar algunos de ellos.") 0 $job
Assert-True ($r.status -eq 'FAIL') 'SFC sin reparar (es) = FAIL'
$r = ConvertFrom-ArsOutput_Sfc (ConvertTo-TestSfcOutput "`r`nProtección de recursos de Windows encontró archivos dañados y los reparó correctamente.") 0 $job
Assert-True ($r.status -eq 'WARNING') 'SFC reparado (es) = WARNING'
$r = ConvertFrom-ArsOutput_Sfc (ConvertTo-TestSfcOutput "`r`nYou must be an administrator running a console session in order to`r`nuse the sfc utility.") 1 $job
Assert-True ($r.status -eq 'REQUIRES_ADMIN') 'SFC sin elevar = REQUIRES_ADMIN'
$r = ConvertFrom-ArsOutput_Sfc (ConvertTo-TestSfcOutput "`r`nWindows Resource Protection could not perform the requested operation.") 1 $job
Assert-True ($r.status -eq 'FAIL' -and $r.summary -match 'no pudo realizar') 'SFC no pudo realizar la operación = FAIL'
$r = ConvertFrom-ArsOutput_Sfc (ConvertTo-TestSfcOutput "`r`nThere is a system repair pending which requires reboot to complete.") 1 $job
Assert-True ($r.status -eq 'WARNING' -and $r.findings[0].title -match 'pendiente') 'SFC con reparación pendiente = WARNING (reiniciar)'
$r = ConvertFrom-ArsOutput_Sfc 'salida irreconocible' 0 $job
Assert-True ($r.status -eq 'NOT_INTERPRETED') 'SFC sin evidencia = NOT_INTERPRETED (nunca PASS sin evidencia)'

# CBS.log rotado durante el análisis: se lee desde el principio y se filtra por fecha.
[IO.File]::WriteAllText($script:ArsCbsLogPath, '')
Add-TestCbs @('[SR] Cannot repair member file [l:9]"viejo.dll" of Old-Component') ((Get-Date).AddHours(-3))
Add-TestCbs @('[SR] Verifying 50 components', '[SR] Verify complete')
$job = New-TestJob 'sfc_scannow'; $job.cbsOffset = 999999999
$r = ConvertFrom-ArsOutput_Sfc '' 0 $job
Assert-True ($r.status -eq 'PASS') 'SFC con CBS.log rotado: lee desde el inicio y descarta líneas antiguas'
$script:ArsCbsLogPath = Join-Path $ptmp 'no-existe.log'
$r = ConvertFrom-ArsOutput_Sfc '' 0 $job
Assert-True ($r.status -eq 'NOT_INTERPRETED') 'SFC sin CBS.log ni texto = NOT_INTERPRETED'
$script:ArsCbsLogPath = $null
$script:ArsJobsDir = $null

# ------------------------------------------------------------ CHKDSK /scan (exit code)
$r = ConvertFrom-ArsOutput_Chkdsk "The type of the file system is NTFS.`r`nStage 1: Examining basic file system structure ...`r`nWindows has scanned the file system and found no problems.`r`nNo further action is required." 0 (New-TestJob 'chkdsk_scan' @{ drive = 'C' })
Assert-True ($r.status -eq 'PASS' -and $r.findings[0].detail -match 'SMART') 'CHKDSK exit 0 = PASS (aclara que no sustituye SMART)'
$r = ConvertFrom-ArsOutput_Chkdsk "El tipo del sistema de archivos es NTFS.`r`nWindows ha examinado el sistema de archivos sin encontrar problemas." 0 (New-TestJob 'chkdsk_scan' @{ drive = 'D' })
Assert-True ($r.status -eq 'PASS' -and $r.summary -match 'D:') 'CHKDSK (es) exit 0 = PASS en la unidad indicada'
$r = ConvertFrom-ArsOutput_Chkdsk 'Windows has made corrections to the file system.' 1 (New-TestJob 'chkdsk_scan' @{ drive = 'C' })
Assert-True ($r.status -eq 'WARNING') 'CHKDSK exit 1 = WARNING (errores corregidos)'
$r = ConvertFrom-ArsOutput_Chkdsk "Windows has scanned the file system and found problems.`r`nRun CHKDSK with the /spotfix option to fix these." 3 (New-TestJob 'chkdsk_scan' @{ drive = 'C' })
Assert-True ($r.status -eq 'FAIL' -and $r.findings[0].detail -match '/spotfix') 'CHKDSK exit 3 = FAIL con paso manual /spotfix'
$r = ConvertFrom-ArsOutput_Chkdsk 'Access Denied as you do not have sufficient privileges or the disk may be locked by another process.' 3 (New-TestJob 'chkdsk_scan' @{ drive = 'C' })
Assert-True ($r.status -eq 'REQUIRES_ADMIN') 'CHKDSK sin elevar = REQUIRES_ADMIN'
$r = ConvertFrom-ArsOutput_Chkdsk '' 42 (New-TestJob 'chkdsk_scan' @{ drive = 'C' })
Assert-True ($r.status -eq 'FAIL') 'CHKDSK exit code no documentado = FAIL'

# ------------------------------------------------------------ Checklists y perfiles
Write-Section 'Sesiones: checklists, Before/After y reporte'
if ($null -eq $script:ArsRoutes) { $script:ArsRoutes = @{} }
. (Join-Path $Tk 'lib\Sessions.ps1')
. (Join-Path $Tk 'lib\Report.ps1')

$knownHints = @('space', 'reboot', 'antivirus', 'startup', 'reliability', 'repairs', 'cpuram', 'disks', 'network', 'events', 'updates', 'devices', 'battery', 'cleanup', 'temps')
$seen = @{}
$badItems = New-Object System.Collections.ArrayList
foreach ($k in $script:ArsChecklists.Keys) {
    foreach ($it in $script:ArsChecklists[$k].items) {
        $key = "$k/$($it.id)"
        if ($seen.ContainsKey($it.id)) { [void]$badItems.Add("$key duplicado") }
        $seen[$it.id] = $true
        if ($it.id -notmatch '^[a-z0-9_]{2,40}$') { [void]$badItems.Add("$key id no válido") }
        if ($it.action -and -not ($script:ArsActionIndex.ContainsKey($it.action) -and $script:ArsActionIndex[$it.action].mode -eq 'O')) { [void]$badItems.Add("$key acción $($it.action) inexistente o no es de tipo O") }
        if ($it.hint -and $knownHints -notcontains $it.hint) { [void]$badItems.Add("$key hint $($it.hint) desconocido") }
    }
}
Assert-True ($badItems.Count -eq 0) 'Ítems de checklist válidos (ids únicos, solo abren herramientas O, hints conocidos)' ($badItems -join '; ')
$counts = @($script:ArsChecklists.quick.items.Count, $script:ArsChecklists.final.items.Count)
Assert-True ($counts[0] -eq 10 -and $counts[1] -eq 10) 'Quick Verification y Final Verification tienen 10 ítems'
$badProfiles = @($script:ArsProfiles.Keys | Where-Object { @($script:ArsProfiles[$_].lists | Where-Object { -not $script:ArsChecklists.Contains($_) }).Count -gt 0 })
Assert-True ($badProfiles.Count -eq 0) 'Los perfiles solo usan checklists existentes' ($badProfiles -join ', ')
Assert-True ('S20261211-101500-ab12' -match $script:ArsSessionIdPattern -and 'S2026..\x' -notmatch $script:ArsSessionIdPattern) 'Patrón de id de sesión'
Assert-True ('PC-01_ab' -match $script:ArsEquipoIdPattern -and '..\x' -notmatch $script:ArsEquipoIdPattern -and '-PC' -notmatch $script:ArsEquipoIdPattern) 'Patrón de id de equipo (sin rutas)'
Assert-True ((Test-ArsValidSerial 'PF3ABC12') -and -not (Test-ArsValidSerial 'To be filled by O.E.M.') -and -not (Test-ArsValidSerial 'Default string')) 'Serial de BIOS genérico descartado'
Assert-True ((Get-ArsCleanText ("a`tb" + [char]7 + "c`r`nd") 10 -SingleLine) -eq 'a bc d') 'Texto libre sin caracteres de control'
Assert-True ((Get-ArsCleanText ('x' * 50) 10).Length -eq 10) 'Texto libre recortado a su máximo'

# ------------------------------------------------------------ Before / After
function New-TestMetrics($Free, $Pct, $Startup, $Pending, $Boot, $Ram, $Cpu) {
    return [ordered]@{
        capturedAt = (Get-ArsNowIso); osName = 'Windows 11 Pro'; osDisplayVersion = '25H2'; osBuild = '26300'; computerName = 'PC-TEST'
        manufacturer = 'ACME'; model = 'Book 14'; biosSerial = 'ABC123'; cpuName = 'Test CPU'; cpuCores = 4; cpuLogical = 8; ramTotalGB = 16
        sysDrive = 'C:'; sysDriveSizeGB = 237.5; sysDriveFreeGB = $Free; sysDriveFreePct = $Pct; startupCount = $Startup
        pendingReboot = [ordered]@{ pending = $Pending; reasons = @() }; lastBoot = $Boot; ramUsedPct = $Ram; cpuLoadPct = $Cpu
        antivirus = [ordered]@{ available = $true; active = 'Norton 360'; activeUpToDate = $true }; firewall = [ordered]@{ allEnabled = $true }
        reliability = [ordered]@{ value = 5.2 }
    }
}
function New-TestSession($After) {
    $s = [ordered]@{
        id = 'S20261211-101500-ab12'; equipoId = 'PC-TEST-ABC123'; state = 'OPEN'; profile = 'basic'; technician = 'Técnico <b>Uno</b>'
        reason = 'Lento & con "errores"'; clientName = 'Cliente <script>alert(1)</script>'; clientContact = ''
        notes = "Línea 1`nNota <img src=x onerror=alert(1)>"; openedAt = '2026-12-11T10:15:00-05:00'; closedAt = $null
        authorization = [ordered]@{ granted = $true; at = '2026-12-11T10:16:00-05:00'; note = 'Orden de servicio 15' }
        openedBy = [ordered]@{ computer = 'PC-TEST' }
        machine = $null; tools = @([ordered]@{ action = 'open_taskmgr'; title = 'Task Manager'; at = '2026-12-11T10:20:00-05:00' })
        before = [ordered]@{ jobId = 'x'; state = 'COMPLETED'; status = 'WARNING'; capturedAt = '2026-12-11T10:15:20-05:00'; metrics = (New-TestMetrics 20.0 8.4 12 $true '2026-12-10T08:00:00-05:00' 70 30); findings = @([ordered]@{ status = 'WARNING'; title = 'Poco espacio'; detail = ''; evidence = '' }) }
        after = $After
        checklists = [ordered]@{ quick = [ordered]@{ q_space = [ordered]@{ state = 'done'; note = 'ok' } }; final = [ordered]@{ f_dismsfc = [ordered]@{ state = 'issue'; note = 'SFC <pendiente>' } } }
        actions = @([ordered]@{ jobId = 'j1'; action = 'sfc_scannow'; title = 'SFC /scannow'; mode = 'M'; category = 'repair'; state = 'COMPLETED'; resultStatus = 'WARNING'; summary = 'SFC reparó archivos'; startedAt = '2026-12-11T10:30:00-05:00'; durationSec = 600; exitCode = 0; findings = @([ordered]@{ status = 'PASS'; title = 'Archivos reparados'; detail = 'x'; evidence = '<evidencia>' }) })
        report = $null
    }
    # Igual que una sesión leída de disco (PSCustomObject, fechas como texto).
    return ((ConvertTo-ArsJson $s) | ConvertFrom-Json)
}
$afterOk = [ordered]@{ jobId = 'y'; state = 'COMPLETED'; status = 'PASS'; capturedAt = '2026-12-11T11:40:00-05:00'; metrics = (New-TestMetrics 23.4 9.9 10 $false '2026-12-11T11:00:00-05:00' 40 5); findings = @() }
$S = New-TestSession $afterOk
$cmp = Get-ArsSessionComparison $S
Assert-True ($null -ne $cmp -and $cmp.freedGB -eq 3.4 -and $cmp.rebooted) 'Before/After: espacio liberado y reinicio detectados'
$row = { param($label) @($cmp.rows | Where-Object { $_.label -like "$label*" })[0] }
Assert-True ((& $row 'Espacio libre').status -eq 'PASS' -and (& $row 'Startup Items').status -eq 'PASS') 'Before/After: mejoras medibles marcadas como PASS'
Assert-True (-not (& $row 'RAM en uso').comparable -and -not (& $row 'CPU').comparable -and -not (& $row 'Reliability').comparable) 'Before/After: RAM, CPU y Reliability no se usan como comparables'
Assert-True ((& $row 'RAM en uso').status -eq 'INFO' -and (& $row 'RAM en uso').note -match 'reinicio') 'Before/After: RAM tras reinicio se marca como no comparable'
$S2 = New-TestSession ([ordered]@{ jobId = 'y'; state = 'COMPLETED'; status = 'PASS'; capturedAt = '2026-12-11T11:40:00-05:00'; metrics = (New-TestMetrics 20.2 8.5 12 $true '2026-12-10T08:00:00-05:00' 30 2); findings = @() })
$cmp2 = Get-ArsSessionComparison $S2
Assert-True ((@($cmp2.rows | Where-Object { $_.label -like 'Espacio libre*' })[0]).status -eq 'INFO' -and -not $cmp2.rebooted -and $cmp2.summary -notmatch 'liberaron') 'Before/After: +0,2 GB no se presenta como mejora'
Assert-True ($null -eq (Get-ArsSessionComparison (New-TestSession $null))) 'Before/After: sin After no hay comparación'
$hints = Get-ArsChecklistHints $S
Assert-True ($hints.space.text -match '^After' -and $hints.repairs.status -eq 'WARNING') 'Evidencia de checklist: usa el After y el último SFC'
$prog = Get-ArsChecklistProgress $S
Assert-True ($prog.quick.done -eq 1 -and $prog.final.issue -eq 1 -and $prog.quick.pending -eq 9) 'Progreso de checklists por estado'
$sum = Get-ArsSessionSummary $S
Assert-True ($sum.checklistDone -eq 2 -and $sum.checklistTotal -eq 35) 'Resumen: cuenta solo las checklists del perfil (Basic = 35 ítems)' "$($sum.checklistDone) / $($sum.checklistTotal)"

# ------------------------------------------------------------ Reporte HTML
$script:ArsConfig = [pscustomobject]@{ company = [pscustomobject]@{ name = 'ARSNET'; slogan = 'Soporte <técnico>'; phone = ''; email = ''; website = ''; address = '' } }
$script:ArsRoot = $Tk
$script:ArsVersion = '1.1.0-test'
$html = Get-ArsSessionReportHtml $S
Assert-True ($html -notmatch '<script' -and $html -notmatch '<img src=x' -and $html -notmatch '<b>Uno') 'Reporte: los datos se escapan (sin HTML inyectado)'
Assert-True ($html -match '&lt;script&gt;alert\(1\)&lt;/script&gt;' -and $html -match 'Lento &amp; con &quot;errores&quot;') 'Reporte: texto del cliente codificado con HtmlEncode'
Assert-True ($html -match 'src="data:image/svg\+xml;base64,' -and $html -notmatch '(src|href)="https?:') 'Reporte autocontenido (logo en data URI, sin recursos externos)'
Assert-True (([regex]::Matches($html, 'No ejecutado en esta sesión')).Count -eq 5) 'Reporte: los pasos de reparación no ejecutados figuran como "No ejecutado"'
Assert-True ($html -match 'L(í|&#237;)nea 1<br>Nota' -and $html -match 'no sustituye un backup') 'Reporte: observaciones con saltos de línea y aviso de backup'
Assert-True ($html -match 'SFC &lt;pendiente&gt;' -and $html -match 'Pendientes y recomendaciones') 'Reporte: los ítems con problema aparecen como pendientes'
Assert-True ($html -match '>2 / 35<' -and $html -notmatch 'Physical Cleaning') 'Reporte: solo checklists del perfil o con actividad'
$script:ArsEquiposDir = Join-Path $ptmp 'equipos'
$rep = New-ArsSessionReport $S
$expBase = 'ARSNET_PC-TEST-ABC123_' + (ConvertTo-ArsDateTime $S.openedAt).ToString('yyyyMMdd-HHmm')
Assert-True ($rep.Base -eq $expBase -and $rep.Html -eq "equipos/PC-TEST-ABC123/S20261211-101500-ab12/$expBase.html" -and (Test-Path -LiteralPath $rep.Path)) 'Reporte: nombre y ruta del archivo' "$($rep.Base) · $($rep.Html)"
Assert-True ($rep.Base -match '^ARSNET_[A-Za-z0-9_-]{1,80}$') 'Reporte: el nombre cumple el patrón del parámetro de report_pdf'
$bytes = [IO.File]::ReadAllBytes($rep.Path)
Assert-True ($bytes[0] -ne 0xEF -and [Text.Encoding]::UTF8.GetString($bytes) -match 'charset="utf-8"') 'Reporte: UTF-8 declarado en la página'

Remove-Item -LiteralPath $ptmp -Recurse -Force -ErrorAction SilentlyContinue

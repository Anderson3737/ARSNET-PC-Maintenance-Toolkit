# Pruebas de la lógica de diagnóstico de la Fase 3 (funciones puras con datos simulados): eventos, BSOD, seguridad,
# Windows Update, red, hardware, batería, inicio, software y PC lento. Se carga desde Run-Tests.ps1 (Unitarias),
# después de Parser.Tests.ps1 (Sessions.ps1 ya cargado).

Write-Section 'Diagnóstico: lógica pura'
foreach ($n in @('System', 'Events', 'Security', 'Update', 'Network', 'Hardware', 'Software', 'Performance')) { . (Join-Path $Tk "actions\Diag.$n.ps1") }

function New-TestEvent([datetime]$Time, [string]$Provider, [int]$Id, [int]$Level = 2, $Props = @(), $Data = $null, [string]$Log = 'System') {
    return [pscustomobject]@{ Time = $Time; Provider = $Provider; Id = $Id; Level = $Level; Log = $Log; Props = @($Props); Data = $Data; Message = "Evento $Provider $Id" }
}
function Get-TestFinding($R, [string]$Pattern) { return @($R.findings | Where-Object { $_.title -match $Pattern }) }

# ------------------------------------------------------------ Event Log Analyzer
$now = Get-Date
$det = @{}
foreach ($d in $script:ArsEventDetectors) { $det[$d.id] = @() }
$r = Complete-ArsResult (Get-ArsEventAnalysis 7 $det @())
Assert-True ($r.status -eq 'PASS' -and @($r.findings | Where-Object { $_.status -eq 'PASS' }).Count -eq 4) 'Eventos: sin eventos = PASS en las 4 áreas críticas'
Assert-True ($r.metrics.hints.events.status -eq 'PASS' -and $r.metrics.days -eq 7) 'Eventos: hint PASS y días en las métricas'

$det['kernel-power'] = @(
    (New-TestEvent $now.AddDays(-1) 'Microsoft-Windows-Kernel-Power' 41 1 @('0') @{ BugcheckCode = '0'; PowerButtonTimestamp = '133000000000000000' }),
    (New-TestEvent $now.AddDays(-2) 'Microsoft-Windows-Kernel-Power' 41 1 @('209') @{ BugcheckCode = '209'; PowerButtonTimestamp = '0' }))
$det['service'] = @(
    (New-TestEvent $now.AddHours(-3) 'Service Control Manager' 7009 2 @('45000', 'wesp')),
    (New-TestEvent $now.AddHours(-4) 'Service Control Manager' 7011 2 @('30000', 'wesp')),
    (New-TestEvent $now.AddHours(-5) 'Service Control Manager' 7026 2 @("SymNetS`r`nBHDrvx64")))
$det['app-crash'] = @((New-TestEvent $now.AddHours(-1) 'Application Error' 1000 2 @('app.exe') $null 'Application'))
$gen = @(
    (New-TestEvent $now.AddHours(-1) 'Microsoft-Windows-DistributedCOM' 10016 2),
    (New-TestEvent $now.AddHours(-2) 'Microsoft-Windows-DistributedCOM' 10016 2),
    (New-TestEvent $now.AddHours(-2) 'Application Error' 1000 2 @() $null 'Application'))
$r = Complete-ArsResult (Get-ArsEventAnalysis 7 $det $gen)
$kp = @(Get-TestFinding $r 'Kernel-Power 41')
Assert-True ($r.status -eq 'FAIL' -and $kp.Count -eq 1 -and $kp[0].status -eq 'FAIL') 'Eventos: Kernel-Power 41 = FAIL'
Assert-True ($kp[0].evidence -match '1 con código BugCheck' -and $kp[0].evidence -match '1 con el botón de encendido') 'Eventos: Kernel-Power distingue BugCheck y botón de encendido' $kp[0].evidence
$sv = @(Get-TestFinding $r 'Service Control Manager')
Assert-True ($sv.Count -eq 1 -and $sv[0].status -eq 'WARNING' -and $sv[0].evidence -match 'wesp ×2' -and $sv[0].evidence -match 'SymNetS ×1' -and $sv[0].evidence -match 'BHDrvx64 ×1' -and $sv[0].evidence -notmatch '45000') 'Eventos: nombre del servicio correcto en 7009/7011 y listas de 7026 separadas' $sv[0].evidence
$ac = @(Get-TestFinding $r 'Application Error 1000')
Assert-True ($ac.Count -eq 1 -and $ac[0].status -eq 'INFO') 'Eventos: un solo cierre de aplicación (por debajo de minCount) = INFO'
Assert-True (@(Get-TestFinding $r 'Sin apagados').Count -eq 0 -and @(Get-TestFinding $r 'Sin errores de disco').Count -eq 1) 'Eventos: PASS solo en las áreas sin eventos'
$grp = @($r.tables | Where-Object { $_.title -match 'agrupados' })[0]
$dcom = @($grp.rows | Where-Object { $_[1] -eq 'Microsoft-Windows-DistributedCOM' })
Assert-True ($dcom.Count -eq 1 -and $dcom[0][4] -eq 2 -and $dcom[0][8] -match 'Habitual') 'Eventos: agrupado por Provider + ID con nota de ruido conocido (DCOM 10016)'
Assert-True (@($r.tables | Where-Object { $_.title -match 'Cronología' }).Count -eq 1) 'Eventos: cronología por día'
$det = @{}; foreach ($d in $script:ArsEventDetectors) { $det[$d.id] = @() }
$det['whea'] = @((New-TestEvent $now 'Microsoft-Windows-WHEA-Logger' 19 3))
Assert-True (@(Get-TestFinding (Get-ArsEventAnalysis 1 $det @()) 'WHEA')[0].status -eq 'WARNING') 'Eventos: WHEA corregido (advertencia) = WARNING'
$det['whea'] = @((New-TestEvent $now 'Microsoft-Windows-WHEA-Logger' 18 2))
Assert-True (@(Get-TestFinding (Get-ArsEventAnalysis 1 $det @()) 'WHEA')[0].status -eq 'FAIL') 'Eventos: WHEA fatal (error) = FAIL'

# ------------------------------------------------------------ BSOD
$cfg = @{ enabled = 7; type = 'Automatic memory dump'; minidumpDir = 'C:\Windows\Minidump' }
$r = Complete-ArsResult (Get-ArsBsodAnalysis @() @() @() $cfg $false 90)
Assert-True ($r.status -eq 'PASS' -and $r.metrics.bsodCount -eq 0) 'BSOD: sin pantallas azules = PASS'
$bug = @(
    (New-TestEvent $now.AddDays(-3) 'Microsoft-Windows-WER-SystemErrorReporting' 1001 2 @('0x000000d1 (0x0000000000000000, 0x0000000000000002)', 'C:\Windows\Minidump\120126-1.dmp')),
    (New-TestEvent $now.AddDays(-5) 'Microsoft-Windows-WER-SystemErrorReporting' 1001 2 @('0x000000d1 (0x1, 0x2)', '')))
$kpe = @(
    (New-TestEvent $now.AddDays(-3).AddMinutes(-2) 'Microsoft-Windows-Kernel-Power' 41 1 @('209') @{ BugcheckCode = '209' }),
    (New-TestEvent $now.AddDays(-10) 'Microsoft-Windows-Kernel-Power' 41 1 @('80') @{ BugcheckCode = '80' }))
$dumps = @(@{ name = '120126-1.dmp'; time = $now.AddDays(-3); sizeKB = 512 })
$r = Complete-ArsResult (Get-ArsBsodAnalysis $bug $kpe $dumps $cfg $false 90)
Assert-True ($r.status -eq 'FAIL' -and $r.metrics.bsodCount -eq 3) 'BSOD: 2 BugCheck + 1 Kernel-Power con código no duplicado = 3' "bsodCount=$($r.metrics.bsodCount)"
Assert-True (@(Get-TestFinding $r 'Código repetido: 0x000000D1').Count -eq 1) 'BSOD: código repetido detectado (0xD1)'
Assert-True (@($r.tables | Where-Object { $_.title -match 'no causa raíz' }).Count -eq 1) 'BSOD: la tabla aclara que es orientativo, no causa raíz'
$r = Get-ArsBsodAnalysis @() @() @() @{ enabled = 0; type = 'Ninguno'; minidumpDir = 'C:\Windows\Minidump' } $true 90
Assert-True (@(Get-TestFinding $r 'no guarda volcados')[0].status -eq 'WARNING' -and @($r.findings | Where-Object { $_.status -eq 'REQUIRES_ADMIN' }).Count -eq 1) 'BSOD: volcados desactivados = WARNING; carpeta sin permiso = REQUIRES_ADMIN'

# ------------------------------------------------------------ Antivirus y BitLocker
function Test-AvRules($Av, $Def) { $x = New-ArsResult; Add-ArsAntivirusFindings $x $Av $Def; return (Complete-ArsResult $x) }
$defOk = @{ mode = 'Normal'; realTime = $true; signatureAgeDays = 0; signatureVersion = '1.0'; quickScanAgeDays = 2; tamper = $true }
$avDef = @{ available = $true; active = 'Windows Defender'; activeUpToDate = $true; products = @(@{ name = 'Windows Defender'; enabled = $true; upToDate = $true }) }
Assert-True ((Test-AvRules $avDef $defOk).status -eq 'PASS') 'Antivirus: Defender activo y al día = PASS'
Assert-True ((Test-AvRules @{ available = $true; products = @(@{ name = 'X AV'; enabled = $false; upToDate = $true }) } $null).status -eq 'FAIL') 'Antivirus: ninguno activo = FAIL'
$two = @{ available = $true; active = 'A'; activeUpToDate = $true; products = @(@{ name = 'Norton 360'; enabled = $true; upToDate = $true }, @{ name = 'Avast'; enabled = $true; upToDate = $true }) }
Assert-True (@(Get-TestFinding (Test-AvRules $two $null) 'Más de un antivirus')[0].status -eq 'WARNING') 'Antivirus: dos de terceros activos = WARNING'
$d = $defOk.Clone(); $d.realTime = $false
Assert-True ((Test-AvRules $avDef $d).status -eq 'FAIL') 'Defender sin tiempo real = FAIL'
$d = $defOk.Clone(); $d.signatureAgeDays = 5
Assert-True ((Test-AvRules $avDef $d).status -eq 'WARNING') 'Defender: firmas de 5 días = WARNING'
$d = $defOk.Clone(); $d.signatureAgeDays = 9
Assert-True ((Test-AvRules $avDef $d).status -eq 'FAIL') 'Defender: firmas de 9 días = FAIL'
$d = $defOk.Clone(); $d.quickScanAgeDays = $null; $d.tamper = $false
$x = Test-AvRules $avDef $d
Assert-True ($x.status -eq 'PASS' -and @(Get-TestFinding $x 'Quick Scan').Count -eq 1 -and @(Get-TestFinding $x 'Tamper').Count -eq 1) 'Defender: sin Quick Scan y Tamper off = INFO (no FAIL)'
$x = Test-AvRules @{ available = $true; active = 'Norton 360'; activeUpToDate = $true; products = @(@{ name = 'Norton 360'; enabled = $true; upToDate = $true }) } @{ mode = 'Passive' }
Assert-True ($x.status -eq 'PASS' -and @(Get-TestFinding $x 'modo Passive').Count -eq 1) 'Defender en modo pasivo con AV de terceros = INFO, sin reglas de firmas'
Assert-True ((Get-ArsBitLockerShellText 1) -eq 'Activado' -and (Get-ArsBitLockerShellText 8) -match 'probable' -and $null -eq (Get-ArsBitLockerShellText 'x')) 'BitLocker (Shell): códigos conocidos; el 8 se marca como probable'

# ------------------------------------------------------------ Windows Update
$s = Get-ArsWindowsSupport 19045 'Professional' ([datetime]'2026-12-12')
Assert-True ($s.status -eq 'WARNING' -and $s.detail -match 'ESU') 'Soporte: Windows 10 22H2 vencido = WARNING con ESU'
$s = Get-ArsWindowsSupport 19044 'EnterpriseS' ([datetime]'2026-12-12')
Assert-True ($s.family -eq 'LTSC' -and $s.status -eq 'INFO') 'Soporte: LTSC 2021 a menos de 120 días del fin = INFO'
$s = Get-ArsWindowsSupport 26200 'Professional' ([datetime]'2026-12-12')
Assert-True ($s.status -eq 'PASS') 'Soporte: Windows 11 25H2 = PASS'
$s = Get-ArsWindowsSupport 22631 'Enterprise' ([datetime]'2026-05-01')
Assert-True ($s.family -eq 'Enterprise/Education' -and $s.status -eq 'PASS') 'Soporte: 23H2 Enterprise usa la fecha de Enterprise'
$s = Get-ArsWindowsSupport 26300 'Professional' ([datetime]'2026-12-12')
Assert-True (-not $s.known -and $s.status -eq 'INFO') 'Soporte: build desconocida (Insider) = INFO, no WARNING'
Assert-True ((ConvertTo-ArsHResultHex -2146498489) -eq '0x800F0847' -and (ConvertTo-ArsHResultHex 0) -eq '0x00000000') 'HRESULT negativo convertido a hexadecimal'
$k1 = Get-ArsWuKey 'Security Intelligence Update for Microsoft Defender Antivirus - KB2267602 (Version 1.465.12.0)'
$k2 = Get-ArsWuKey 'Security Intelligence Update for Microsoft Defender Antivirus - KB2267602 (Version 1.465.64.0)'
Assert-True ($k1.kb -eq 'KB2267602' -and $k1.title -eq $k2.title) 'WU: misma clave para firmas de Defender de distinta versión'
$c1 = Get-ArsWuKey '2026-11 Cumulative Update for Windows 11 (KB5050001)'
$c2 = Get-ArsWuKey '2026-12 Cumulative Update for Windows 11 (KB5050099)'
Assert-True ($c1.title -eq $c2.title -and $c1.kb -ne $c2.kb) 'WU: misma clave para la acumulativa de otro mes'
$t0 = [datetime]'2026-12-12'
$hist = @(
    @{ date = $t0.AddDays(-5); title = 'Security Intelligence Update for Microsoft Defender Antivirus - KB2267602 (Version 1.1.0.0)'; resultCode = 4; operation = 1; hresult = -2147024891 },
    @{ date = $t0.AddDays(-4); title = 'Security Intelligence Update for Microsoft Defender Antivirus - KB2267602 (Version 1.2.0.0)'; resultCode = 2; operation = 1; hresult = 0 },
    @{ date = $t0.AddDays(-3); title = '2026-12 Cumulative Update for .NET Framework (KB5137299)'; resultCode = 4; operation = 1; hresult = -2146498489 },
    @{ date = $t0.AddDays(-60); title = 'Old (KB1111111)'; resultCode = 4; operation = 1; hresult = 0 },
    @{ date = $t0.AddDays(-2); title = 'Uninstall (KB2222222)'; resultCode = 4; operation = 2; hresult = 0 })
$fails = Get-ArsWuFailures $hist $t0 30
$pend = @($fails | Where-Object { -not $_.resolved })
Assert-True ($fails.Count -eq 2 -and $pend.Count -eq 1 -and $pend[0].hresult -eq '0x800F0847') 'WU: fallo resuelto después no cuenta; fuera de plazo y desinstalaciones se ignoran' "fallos=$($fails.Count) pendientes=$($pend.Count)"
Assert-True ((Get-ArsUpdateAgeStatus 10) -eq 'PASS' -and (Get-ArsUpdateAgeStatus 50) -eq 'WARNING' -and (Get-ArsUpdateAgeStatus 95) -eq 'FAIL' -and (Get-ArsUpdateAgeStatus $null) -eq 'NOT_AVAILABLE') 'WU: umbrales de días desde la última actualización (45/90)'

# ------------------------------------------------------------ Red (cadena con pruebas simuladas)
function New-TestNet([hashtable]$Over = @{}) {
    $t = @{ GatewayPing = { param($g) 3 }; InternetPing = { 15 }; InternetTcp = { $true }; Dns = { @{ ok = $true; ms = 12 } }; Http = { 'ok' }; Https = { 'ok' } }
    foreach ($k in $Over.Keys) { $t[$k] = $Over[$k] }
    return $t
}
function New-TestAdapter([string[]]$Ip = @('192.168.1.20'), [string[]]$Gw = @('192.168.1.1'), $Dhcp = $true, [string]$Status = 'Up') {
    return @{ name = 'Wi-Fi'; description = 'Test'; type = 'Wireless80211'; status = $Status; virtual = $false; ipv4 = $Ip; gateways = $Gw; dns = @('192.168.1.1'); dhcp = $Dhcp; speedMbps = 866 }
}
$c = Test-ArsNetworkChain @(New-TestAdapter) (New-TestNet)
Assert-True ($null -eq $c.failedLayer -and @($c.layers).Count -eq 7 -and @($c.layers | Where-Object { $_.status -ne 'PASS' }).Count -eq 0) 'Red: cadena completa = 7 capas PASS'
$c = Test-ArsNetworkChain @(New-TestAdapter -Status 'Down') (New-TestNet)
Assert-True ($c.failedLayer -eq 'Adaptador' -and @($c.layers | Where-Object { $_.status -eq 'NOT_TESTED' }).Count -eq 6) 'Red: sin adaptador conectado = falla Adaptador, el resto NOT_TESTED'
$c = Test-ArsNetworkChain @(New-TestAdapter -Ip @('169.254.10.5') -Gw @()) (New-TestNet)
Assert-True ($c.failedLayer -eq 'Dirección IP' -and $c.dhcpProblem) 'Red: IP APIPA con DHCP = problema de DHCP'
$c = Test-ArsNetworkChain @(New-TestAdapter -Ip @('169.254.10.5') -Gw @() -Dhcp $false) (New-TestNet)
Assert-True ($c.failedLayer -eq 'Dirección IP' -and -not $c.dhcpProblem) 'Red: APIPA sin DHCP no ofrece renovar'
$c = Test-ArsNetworkChain @(New-TestAdapter) (New-TestNet @{ GatewayPing = { param($g) $null } })
Assert-True ($null -eq $c.failedLayer -and @($c.layers | Where-Object { $_.layer -eq 'Puerta de enlace' })[0].status -eq 'WARNING') 'Red: gateway sin ping pero con Internet = WARNING, no fallo'
$c = Test-ArsNetworkChain @(New-TestAdapter) (New-TestNet @{ GatewayPing = { param($g) $null }; InternetPing = { $null }; InternetTcp = { $false } })
Assert-True ($c.failedLayer -eq 'Puerta de enlace') 'Red: ni gateway ni Internet = falla Puerta de enlace'
$c = Test-ArsNetworkChain @(New-TestAdapter) (New-TestNet @{ InternetPing = { $null }; InternetTcp = { $true } })
Assert-True ($null -eq $c.failedLayer) 'Red: ping bloqueado pero TCP 443 correcto = Internet OK'
$c = Test-ArsNetworkChain @(New-TestAdapter) (New-TestNet @{ Dns = { @{ ok = $false } } })
Assert-True ($c.failedLayer -eq 'DNS' -and @($c.layers | Where-Object { $_.layer -eq 'HTTPS' })[0].status -eq 'NOT_TESTED') 'Red: DNS caído = falla DNS y no se prueba HTTPS'
$c = Test-ArsNetworkChain @(New-TestAdapter) (New-TestNet @{ Http = { 'captive' }; Https = { 'trust' } })
Assert-True ($c.failedLayer -eq 'HTTPS' -and @($c.layers | Where-Object { $_.layer -eq 'HTTP' })[0].status -eq 'WARNING') 'Red: portal cautivo = WARNING; error de certificado = falla HTTPS'

# ------------------------------------------------------------ Hardware y batería
Assert-True ((Get-ArsPnpErrorStatus 10) -eq 'WARNING' -and (Get-ArsPnpErrorStatus 22) -eq 'INFO' -and (Get-ArsPnpErrorStatus 45) -eq 'INFO' -and (Get-ArsPnpErrorStatus 0) -eq 'PASS') 'Device Manager: código 10 = WARNING; deshabilitado/desconectado = INFO'
$sm = Get-ArsDiskSmartFindings @{ Wear = 96; ReadErrorsUncorrected = 0; WriteErrorsUncorrected = 0; Temperature = 40 }
Assert-True ($sm.Count -eq 1 -and $sm[0][0] -eq 'FAIL') 'SMART: desgaste 96 % = FAIL'
$sm = Get-ArsDiskSmartFindings @{ Wear = 82; ReadErrorsUncorrected = 3; WriteErrorsUncorrected = 0; Temperature = 72 }
Assert-True ($sm.Count -eq 3 -and @($sm | Where-Object { $_[0] -eq 'WARNING' }).Count -eq 3) 'SMART: desgaste 82 %, errores no corregidos y 72 °C = 3 WARNING'
Assert-True ((Get-ArsDiskSmartFindings @{ Wear = 5; Temperature = 35 }).Count -eq 0 -and (Get-ArsDiskSmartFindings $null).Count -eq 0) 'SMART: disco sano o sin datos = sin hallazgos'
$b = Get-ArsBatteryHealth 72000 60000
Assert-True ($b.status -eq 'PASS' -and $b.pct -eq 83.3) 'Batería: 83,3 % = PASS'
Assert-True ((Get-ArsBatteryHealth 72000 50000).status -eq 'WARNING' -and (Get-ArsBatteryHealth 72000 30000).status -eq 'FAIL') 'Batería: 69 % = WARNING, 42 % = FAIL'
Assert-True ((Get-ArsBatteryHealth 0 50000).status -eq 'NOT_AVAILABLE' -and (Get-ArsBatteryHealth $null $null).status -eq 'NOT_AVAILABLE') 'Batería: sin capacidad de diseño = NOT_AVAILABLE'

# ------------------------------------------------------------ Inicio y software
$cp = Get-ArsCommandPath '"C:\Program Files\App\app.exe" --tray'
Assert-True ($cp.Path -eq 'C:\Program Files\App\app.exe' -and $cp.Args -eq '--tray') 'Comando de inicio: ruta entre comillas y argumentos'
$cp = Get-ArsCommandPath 'C:\Program Files\App Two\run.exe /min'
Assert-True ($cp.Path -eq 'C:\Program Files\App Two\run.exe' -and $cp.Args -eq '/min') 'Comando de inicio: ruta con espacios sin comillas'
$cp = Get-ArsCommandPath '%windir%\system32\wscript.exe //B "C:\x\y.vbs"'
Assert-True ($cp.Host -eq 'wscript' -and $cp.Path -like '*\wscript.exe' -and $cp.Args -match 'y\.vbs') 'Comando de inicio: intérprete de scripts detectado' "host=$($cp.Host) path=$($cp.Path)"
Assert-True ((Get-ArsStartupApprovedState ([byte[]](3, 0, 0))) -eq 'disabled' -and (Get-ArsStartupApprovedState ([byte[]](2, 0, 0))) -eq 'enabled' -and (Get-ArsStartupApprovedState $null) -eq 'enabled') 'StartupApproved: byte impar = deshabilitado'
Assert-True ((Get-ArsStartupReview @{ enabled = $true; path = 'C:\a.exe'; exists = $true; signature = 'Valid' }).status -eq 'PASS') 'Inicio: firmado y válido = PASS'
Assert-True ((Get-ArsStartupReview @{ enabled = $true; path = 'C:\a.exe'; exists = $false; signature = '' }).note -match 'huérfana') 'Inicio: archivo inexistente = entrada huérfana'
Assert-True ((Get-ArsStartupReview @{ enabled = $true; path = 'C:\Users\u\AppData\Local\Temp\x.exe'; exists = $true; signature = 'Valid' }).status -eq 'WARNING') 'Inicio: ejecutable en Temp = WARNING'
Assert-True ((Get-ArsStartupReview @{ enabled = $true; path = 'C:\a.exe'; exists = $true; signature = 'HashMismatch' }).status -eq 'FAIL') 'Inicio: firma alterada = FAIL'
Assert-True ((Get-ArsStartupReview @{ enabled = $false; path = 'C:\a.exe'; exists = $true; signature = 'NotSigned' }).status -eq 'INFO') 'Inicio: entrada deshabilitada = INFO'
Assert-True ((Get-ArsStartupReview @{ enabled = $true; path = 'C:\a.exe'; exists = $true; signature = 'NotSigned'; host = 'powershell' }).status -eq 'WARNING') 'Inicio: lanzado por PowerShell = WARNING'
Assert-True ((Get-ArsSoftwareFlags 'Advanced SystemCare 17' 'IObit') -contains 'pup') 'Software: optimizador marcado'
Assert-True ((Get-ArsSoftwareFlags 'AnyDesk' 'AnyDesk Software GmbH') -contains 'remote') 'Software: acceso remoto marcado'
Assert-True ((Get-ArsSoftwareFlags 'Adobe Flash Player 32 NPAPI' 'Adobe') -contains 'eol') 'Software: sin soporte (Flash) marcado'
Assert-True ((Get-ArsSoftwareFlags 'Microsoft Edge' 'Microsoft Corporation').Count -eq 0 -and (Get-ArsSoftwareFlags 'Microsoft Office 2016' 'Microsoft').Count -eq 0) 'Software: programas normales sin marcas'

# ------------------------------------------------------------ PC lento
$before = @(@{ pid = 10; name = 'chrome'; cpu = 10.0; ws = 200MB; priv = 150MB; io = 0 }, @{ pid = 11; name = 'chrome'; cpu = 5.0; ws = 100MB; priv = 80MB; io = 0 }, @{ pid = 12; name = 'idle'; cpu = 1.0; ws = 1MB; priv = 1MB; io = 0 })
$after = @(@{ pid = 10; name = 'chrome'; cpu = 14.0; ws = 210MB; priv = 150MB; io = 10MB }, @{ pid = 11; name = 'chrome'; cpu = 6.0; ws = 100MB; priv = 80MB; io = 0 }, @{ pid = 12; name = 'idle'; cpu = 1.0; ws = 1MB; priv = 1MB; io = 0 }, @{ pid = 13; name = 'new'; cpu = 50.0; ws = 1MB; priv = 1MB; io = 0 })
$u = Get-ArsProcessUsage $before $after 5 2
$ch = @($u | Where-Object { $_.name -eq 'chrome' })[0]
Assert-True ($ch.count -eq 2 -and $ch.cpuPct -eq 50 -and $ch.memMB -eq 310 -and $ch.ioMBs -eq 2) 'PC lento: CPU, memoria y E/S agregadas por nombre (5 s CPU en 5 s con 2 lógicos = 50 %)' "cpu=$($ch.cpuPct) mem=$($ch.memMB) io=$($ch.ioMBs)"
Assert-True (@($u | Where-Object { $_.name -eq 'new' })[0].cpuPct -eq 0) 'PC lento: un proceso nuevo no suma su CPU acumulada'
$m = @{ cpuLoad = 92; logical = 8; ramUsedPct = 95; ramTotalGB = 16; diskActivePct = 30; diskLatencyMs = 5; systemMedia = 'SSD'; sysFreePct = 40; startupEnabled = 20; processes = @([pscustomobject]@{ name = 'msmpeng'; cpuPct = 30; memMB = 300; count = 1 }) }
$f = Get-ArsSlowPcFindings $m 'cpu'
Assert-True (@($f | Where-Object { $_[0] -eq 'WARNING' -and $_[1] -match 'CPU muy ocupada' }).Count -eq 1 -and @($f | Where-Object { $_[1] -match 'msmpeng' -and $_[2] -match 'Defender' }).Count -eq 1) 'PC lento (CPU): CPU alta y proceso conocido explicado'
Assert-True (@($f | Where-Object { $_[1] -match 'Memoria' }).Count -eq 0) 'PC lento (CPU): no evalúa memoria'
$f = Get-ArsSlowPcFindings $m 'general'
Assert-True (@($f | Where-Object { $_[1] -match 'Memoria casi llena' }).Count -eq 1 -and @($f | Where-Object { $_[1] -match 'Muchos programas al inicio' }).Count -eq 1) 'PC lento (general): memoria llena y demasiados programas al inicio'
$f = Get-ArsSlowPcFindings @{ diskActivePct = 98; systemMedia = 'HDD'; sysFreePct = 5; sysDrive = 'C:'; processes = @() } 'disk'
Assert-True (@($f | Where-Object { $_[0] -eq 'WARNING' }).Count -eq 3) 'PC lento (disco): disco saturado, HDD y poco espacio = 3 WARNING'
$f = Get-ArsSlowPcFindings @{ cpuLoad = 70; cpuFreqPct = 40; processes = @() } 'heat'
Assert-True (@($f | Where-Object { $_[1] -match 'por debajo de su frecuencia' }).Count -eq 1 -and @($f | Where-Object { $_[1] -match 'no disponibles sin herramienta' }).Count -eq 1) 'PC lento (calor): limitación de frecuencia y aviso de temperaturas no disponibles'
$ns = Get-ArsSlowPcNextSteps 'disk'
Assert-True (@($ns | Where-Object { -not $script:ArsActionIndex.ContainsKey($_.action) }).Count -eq 0 -and $ns.Count -ge 2) 'PC lento: los siguientes pasos apuntan a acciones existentes'
foreach ($sym in @('general', 'cpu', 'ram', 'boot', 'heat')) {
    Assert-True (@((Get-ArsSlowPcNextSteps $sym) | Where-Object { -not $script:ArsActionIndex.ContainsKey($_.action) }).Count -eq 0) "PC lento: siguientes pasos válidos ($sym)"
}

# ------------------------------------------------------------ Sesión: hallazgos guardados
$fs = @(@{ status = 'PASS'; title = 'a' }, @{ status = 'INFO'; title = 'b' }, @{ status = 'WARNING'; title = 'c' }, @{ status = 'FAIL'; title = 'd' }, @{ status = 'WARNING'; title = 'e' })
$sel = @(Select-ArsSessionFindings $fs 3)
Assert-True ($sel.Count -eq 3 -and $sel[0].title -eq 'd' -and $sel[1].title -eq 'c' -and $sel[2].title -eq 'e') 'Sesión: se guardan los hallazgos más graves primero, en orden estable'
$diagItems = @($script:ArsChecklists.Values | ForEach-Object { $_.items } | Where-Object { $_.diag })
Assert-True ($diagItems.Count -ge 8 -and @($diagItems | Where-Object { -not $script:ArsActionIndex.ContainsKey($_.diag) }).Count -eq 0) 'Checklists: los botones "Analizar" apuntan a diagnósticos existentes'
Assert-True ($script:ArsChecklists.Contains('registry') -and @($script:ArsChecklists['registry'].items).Count -eq 8) 'Checklist Registry Maintenance (8 pasos)'

# ARSNET - Security Center: antivirus (Defender o de terceros), Firewall, UAC, Secure Boot, TPM y BitLocker.
# Solo lectura, salvo las acciones de Defender (Quick Scan y firmas), que son M y requieren administrador.
# ARSNET nunca desactiva ni reconfigura la protección.

$script:ArsMpNever = [uint32]4294967295

function Get-ArsDefenderState {
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if (-not $mp -or -not $mp.AMRunningMode) { return $null }
        $qs = $mp.QuickScanAge; $fs = $mp.FullScanAge
        return [ordered]@{
            mode             = [string]$mp.AMRunningMode
            realTime         = [bool]$mp.RealTimeProtectionEnabled
            behavior         = [bool]$mp.BehaviorMonitorEnabled
            tamper           = $mp.IsTamperProtected
            signatureAgeDays = $mp.AntivirusSignatureAge
            signatureVersion = [string]$mp.AntivirusSignatureVersion
            signatureUpdated = (ConvertTo-ArsIso $mp.AntivirusSignatureLastUpdated)
            quickScanAgeDays = $(if ($null -eq $qs -or [uint32]$qs -eq $script:ArsMpNever) { $null } else { [int]$qs })
            fullScanAgeDays  = $(if ($null -eq $fs -or [uint32]$fs -eq $script:ArsMpNever) { $null } else { [int]$fs })
            engineVersion    = [string]$mp.AMEngineVersion
            productVersion   = [string]$mp.AMProductVersion
        }
    } catch { return $null }
}

# Reglas del antivirus (datos de Security Center + Defender). Pura: se prueba con datos simulados.
function Add-ArsAntivirusFindings($R, $Av, $Def) {
    if (-not $Av.available) {
        Add-ArsFinding $R 'NOT_AVAILABLE' 'Windows Security Center no responde' 'Normal en Windows Server. Verifica el antivirus manualmente.' 'root/SecurityCenter2'
    } else {
        $enabled = @($Av.products | Where-Object { $_.enabled })
        $names = ($Av.products | ForEach-Object { "$($_.name) [$(if ($_.enabled) { 'activo' } else { 'inactivo' }), $(if ($_.upToDate) { 'al día' } else { 'desactualizado' })]" }) -join ' · '
        if ($enabled.Count -eq 0) {
            Add-ArsFinding $R 'FAIL' 'Ningún antivirus activo' 'Activa Microsoft Defender o el antivirus instalado (Windows Security > Virus & threat protection). ARSNET nunca desactiva la protección.' $names
        } else {
            if ($Av.activeUpToDate) { Add-ArsFinding $R 'PASS' "Antivirus activo: $($Av.active)" 'Definiciones al día según Windows Security Center.' $names }
            else { Add-ArsFinding $R 'WARNING' "Definiciones desactualizadas según Security Center: $($Av.active)" 'Actualiza el antivirus. Algunos antivirus de terceros informan este estado de forma imprecisa: confírmalo en el propio producto.' $names }
            $thirdParty = @($enabled | Where-Object { $_.name -notmatch 'Windows Defender|Microsoft Defender' })
            if ($thirdParty.Count -ge 2) {
                Add-ArsFinding $R 'WARNING' 'Más de un antivirus de terceros activo' 'Dos antivirus en tiempo real a la vez causan lentitud y conflictos. Deja uno (con autorización del cliente).' (($thirdParty | ForEach-Object { $_.name }) -join ', ')
            }
        }
    }
    if ($Def) {
        $mode = [string]$Def.mode
        if ($mode -eq 'Normal') {
            if (-not $Def.realTime) { Add-ArsFinding $R 'FAIL' 'Microsoft Defender sin protección en tiempo real' 'Actívala en Windows Security > Virus & threat protection > Manage settings. Si está gestionada por la empresa, consulta a TI.' 'RealTimeProtectionEnabled = False' }
            $age = $Def.signatureAgeDays
            if ($null -ne $age) {
                $ev = "Firmas $($Def.signatureVersion) · antigüedad $age día(s) · umbral WARNING > 3, FAIL > 7"
                if ([int]$age -gt 7) { Add-ArsFinding $R 'FAIL' 'Firmas de Defender muy antiguas' 'Actualiza las firmas (acción "Actualizar firmas de Defender" o Windows Update) y comprueba la conexión.' $ev }
                elseif ([int]$age -gt 3) { Add-ArsFinding $R 'WARNING' 'Firmas de Defender desactualizadas' 'Actualiza las firmas de Defender.' $ev }
                else { Add-ArsFinding $R 'PASS' 'Firmas de Defender al día' '' $ev }
            }
            if ($null -eq $Def.quickScanAgeDays) { Add-ArsFinding $R 'INFO' 'Defender no registra ningún Quick Scan' 'Conviene ejecutar un Quick Scan durante el mantenimiento.' '' }
            elseif ($Def.quickScanAgeDays -gt 14) { Add-ArsFinding $R 'INFO' "Último Quick Scan hace $($Def.quickScanAgeDays) días" 'Conviene ejecutar un Quick Scan durante el mantenimiento.' 'Referencia: > 14 días' }
            if ($Def.tamper -eq $false) { Add-ArsFinding $R 'INFO' 'Tamper Protection desactivado' 'Protege la configuración de Defender frente a cambios de malware. Actívalo en Windows Security si el equipo no lo gestiona la empresa.' 'IsTamperProtected = False' }
        } elseif ($mode) {
            Add-ArsFinding $R 'INFO' "Microsoft Defender en modo $mode" 'Otro antivirus protege el equipo y Defender queda en segundo plano. Es lo esperado con un antivirus de terceros.' "AMRunningMode = $mode"
        }
    }
}

# System.Volume.BitLockerProtection (Explorer, sin administrador). Microsoft no documenta esta propiedad: los valores
# vienen de la interfaz de Explorer y se muestran como orientativos (se confirman con Get-BitLockerVolume como admin).
function Get-ArsBitLockerShellText($Code) {
    $map = @{ 1 = 'Activado'; 2 = 'Desactivado'; 3 = 'Cifrando'; 4 = 'Descifrando'; 5 = 'Protección suspendida'; 6 = 'Activado (bloqueado)'; 8 = 'Waiting for activation (probable: cifrado sin protectores activos)' }
    $n = 0
    if (-not [int]::TryParse([string]$Code, [ref]$n)) { return $null }
    return $map[$n]
}

function Get-ArsTpmInfo {
    $out = [ordered]@{ present = $null; version = $null; ready = $null; source = '' }
    if ($script:ArsIsAdmin) {
        try {
            $t = Get-Tpm -ErrorAction Stop
            $out.present = [bool]$t.TpmPresent; $out.ready = [bool]$t.TpmReady; $out.source = 'Get-Tpm'
            try {
                $w = Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop
                if ($w.SpecVersion) { $out.version = ([string]$w.SpecVersion).Split(',')[0].Trim() }
            } catch { }
        } catch { }
    }
    if ($null -eq $out.present) {
        try {
            $dev = @(Get-CimInstance Win32_PnPEntity -Filter "PNPClass='SecurityDevices'" -ErrorAction Stop | Where-Object { $_.Name -match 'Trusted Platform Module' })
            $out.source = 'Device Manager'
            $out.present = ($dev.Count -gt 0)
            if ($dev.Count) {
                $m = [regex]::Match([string]$dev[0].Name, '(\d\.\d)')
                if ($m.Success) { $out.version = $m.Groups[1].Value }
                $out.ready = ([int]$dev[0].ConfigManagerErrorCode -eq 0)
            }
        } catch { }
    }
    return $out
}

function Invoke-DiagSecurity($Params, $JobDir) {
    $r = New-ArsResult
    $av = Get-ArsAntivirusInfo
    $def = Get-ArsDefenderState
    Add-ArsAntivirusFindings $r $av $def

    # Firewall
    $fw = Get-ArsFirewallInfo
    if ($null -ne $fw.allEnabled) {
        $ev = ($fw.profiles | ForEach-Object { "$($_.name)=$(if ($_.enabled) { 'On' } else { 'Off' })" }) -join ', '
        if ($fw.thirdParty) { $ev += " · Firewall de terceros: $($fw.thirdParty)" }
        if ($fw.allEnabled) { Add-ArsFinding $r 'PASS' 'Windows Firewall activo en todos los perfiles' '' $ev }
        elseif ($fw.thirdParty) { Add-ArsFinding $r 'INFO' 'Windows Firewall desactivado en algún perfil' 'Hay un firewall de terceros registrado. Verifica que esté activo.' $ev }
        else { Add-ArsFinding $r 'WARNING' 'Windows Firewall desactivado en algún perfil' 'Actívalo en Windows Security > Firewall & network protection, salvo justificación documentada.' $ev }
    }

    # Servicios de seguridad (solo lectura)
    $svcRows = New-Object System.Collections.ArrayList
    $svcList = @(@('mpssvc', 'Windows Defender Firewall', 'FAIL'), @('wscsvc', 'Security Center', 'WARNING'), @('SecurityHealthService', 'Windows Security Service', 'WARNING'))
    if ($def -and $def.mode -eq 'Normal') { $svcList += , @('WinDefend', 'Microsoft Defender Antivirus Service', 'FAIL') }
    foreach ($s in $svcList) {
        try {
            $svc = Get-Service -Name $s[0] -ErrorAction Stop
            $st = [string]$svc.Status
            $ok = ($st -eq 'Running')
            [void]$svcRows.Add(@($s[1], $s[0], $st, [string]$svc.StartType, $(if ($ok) { 'PASS' } else { $s[2] })))
            if (-not $ok) { Add-ArsFinding $r $s[2] "Servicio $($s[1]) no está en ejecución" 'ARSNET no cambia servicios de seguridad. Revisa si un programa lo desactivó o si hay malware; reinicia el equipo y vuelve a comprobarlo.' "$($s[0]): $st / $($svc.StartType)" }
        } catch { [void]$svcRows.Add(@($s[1], $s[0], 'No encontrado', '', 'INFO')) }
    }
    if ($svcRows.Count) { Add-ArsTable $r 'Servicios de seguridad' @('Servicio', 'Nombre', 'Estado actual', 'Inicio', 'Estado') $svcRows }

    # UAC
    try {
        $p = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction Stop
        if ([int]$p.EnableLUA -eq 0) { Add-ArsFinding $r 'FAIL' 'UAC (User Account Control) desactivado' 'Cualquier programa obtiene permisos de administrador sin aviso. Actívalo (requiere reinicio) con autorización del cliente.' 'EnableLUA = 0' }
        elseif ([int]$p.ConsentPromptBehaviorAdmin -eq 0) { Add-ArsFinding $r 'WARNING' 'UAC eleva sin preguntar a los administradores' 'Sube el nivel de UAC al valor por defecto (Notify me only when apps try to make changes).' 'ConsentPromptBehaviorAdmin = 0' }
        else { Add-ArsFinding $r 'PASS' 'UAC activo' '' "EnableLUA = 1 · ConsentPromptBehaviorAdmin = $($p.ConsentPromptBehaviorAdmin)" }
    } catch { }

    # Secure Boot / firmware
    $fwType = [Environment]::GetEnvironmentVariable('firmware_type')
    $sb = $null
    try { $sb = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction Stop).UEFISecureBootEnabled } catch { }
    if ($fwType -eq 'Legacy') {
        Add-ArsFinding $r 'INFO' 'Arranque en modo BIOS heredado (Legacy/CSM)' 'Secure Boot no está disponible en este modo. Windows 11 requiere UEFI con Secure Boot capable. Cambiar a UEFI exige convertir el disco a GPT (MBR2GPT): es una intervención planificada, no de mantenimiento.' "firmware_type = $fwType"
    } elseif ($null -ne $sb) {
        if ([int]$sb -eq 1) { Add-ArsFinding $r 'PASS' 'Secure Boot activado' '' "UEFI · UEFISecureBootEnabled = 1" }
        else { Add-ArsFinding $r 'WARNING' 'Secure Boot desactivado' 'Actívalo en la configuración UEFI del equipo si el cliente no usa un sistema que lo impida. Protege contra bootkits.' 'UEFISecureBootEnabled = 0' }
    } else {
        Add-ArsFinding $r 'NOT_AVAILABLE' 'No se pudo leer el estado de Secure Boot' '' "firmware_type = $fwType"
    }

    # TPM
    $tpm = Get-ArsTpmInfo
    if ($tpm.present -eq $true) {
        $v = $(if ($tpm.version) { " $($tpm.version)" } else { '' })
        if ($tpm.ready -eq $false) { Add-ArsFinding $r 'WARNING' "TPM$v presente pero no está listo" 'Revisa el TPM en tpm.msc o en la configuración UEFI.' "Fuente: $($tpm.source)" }
        else { Add-ArsFinding $r 'PASS' "TPM$v presente" '' "Fuente: $($tpm.source)" }
    } elseif ($tpm.present -eq $false) {
        Add-ArsFinding $r 'WARNING' 'No se detecta TPM' 'Puede estar desactivado en la UEFI (Intel PTT / AMD fTPM). Windows 11 y BitLocker lo necesitan.' "Fuente: $($tpm.source)"
    }

    # BitLocker
    $sysDrive = $env:SystemDrive
    $blDone = $false
    if ($script:ArsIsAdmin) {
        try {
            $rows = New-Object System.Collections.ArrayList
            foreach ($v in @(Get-BitLockerVolume -ErrorAction Stop)) {
                $kp = @($v.KeyProtector | ForEach-Object { [string]$_.KeyProtectorType }) -join ', '
                [void]$rows.Add(@($v.MountPoint, [string]$v.VolumeStatus, [string]$v.ProtectionStatus, "$($v.EncryptionPercentage) %", $kp))
                if ($v.MountPoint -eq $sysDrive) {
                    $on = ([string]$v.ProtectionStatus -eq 'On')
                    $hasRecovery = ($kp -match 'RecoveryPassword')
                    if ($on) { Add-ArsFinding $r 'INFO' "BitLocker activo en $sysDrive" 'Antes de actualizar BIOS/UEFI, cambiar hardware o la placa, ten a mano la clave de recuperación (cuenta Microsoft del cliente: aka.ms/myrecoverykey, o la empresa).' "VolumeStatus $($v.VolumeStatus) · protectores: $kp" }
                    else { Add-ArsFinding $r 'INFO' "BitLocker no protege $sysDrive" 'Si el equipo es portátil y guarda datos sensibles, valora activarlo con el cliente (guardando la clave de recuperación).' "VolumeStatus $($v.VolumeStatus) · ProtectionStatus $($v.ProtectionStatus)" }
                    if ($on -and -not $hasRecovery) { Add-ArsFinding $r 'WARNING' 'BitLocker sin contraseña de recuperación' 'Sin Recovery Password, un cambio de hardware puede dejar los datos inaccesibles. Añádela y guárdala con el cliente.' "Protectores: $kp" }
                }
            }
            if ($rows.Count) { Add-ArsTable $r 'BitLocker' @('Unidad', 'Volumen', 'Protección', 'Cifrado', 'Protectores') $rows }
            $blDone = $true
        } catch { }
    }
    if (-not $blDone) {
        $code = $null
        try { $code = (New-Object -ComObject Shell.Application).NameSpace($sysDrive).Self.ExtendedProperty('System.Volume.BitLockerProtection') } catch { }
        $txt = Get-ArsBitLockerShellText $code
        if ($txt) { Add-ArsFinding $r 'INFO' "BitLocker en $sysDrive según Explorer: $txt" 'Confírmalo con ARSNET como administrador (protectores y clave de recuperación). Antes de actualizar BIOS o cambiar hardware, ten a mano la clave de recuperación.' "System.Volume.BitLockerProtection = $code" }
        else { Add-ArsFinding $r 'REQUIRES_ADMIN' 'Estado de BitLocker: requiere administrador' 'Ejecuta ARSNET como administrador para ver el cifrado y los protectores.' $(if ($null -ne $code) { "Explorer devuelve el código $code" } else { '' }) }
    }

    # Amenazas recientes de Defender
    if ($def) {
        try {
            $since = (Get-Date).AddDays(-30)
            $threats = @{}
            foreach ($t in @(Get-MpThreat -ErrorAction Stop)) { $threats[[string]$t.ThreatID] = $t }
            $det = @(Get-MpThreatDetection -ErrorAction Stop | Where-Object { $_.InitialDetectionTime -ge $since } | Sort-Object InitialDetectionTime -Descending)
            if ($det.Count) {
                $rows = New-Object System.Collections.ArrayList
                $failed = 0
                foreach ($d in $det | Select-Object -First 30) {
                    $t = $threats[[string]$d.ThreatID]
                    $name = $(if ($t) { [string]$t.ThreatName } else { "ThreatID $($d.ThreatID)" })
                    if (-not $d.ActionSuccess) { $failed++ }
                    $res = @($d.Resources | Select-Object -First 1) -join ''
                    [void]$rows.Add(@((ConvertTo-ArsIso $d.InitialDetectionTime), $name, $(if ($d.ActionSuccess) { 'PASS' } else { 'FAIL' }), [string]$d.ThreatStatusID, $res))
                }
                Add-ArsTable $r 'Detecciones de Microsoft Defender (30 días)' @('Fecha', 'Amenaza', 'Estado', 'ThreatStatusID', 'Recurso') $rows
                if ($failed) { Add-ArsFinding $r 'FAIL' "$failed detección(es) de Defender sin resolver" 'Abre Windows Security > Protection history y aplica la acción recomendada; después ejecuta un Quick Scan o un Full Scan.' "$($det.Count) detecciones en 30 días" }
                else { Add-ArsFinding $r 'WARNING' "$($det.Count) amenaza(s) detectada(s) y neutralizada(s) en 30 días" 'Revisa el origen con el cliente (descargas, USB, correo) y ejecuta un Quick Scan.' 'Protection history de Microsoft Defender' }
            } elseif ($def.mode -eq 'Normal') {
                Add-ArsFinding $r 'PASS' 'Sin detecciones de Defender en 30 días' '' 'Get-MpThreatDetection'
            }
        } catch { }
    }

    $info = New-Object System.Collections.ArrayList
    [void]$info.Add(@('Antivirus activo', $(if ($av.active) { $av.active } else { '—' })))
    if ($def) {
        [void]$info.Add(@('Defender', "Modo $($def.mode) · tiempo real $(if ($def.realTime) { 'Sí' } else { 'No' }) · motor $($def.engineVersion)"))
        [void]$info.Add(@('Firmas de Defender', "$($def.signatureVersion) · actualizadas $(Format-ArsDate $def.signatureUpdated)"))
        [void]$info.Add(@('Último Quick Scan', $(if ($null -ne $def.quickScanAgeDays) { "hace $($def.quickScanAgeDays) día(s)" } else { 'nunca' })))
    }
    [void]$info.Add(@('Firmware', $(if ($fwType) { $fwType } else { '—' })))
    [void]$info.Add(@('TPM', $(if ($tpm.present) { "Sí $($tpm.version) ($($tpm.source))" } elseif ($tpm.present -eq $false) { 'No detectado' } else { '—' })))
    Add-ArsTable $r 'Resumen de seguridad' @('Elemento', 'Valor') $info

    $worst = 'PASS'
    if (@($r.findings | Where-Object { $_.status -eq 'FAIL' }).Count) { $worst = 'FAIL' } elseif (@($r.findings | Where-Object { $_.status -eq 'WARNING' }).Count) { $worst = 'WARNING' }
    $r.metrics.defenderMode = $(if ($def) { [string]$def.mode } else { '' })
    $r.metrics.hints = [ordered]@{ antivirus =[ordered]@{ status = $worst; text = "Seguridad: $(if ($av.active) { $av.active } else { 'sin antivirus activo' }) · $(@($r.findings | Where-Object { $_.status -eq 'FAIL' }).Count) FAIL · $(@($r.findings | Where-Object { $_.status -eq 'WARNING' }).Count) WARNING" } }
    $nFail = @($r.findings | Where-Object { $_.status -eq 'FAIL' }).Count
    $nWarn = @($r.findings | Where-Object { $_.status -eq 'WARNING' }).Count
    $r.summary = "Antivirus: $(if ($av.active) { $av.active } else { 'ninguno activo' })" + $(if ($nFail -or $nWarn) { " · $nFail fallo(s) · $nWarn aviso(s)" } else { ' · sin fallos ni avisos' })
    return $r
}

# ------------------------------------------------------------ Acciones de Defender (M, administrador)

function Test-ArsDefenderActive {
    $def = Get-ArsDefenderState
    return ($def -and $def.mode -eq 'Normal')
}

function Invoke-DiagDefenderQuickScan($Params, $JobDir) {
    if (-not (Test-ArsDefenderActive)) {
        $r = New-ArsResult 'NOT_AVAILABLE' 'Microsoft Defender no es el antivirus activo: usa el análisis del antivirus instalado.'
        Add-ArsFinding $r 'NOT_AVAILABLE' 'Defender no está en modo activo' 'Con un antivirus de terceros, Defender queda en modo pasivo o desactivado. ARSNET no lo cambia.' ''
        return $r
    }
    $start = Get-Date
    Write-ArsProgress '[ARSNET] Microsoft Defender Quick Scan en curso (suele tardar de 5 a 15 minutos)…'
    try { Start-MpScan -ScanType QuickScan -ErrorAction Stop }
    catch {
        $r = New-ArsResult 'FAIL' "El Quick Scan no se completó: $($_.Exception.Message)"
        Add-ArsFinding $r 'FAIL' 'Error de Start-MpScan' 'Comprueba en Windows Security si hay otro análisis en curso o si la empresa gestiona Defender.' $_.Exception.Message
        return $r
    }
    $mins = [Math]::Round(((Get-Date) - $start).TotalMinutes, 1)
    $det = @()
    try { $det = @(Get-MpThreatDetection -ErrorAction Stop | Where-Object { $_.InitialDetectionTime -ge $start.AddMinutes(-1) }) } catch { }
    if ($det.Count -eq 0) {
        $r = New-ArsResult 'PASS' "Quick Scan completado sin amenazas ($mins min)."
        Add-ArsFinding $r 'PASS' 'Quick Scan sin amenazas' 'Un Quick Scan revisa las ubicaciones habituales del malware. Si hay síntomas, valora un Full Scan o Microsoft Defender Offline scan.' "Duración $mins min"
        return $r
    }
    $failed = @($det | Where-Object { -not $_.ActionSuccess }).Count
    $r = New-ArsResult
    if ($failed) { Add-ArsFinding $r 'FAIL' "$failed amenaza(s) sin resolver" 'Abre Windows Security > Protection history y aplica la acción recomendada. Valora Microsoft Defender Offline scan.' "$($det.Count) detecciones" }
    else { Add-ArsFinding $r 'WARNING' "$($det.Count) amenaza(s) detectada(s) y neutralizada(s)" 'Revisa el origen con el cliente y repite el análisis.' "Duración $mins min" }
    $rows = @($det | ForEach-Object { , @((ConvertTo-ArsIso $_.InitialDetectionTime), [string]$_.ThreatID, $(if ($_.ActionSuccess) { 'PASS' } else { 'FAIL' }), (@($_.Resources | Select-Object -First 1) -join '')) })
    Add-ArsTable $r 'Detecciones' @('Fecha', 'ThreatID', 'Estado', 'Recurso') $rows
    return $r
}

function Invoke-DiagDefenderUpdate($Params, $JobDir) {
    if (-not (Test-ArsDefenderActive)) {
        $r = New-ArsResult 'NOT_AVAILABLE' 'Microsoft Defender no es el antivirus activo: actualiza el antivirus instalado desde su propia consola.'
        Add-ArsFinding $r 'NOT_AVAILABLE' 'Defender no está en modo activo' '' ''
        return $r
    }
    $before = Get-ArsDefenderState
    Write-ArsProgress "[ARSNET] Firmas actuales: $($before.signatureVersion). Actualizando…"
    try { Update-MpSignature -ErrorAction Stop }
    catch {
        $r = New-ArsResult 'FAIL' "No se pudieron actualizar las firmas: $($_.Exception.Message)"
        Add-ArsFinding $r 'FAIL' 'Error de Update-MpSignature' 'Comprueba la conexión a Internet, el proxy o si la empresa distribuye las firmas por WSUS/Intune.' $_.Exception.Message
        return $r
    }
    $after = Get-ArsDefenderState
    if ($after.signatureVersion -ne $before.signatureVersion) {
        $r = New-ArsResult 'PASS' "Firmas actualizadas: $($before.signatureVersion) → $($after.signatureVersion)."
        Add-ArsFinding $r 'PASS' 'Firmas de Defender actualizadas' '' "Antes $($before.signatureVersion) · ahora $($after.signatureVersion)"
    } else {
        $r = New-ArsResult 'PASS' "Las firmas ya estaban al día ($($after.signatureVersion))."
        Add-ArsFinding $r 'PASS' 'Firmas de Defender al día' '' "Versión $($after.signatureVersion) · antigüedad $($after.signatureAgeDays) día(s)"
    }
    return $r
}

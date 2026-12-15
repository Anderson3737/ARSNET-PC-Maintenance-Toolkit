# ARSNET - catálogo (allowlist) de acciones. NADA fuera de esta lista puede ejecutarse.
#
# mode:  R = lectura / diagnóstico   M = modifica Windows   O = abre una herramienta de Windows
# kind:  worker = diagnóstico PowerShell en proceso hijo (handler en actions\Diag.*.ps1)
#        exe    = ejecutable de System32 con argumentos fijos; la salida la interpreta un parser
#        open   = abre una herramienta o URI de Windows (Start-Process)
# params: esquema de parámetros permitidos { nombre = @{ pattern = '^regex$'; default = 'valor' } }

$script:ArsActions = @(
    # ------------------------------------------------------------ Dashboard
    @{ id = 'system_snapshot'; title = 'Snapshot del sistema'; category = 'dashboard'; mode = 'R'; kind = 'worker'
        handler = 'SystemSnapshot'; timeoutSec = 180
        description = 'Lee Windows edition/build, CPU, RAM, disco del sistema, uptime, Startup Items, Reliability Index, reinicio pendiente, antivirus y Firewall.' }

    # ------------------------------------------------------------ Repair Center (orden recomendado)
    @{ id = 'repair_precheck'; title = 'Pre-check de reparación'; category = 'repair'; mode = 'R'; kind = 'worker'
        handler = 'RepairPrecheck'; timeoutSec = 120
        description = 'Comprueba privilegios, reinicio pendiente, espacio libre, alimentación, servicios necesarios (TrustedInstaller, Windows Update) y System Protection antes de reparar.' }
    @{ id = 'restore_point_list'; title = 'Ver Restore Points'; category = 'repair'; mode = 'R'; kind = 'worker'
        handler = 'RestorePointList'; timeoutSec = 120; requiresAdmin = $true
        description = 'Lista los puntos de restauración existentes y el estado de System Protection.' }
    @{ id = 'restore_point_create'; title = 'Crear Restore Point'; category = 'repair'; mode = 'M'; kind = 'worker'
        handler = 'RestorePointCreate'; timeoutSec = 900; requiresAdmin = $true
        impact = 'Crea un punto de restauración del sistema (usa espacio reservado por System Protection). Windows no crea uno nuevo si ya existe uno de las últimas 24 h. No sustituye un backup de archivos.'
        description = 'Checkpoint-Computer -RestorePointType MODIFY_SETTINGS y verificación posterior de que el punto existe.' }
    @{ id = 'dism_checkhealth'; title = 'DISM CheckHealth'; category = 'repair'; mode = 'R'; kind = 'exe'
        file = 'dism.exe'; args = '/English /Online /Cleanup-Image /CheckHealth'; parser = 'Dism'; timeoutSec = 600; requiresAdmin = $true; exclusive = $true
        description = 'Consulta rápida: indica si Windows ya registró daños en el component store. No repara.' }
    @{ id = 'dism_scanhealth'; title = 'DISM ScanHealth'; category = 'repair'; mode = 'R'; kind = 'exe'
        file = 'dism.exe'; args = '/English /Online /Cleanup-Image /ScanHealth'; parser = 'Dism'; timeoutSec = 3600; requiresAdmin = $true; exclusive = $true
        confirm = 'Análisis profundo del component store: puede tardar de 5 a 20 minutos y usa mucho el disco. No modifica Windows.'
        description = 'Análisis profundo del component store. No repara.' }
    @{ id = 'dism_restorehealth'; title = 'DISM RestoreHealth'; category = 'repair'; mode = 'M'; kind = 'exe'
        file = 'dism.exe'; args = '/English /Online /Cleanup-Image /RestoreHealth'; parser = 'Dism'; timeoutSec = 7200; requiresAdmin = $true
        impact = 'Repara la imagen de Windows (component store) y puede descargar archivos de Windows Update. Suele tardar de 10 a 30 minutos o más. No borra datos del usuario.'
        description = 'Repara el component store. Ejecútalo antes de SFC si DISM detectó daños o como parte de una reparación completa.' }
    @{ id = 'sfc_scannow'; title = 'SFC /scannow'; category = 'repair'; mode = 'M'; kind = 'exe'
        file = 'sfc.exe'; args = '/scannow'; parser = 'Sfc'; timeoutSec = 3600; requiresAdmin = $true; cbsLog = $true
        impact = 'Verifica los archivos protegidos de Windows y reemplaza los dañados usando el component store. Suele tardar de 10 a 30 minutos.'
        description = 'Interpretado con las líneas [SR] de CBS.log (no depende del idioma de Windows).' }
    @{ id = 'chkdsk_scan'; title = 'CHKDSK /scan'; category = 'repair'; mode = 'M'; kind = 'exe'
        file = 'chkdsk.exe'; args = '{drive}: /scan'; parser = 'Chkdsk'; timeoutSec = 3600; requiresAdmin = $true
        params = [ordered]@{ drive = @{ pattern = '^[A-Za-z]$'; default = 'C'; label = 'Unidad' } }
        impact = 'Análisis online del sistema de archivos NTFS: puede corregir en línea algunos errores y deja pendientes los que requieren reinicio. No es una prueba física del disco ni sustituye SMART.'
        description = 'Análisis online del sistema de archivos (chkdsk <unidad>: /scan).' }

    # ------------------------------------------------------------ Reporte (lo inicia POST /api/session/report)
    @{ id = 'report_pdf'; title = 'Reporte PDF'; category = 'report'; mode = 'R'; kind = 'worker'
        handler = 'ReportPdf'; timeoutSec = 180
        params = [ordered]@{
            equipo  = @{ pattern = '^[A-Za-z0-9][A-Za-z0-9_-]{1,39}$' }
            session = @{ pattern = '^S\d{8}-\d{6}-[0-9a-f]{4}$' }
            file    = @{ pattern = '^ARSNET_[A-Za-z0-9_-]{1,80}$' }
        }
        description = 'Convierte el reporte HTML de una sesión en PDF con Microsoft Edge (headless).' }

    # ------------------------------------------------------------ Diagnóstico avanzado (Fase 3)
    @{ id = 'diag_events'; title = 'Event Log Analyzer'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'EventLog'; timeoutSec = 180
        params = [ordered]@{ days = @{ pattern = '^(1|7|30)$'; default = '7'; label = 'Días'; options = @('1', '7', '30') } }
        description = 'Errores y críticos de System y Application agrupados por Provider + Event ID, con detectores de apagados inesperados, BSOD, disco, NTFS, WHEA, drivers de vídeo, memoria, servicios y aplicaciones.' }
    @{ id = 'diag_bsod'; title = 'Pantallas azules (BSOD)'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'Bsod'; timeoutSec = 120
        description = 'BugCheck de los últimos 90 días, minidumps y configuración de volcados. Orienta por código; no afirma la causa raíz.' }
    @{ id = 'diag_security'; title = 'Security Center'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'Security'; timeoutSec = 120
        description = 'Antivirus activo (Defender o de terceros), firmas, amenazas recientes, Firewall, UAC, Secure Boot, TPM y BitLocker. Solo lectura.' }
    @{ id = 'diag_update'; title = 'Windows Update'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'WindowsUpdate'; timeoutSec = 150
        description = 'Soporte de la versión de Windows, última actualización, fallos recientes con orientación por código, reinicio pendiente, servicios y directivas. Solo lectura.' }
    @{ id = 'diag_network'; title = 'Prueba de red en cadena'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'Network'; timeoutSec = 120
        description = 'Adaptador → IP → gateway → Internet → DNS → HTTP → HTTPS; se detiene en la capa que falla. Contacta con el gateway, 1.1.1.1, 8.8.8.8, www.msftconnecttest.com y www.microsoft.com.' }
    @{ id = 'diag_hardware'; title = 'Hardware'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'Hardware'; timeoutSec = 240
        description = 'Equipo y BIOS, CPU, RAM, GPU, discos (SMART con administrador), volúmenes y dispositivos con error en Device Manager.' }
    @{ id = 'diag_battery'; title = 'Batería'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'Battery'; timeoutSec = 150
        description = 'Salud (capacidad completa frente a la de diseño), ciclos e informe de batería de Windows (powercfg /batteryreport).' }
    @{ id = 'diag_startup'; title = 'Programas al inicio'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'Startup'; timeoutSec = 180
        description = 'Run keys, carpetas Startup, tareas al iniciar sesión y servicios de terceros, con firma digital y editor. No deshabilita nada.' }
    @{ id = 'diag_software'; title = 'Inventario de software'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'Software'; timeoutSec = 120
        description = 'Programas instalados (64/32 bits y usuario) con CSV; señala optimizadores, acceso remoto y software sin soporte. No desinstala nada.' }
    @{ id = 'diag_slowpc'; title = 'PC lento'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'SlowPc'; timeoutSec = 180
        params = [ordered]@{ symptom = @{ pattern = '^(general|cpu|ram|disk|boot|heat)$'; default = 'general'; label = 'Síntoma'; options = @('general', 'cpu', 'ram', 'disk', 'boot', 'heat') } }
        description = 'Mide CPU, memoria, disco y procesos durante unos segundos según el síntoma y explica qué revisar. No cierra procesos.' }
    @{ id = 'energy_report'; title = 'Informe de energía'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'EnergyReport'; timeoutSec = 300; requiresAdmin = $true; exclusive = $true
        confirm = 'powercfg /energy mide durante 60 segundos: no uses el equipo mientras tanto. No cambia la configuración.'
        description = 'powercfg /energy: dispositivos y programas que impiden la suspensión o consumen energía de más.' }
    @{ id = 'defender_quickscan'; title = 'Defender Quick Scan'; category = 'diag'; mode = 'M'; kind = 'worker'
        handler = 'DefenderQuickScan'; timeoutSec = 3600; requiresAdmin = $true
        impact = 'Microsoft Defender analiza las ubicaciones habituales del malware (de 5 a 15 minutos). Si encuentra amenazas, Defender aplica su acción (cuarentena o eliminación). Solo disponible si Defender es el antivirus activo.'
        description = 'Start-MpScan -ScanType QuickScan y amenazas detectadas durante el análisis.' }
    @{ id = 'defender_update'; title = 'Actualizar firmas de Defender'; category = 'diag'; mode = 'M'; kind = 'worker'
        handler = 'DefenderUpdate'; timeoutSec = 900; requiresAdmin = $true
        impact = 'Descarga e instala las firmas más recientes de Microsoft Defender. Solo disponible si Defender es el antivirus activo.'
        description = 'Update-MpSignature y comparación de la versión de firmas antes y después.' }
    @{ id = 'network_renew'; title = 'Renovar IP (DHCP)'; category = 'diag'; mode = 'M'; kind = 'worker'
        handler = 'NetworkRenew'; timeoutSec = 180; requiresAdmin = $true
        impact = 'ipconfig /release y /renew: corta la red unos segundos en todos los adaptadores y pide una IP nueva al router. Se interrumpen descargas, llamadas y sesiones remotas (si atiendes en remoto, perderás la conexión).'
        description = 'Solo útil si la prueba de red detecta un problema de DHCP (IP 169.254.x.x o sin gateway).' }

    @{ id = 'diag_temps'; title = 'Temperaturas'; category = 'diag'; mode = 'R'; kind = 'worker'
        handler = 'Temperatures'; timeoutSec = 60
        description = 'Lee las temperaturas de CPU, GPU y discos que publica LibreHardwareMonitor (u OpenHardwareMonitor) abierto desde tools\. Sin esa herramienta, NOT_AVAILABLE.' }

    # ------------------------------------------------------------ Safe Cleanup (Fase 4)
    @{ id = 'cleanup_scan'; title = 'Safe Cleanup: análisis'; category = 'cleanup'; mode = 'R'; kind = 'worker'
        handler = 'CleanupScan'; timeoutSec = 600
        description = 'Mide por categoría (temporales, Papelera, Delivery Optimization, informes de errores, miniaturas) lo que se puede liberar: solo archivos de más de 24 h. No borra nada.' }
    @{ id = 'cleanup_run'; title = 'Safe Cleanup: limpieza'; category = 'cleanup'; mode = 'M'; kind = 'worker'
        handler = 'CleanupRun'; timeoutSec = 1800
        params = [ordered]@{
            categories = @{ pattern = '^(user_temp|win_temp|recycle|do_cache|wer|thumbs)(,(user_temp|win_temp|recycle|do_cache|wer|thumbs)){0,5}$'; label = 'Categorías' }
            exclude    = @{ pattern = '^([0-9a-f]{16}(,[0-9a-f]{16}){0,199})?$'; default = ''; label = 'Excluidos' }
        }
        impact = 'Borra de forma permanente (sin pasar por la Papelera) los archivos de más de 24 h de las categorías elegidas. Se omiten los archivos en uso, los de solo lectura y los que excluyas. No toca Descargas, Escritorio ni Documentos.'
        description = 'Limpia las categorías elegidas y registra cada archivo (borrado, en uso, excluido) en un CSV del job.' }

    # ------------------------------------------------------------ Acciones rápidas
    @{ id = 'flush_dns'; title = 'Flush DNS'; category = 'network'; mode = 'M'; kind = 'exe'
        file = 'ipconfig.exe'; args = '/flushdns'; parser = 'ExitCode'; timeoutSec = 60; requiresAdmin = $true
        impact = 'Vacía la caché del DNS Resolver. No cambia la configuración de red; las resoluciones se recargan solas.'
        description = 'ipconfig /flushdns: útil cuando un sitio resuelve a una IP antigua o incorrecta.' }

    # ------------------------------------------------------------ Herramientas de Windows (abrir)
    @{ id = 'open_taskmgr'; title = 'Task Manager'; category = 'tools'; group = 'Rendimiento'; mode = 'O'; kind = 'open'; file = 'taskmgr.exe'
        description = 'Procesos, rendimiento y Startup Apps (Ctrl + Shift + Esc).' }
    @{ id = 'open_resmon'; title = 'Resource Monitor'; category = 'tools'; group = 'Rendimiento'; mode = 'O'; kind = 'open'; file = 'resmon.exe'
        description = 'Detalle de CPU, memoria, disco y red por proceso.' }
    @{ id = 'open_perfmon'; title = 'Performance Monitor'; category = 'tools'; group = 'Rendimiento'; mode = 'O'; kind = 'open'; file = 'perfmon.exe'
        description = 'Contadores de rendimiento y Data Collector Sets.' }
    @{ id = 'open_reliability'; title = 'Reliability Monitor'; category = 'tools'; group = 'Diagnóstico'; mode = 'O'; kind = 'open'; file = 'perfmon.exe'; args = '/rel'
        description = 'Historial de estabilidad: fallos de aplicaciones, de Windows y actualizaciones (perfmon /rel).' }
    @{ id = 'open_eventvwr'; title = 'Event Viewer'; category = 'tools'; group = 'Diagnóstico'; mode = 'O'; kind = 'open'; file = 'eventvwr.exe'
        description = 'Registros de eventos de System y Application (eventvwr.msc).' }
    @{ id = 'open_msinfo32'; title = 'System Information'; category = 'tools'; group = 'Diagnóstico'; mode = 'O'; kind = 'open'; file = 'msinfo32.exe'
        description = 'Inventario completo de hardware, componentes y entorno de software.' }
    @{ id = 'open_dxdiag'; title = 'DirectX Diagnostic Tool'; category = 'tools'; group = 'Diagnóstico'; mode = 'O'; kind = 'open'; file = 'dxdiag.exe'
        description = 'Información de pantalla, sonido y drivers DirectX.' }
    @{ id = 'open_devmgmt'; title = 'Device Manager'; category = 'tools'; group = 'Hardware'; mode = 'O'; kind = 'open'; file = 'mmc.exe'; args = 'devmgmt.msc'
        description = 'Dispositivos y drivers; revisa los que tienen advertencia.' }
    @{ id = 'open_mdsched'; title = 'Windows Memory Diagnostic'; category = 'tools'; group = 'Hardware'; mode = 'O'; kind = 'open'; file = 'mdsched.exe'
        confirm = 'Windows Memory Diagnostic ofrece reiniciar el equipo para probar la RAM. Guarda el trabajo abierto antes de elegir una opción.'
        description = 'Prueba de memoria RAM (requiere reinicio).' }
    @{ id = 'open_cleanmgr'; title = 'Disk Cleanup'; category = 'tools'; group = 'Almacenamiento'; mode = 'O'; kind = 'open'; file = 'cleanmgr.exe'
        description = 'Liberador de espacio de Windows. Revisa cada categoría antes de borrar.' }
    @{ id = 'open_storage'; title = 'Storage settings'; category = 'tools'; group = 'Almacenamiento'; mode = 'O'; kind = 'open'; uri = 'ms-settings:storage'
        description = 'Settings > System > Storage, Temporary Files y Storage Sense.' }
    @{ id = 'open_startupapps'; title = 'Startup Apps'; category = 'tools'; group = 'Rendimiento'; mode = 'O'; kind = 'open'; uri = 'ms-settings:startupapps'
        description = 'Aplicaciones que se inician con Windows.' }
    @{ id = 'open_appsfeatures'; title = 'Installed apps'; category = 'tools'; group = 'Almacenamiento'; mode = 'O'; kind = 'open'; uri = 'ms-settings:appsfeatures'
        description = 'Aplicaciones instaladas: desinstala las que no se usan.' }
    @{ id = 'open_windowsupdate'; title = 'Windows Update'; category = 'tools'; group = 'Seguridad'; mode = 'O'; kind = 'open'; uri = 'ms-settings:windowsupdate'
        description = 'Estado de actualizaciones y reinicios pendientes.' }
    @{ id = 'open_wu_history'; title = 'Update history'; category = 'tools'; group = 'Seguridad'; mode = 'O'; kind = 'open'; uri = 'ms-settings:windowsupdate-history'
        description = 'Historial de Windows Update con los códigos de error de las actualizaciones fallidas.' }
    @{ id = 'open_tpm'; title = 'TPM Management'; category = 'tools'; group = 'Seguridad'; mode = 'O'; kind = 'open'; file = 'mmc.exe'; args = 'tpm.msc'
        description = 'Estado y versión del TPM (tpm.msc).' }
    @{ id = 'open_windows_security'; title = 'Windows Security'; category = 'tools'; group = 'Seguridad'; mode = 'O'; kind = 'open'; uri = 'windowsdefender:'
        description = 'Virus & threat protection, Firewall y Protection History.' }
    @{ id = 'open_firewall'; title = 'Windows Firewall'; category = 'tools'; group = 'Seguridad'; mode = 'O'; kind = 'open'; file = 'control.exe'; args = 'firewall.cpl'
        description = 'Estado del Firewall por perfil de red.' }
    @{ id = 'open_services'; title = 'Services'; category = 'tools'; group = 'Sistema'; mode = 'O'; kind = 'open'; file = 'mmc.exe'; args = 'services.msc'
        description = 'Servicios. No deshabilites servicios de Windows al azar.' }
    @{ id = 'open_sysprotection'; title = 'System Protection'; category = 'tools'; group = 'Sistema'; mode = 'O'; kind = 'open'; file = 'SystemPropertiesProtection.exe'
        description = 'Configuración de Restore Points (System Protection).' }
    @{ id = 'open_netconnections'; title = 'Network Connections'; category = 'tools'; group = 'Red'; mode = 'O'; kind = 'open'; file = 'control.exe'; args = 'ncpa.cpl'
        description = 'Adaptadores de red (ncpa.cpl).' }
    @{ id = 'open_regedit'; title = 'Registry Editor'; category = 'tools'; group = 'Sistema'; mode = 'O'; kind = 'open'; file = 'regedit.exe'
        confirm = 'Registry Editor permite cambios que pueden dejar Windows inestable. Antes de modificar: crea un Restore Point, exporta la clave y documenta el cambio. ARSNET no limpia el registro automáticamente.'
        description = 'Solo para cambios investigados y documentados.' }
)

function Initialize-ArsActions {
    $script:ArsActionIndex = @{}
    foreach ($a in $script:ArsActions) {
        if (-not $a.ContainsKey('requiresAdmin')) { $a.requiresAdmin = $false }
        if (-not $a.ContainsKey('timeoutSec')) { $a.timeoutSec = 120 }
        if (-not $a.ContainsKey('exclusive')) { $a.exclusive = ($a.mode -eq 'M') }
        if (-not $a.ContainsKey('confirm')) { $a.confirm = $null }
        if (-not $a.ContainsKey('params')) { $a.params = $null }
        if ($a.mode -eq 'M' -and -not $a.confirm) {
            $impact = $a.impact
            if (-not $impact) { $impact = 'Esta acción modifica Windows.' }
            $a.confirm = $impact
        }
        $script:ArsActionIndex[$a.id] = $a
    }
}

function Get-ArsActionCatalog {
    $list = New-Object System.Collections.ArrayList
    foreach ($a in $script:ArsActions) {
        $p = $null
        if ($a.params) {
            $p = [ordered]@{}
            foreach ($k in $a.params.Keys) { $p[$k] = [ordered]@{ default = $a.params[$k].default; label = $a.params[$k].label; options = $a.params[$k].options } }
        }
        [void]$list.Add([ordered]@{
            id = $a.id; title = $a.title; description = $a.description; category = $a.category; group = $a.group
            mode = $a.mode; kind = $a.kind; requiresAdmin = [bool]$a.requiresAdmin; confirm = $a.confirm
            impact = $a.impact; timeoutSec = $a.timeoutSec; exclusive = [bool]$a.exclusive; params = $p
        })
    }
    return , $list
}

function Invoke-ArsOpenTool($Action) {
    if ($Action.uri) {
        Start-Process -FilePath $Action.uri
        return
    }
    $file = $Action.file
    $sys = Get-ArsSystemExe $file
    if (Test-Path -LiteralPath $sys) { $file = $sys }
    else {
        $win = Join-Path $env:SystemRoot $Action.file
        if (Test-Path -LiteralPath $win) { $file = $win }
    }
    if ($Action.args) { Start-Process -FilePath $file -ArgumentList $Action.args }
    else { Start-Process -FilePath $file }
}

# ------------------------------------------------------------ Parsers genéricos de ejecutables

function Get-ArsOutputExcerpt([string]$Output, [int]$Max = 400) {
    $lines = @(($Output -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $text = ($lines | Select-Object -Last 6) -join ' | '
    if ($text.Length -gt $Max) { $text = $text.Substring($text.Length - $Max) }
    return $text
}

function ConvertFrom-ArsOutput_ExitCode([string]$Output, $ExitCode, $Job) {
    $excerpt = Get-ArsOutputExcerpt $Output
    if ($ExitCode -eq 0) {
        $r = New-ArsResult 'PASS' 'Comando completado (exit code 0).'
        Add-ArsFinding $r 'PASS' 'Ejecución correcta' $excerpt ("exit code: $ExitCode")
    } else {
        $r = New-ArsResult 'FAIL' "El comando terminó con exit code $ExitCode."
        Add-ArsFinding $r 'FAIL' 'El comando devolvió un error' $excerpt ("exit code: $ExitCode")
    }
    return $r
}

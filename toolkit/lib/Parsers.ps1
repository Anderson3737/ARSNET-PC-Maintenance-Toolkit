# ARSNET - intérpretes de la salida de DISM, SFC y CHKDSK (Repair Center).
# Regla: se interpreta por exit code y por evidencia que no depende del idioma de Windows
# (DISM /English, líneas [SR] de CBS.log). El texto localizado de la pantalla solo confirma.
# Sin evidencia suficiente el resultado es NOT_INTERPRETED: nunca se declara un éxito sin pruebas.

function Format-ArsExitCode($ExitCode) {
    if ($null -eq $ExitCode) { return 'sin exit code' }
    $i = [int64]$ExitCode
    $u = $i
    if ($i -lt 0) { $u = $i + 4294967296 }
    return ('{0} (0x{1:X8})' -f $i, $u)
}

function Get-ArsExitHex($ExitCode) {
    if ($null -eq $ExitCode) { return $null }
    $i = [int64]$ExitCode
    if ($i -lt 0) { $i += 4294967296 }
    return ('{0:X8}' -f $i)
}

function Get-ArsMatchLine([string]$Text, [string]$Pattern) {
    $m = [regex]::Match($Text, '(?im)^[^\n]*(' + $Pattern + ')[^\n]*')
    if ($m.Success) { return $m.Value.Trim() }
    return ''
}

# ------------------------------------------------------------ DISM

$script:ArsDismErrors = @{
    '800F081F' = @('Archivos de origen no encontrados (0x800f081f)', 'DISM no obtuvo los archivos necesarios para reparar. Comprueba la conexión a Internet y que Windows Update funcione. Si el equipo usa WSUS o no tiene Internet, repara con una ISO de la misma versión, edición y build (paso manual): DISM /Online /Cleanup-Image /RestoreHealth /Source:WIM:X:\sources\install.wim:<índice> /LimitAccess')
    '800F0906' = @('No se pudieron descargar los archivos de origen (0x800f0906)', 'Revisa la conexión a Internet, el proxy o el firewall, y que Windows Update pueda conectarse. Alternativa: origen local con /Source (ISO de la misma build).')
    '800F0907' = @('Una directiva impide descargar el origen (0x800f0907)', 'La GPO "Specify settings for optional component installation and component repair" bloquea Windows Update como origen. Usa /Source con una ISO o pide a TI que ajuste la directiva.')
    '800F082F' = @('Operaciones pendientes en el component store (0x800f082f)', 'Suele indicar un reinicio o una actualización pendiente. Reinicia el equipo y vuelve a ejecutar DISM.')
    '800705B4' = @('Tiempo de espera agotado (0x800705b4)', 'Reintenta con una conexión estable. Si persiste, usa un origen local con /Source.')
    '80070070' = @('Espacio en disco insuficiente (0x80070070)', 'Libera espacio en el disco del sistema y vuelve a intentarlo.')
    '00000070' = @('Espacio en disco insuficiente (112)', 'Libera espacio en el disco del sistema y vuelve a intentarlo.')
    '00000057' = @('Parámetro no válido (87)', 'La versión de DISM de este Windows no acepta alguna opción. Revisa la salida original.')
    '00000032' = @('Operación no admitida (50)', 'Esta edición o versión de Windows no admite la operación.')
    '00000570' = @('Archivo o directorio dañado e ilegible (1392)', 'Puede haber daños en el sistema de archivos: ejecuta CHKDSK y revisa la salud del disco (SMART).')
}

function ConvertFrom-ArsOutput_Dism([string]$Output, $ExitCode, $Job) {
    $op = 'DISM'
    switch -Regex ([string]$Job.action) { 'checkhealth' { $op = 'CheckHealth' } 'scanhealth' { $op = 'ScanHealth' } 'restorehealth' { $op = 'RestoreHealth' } }
    $text = ([string]$Output) -replace "`r", "`n"
    $ver = [regex]::Match($text, 'Image Version:\s*([\d\.]+)').Groups[1].Value
    $ev = "DISM $op · exit code: $(Format-ArsExitCode $ExitCode)"
    if ($ver) { $ev += " · Image Version $ver" }

    $code = $null
    if ($null -ne $ExitCode -and [int64]$ExitCode -ne 0) { $code = Get-ArsExitHex $ExitCode }
    $m = [regex]::Match($text, 'Error:\s*(0x[0-9a-fA-F]{1,8}|\d+)')
    if (-not $code -and $m.Success) {
        $raw = $m.Groups[1].Value
        if ($raw -like '0x*') { $code = ([Convert]::ToInt64($raw.Substring(2), 16)).ToString('X8') } else { $code = ([int64]$raw).ToString('X8') }
    }
    $healthy = $text -match 'No component store corruption detected'
    $repairable = $text -match 'The component store is repairable'
    $notRepairable = $text -match 'component store cannot be repaired'
    $restored = $text -match 'The restore operation completed successfully'
    $repaired = $text -match 'component store corruption was repaired'
    $opOk = $text -match 'The operation completed successfully'

    if ($code -eq '000002E4' -or $text -match 'Elevated permissions are required') {
        $r = New-ArsResult 'REQUIRES_ADMIN' 'DISM requiere ejecutar ARSNET como administrador.'
        Add-ArsFinding $r 'REQUIRES_ADMIN' 'Sin privilegios de administrador' 'Reinicia ARSNET como administrador y vuelve a ejecutar el paso.' $ev
        return $r
    }
    if ($code -eq '00000BC2' -or $code -eq '00000BC9') {
        $r = New-ArsResult 'PASS' "DISM $op completado; requiere reiniciar."
        Add-ArsFinding $r 'PASS' 'Operación completada' (Get-ArsMatchLine $text 'completed successfully') $ev
        Add-ArsFinding $r 'WARNING' 'Reinicio necesario' 'Reinicia el equipo para que los cambios surtan efecto antes de continuar con SFC.' ''
        return $r
    }
    if ($code) {
        $known = $script:ArsDismErrors[$code]
        if ($known) {
            $r = New-ArsResult 'FAIL' "DISM $op terminó con error: $($known[0])"
            Add-ArsFinding $r 'FAIL' $known[0] $known[1] $ev
        } else {
            $r = New-ArsResult 'FAIL' "DISM $op terminó con error 0x$code."
            Add-ArsFinding $r 'FAIL' "Error 0x$code" ('Revisa la salida original y el registro C:\Windows\Logs\DISM\dism.log. ' + (Get-ArsMatchLine $text 'Error'))  $ev
        }
        return $r
    }
    if ($notRepairable) {
        $r = New-ArsResult 'FAIL' 'El component store no se puede reparar.'
        Add-ArsFinding $r 'FAIL' 'Component store no reparable' 'Ejecuta RestoreHealth con un origen válido (/Source con una ISO de la misma build). Si persiste, valora una reparación in-place (Repair upgrade conservando archivos y aplicaciones) con autorización del cliente.' $ev
        return $r
    }
    if ($repairable) {
        $r = New-ArsResult 'WARNING' 'Component store dañado pero reparable.'
        Add-ArsFinding $r 'WARNING' 'Se detectaron daños reparables en el component store' 'Ejecuta DISM RestoreHealth (paso 4) y después SFC (paso 5).' ((Get-ArsMatchLine $text 'repairable') + ' · ' + $ev)
        return $r
    }
    if ($healthy) {
        $r = New-ArsResult 'PASS' 'No se detectó corrupción en el component store.'
        Add-ArsFinding $r 'PASS' 'Component store sin corrupción' '' ((Get-ArsMatchLine $text 'No component store corruption') + ' · ' + $ev)
        if ($op -eq 'CheckHealth') { Add-ArsFinding $r 'INFO' 'Alcance de CheckHealth' 'CheckHealth solo consulta si Windows ya registró daños. ScanHealth (paso 3) analiza a fondo.' '' }
        return $r
    }
    if ($restored -or $repaired) {
        $r = New-ArsResult 'PASS' 'Reparación de la imagen de Windows completada.'
        Add-ArsFinding $r 'PASS' 'RestoreHealth completado' 'Continúa con sfc /scannow (paso 5) para verificar los archivos protegidos del sistema.' ((Get-ArsMatchLine $text 'completed successfully|was repaired') + ' · ' + $ev)
        return $r
    }
    if ($opOk -and $ExitCode -eq 0) {
        $r = New-ArsResult 'PASS' "DISM $op completado."
        Add-ArsFinding $r 'PASS' 'Operación completada' (Get-ArsMatchLine $text 'The operation completed successfully') $ev
        return $r
    }
    $r = New-ArsResult 'NOT_INTERPRETED' 'No se reconoció la salida de DISM. Revisa la salida original.'
    Add-ArsFinding $r 'NOT_INTERPRETED' 'Salida no reconocida' (Get-ArsOutputExcerpt $Output) $ev
    return $r
}

# ------------------------------------------------------------ SFC (CBS.log)

function Get-ArsCbsLogPath {
    if ($script:ArsCbsLogPath) { return $script:ArsCbsLogPath }
    return (Join-Path $env:SystemRoot 'Logs\CBS\CBS.log')
}

# Tamaño actual de CBS.log: se guarda al iniciar SFC para leer después solo lo que escribió ese análisis.
function Get-ArsCbsLogLength {
    try { return (Get-Item -LiteralPath (Get-ArsCbsLogPath) -ErrorAction Stop).Length } catch { return $null }
}

# Devuelve las líneas [SR] de CBS.log desde un desplazamiento (o desde una fecha).
function Get-ArsCbsSrLines([string]$Path, $Offset, $Since) {
    if (-not $Path) { $Path = Get-ArsCbsLogPath }
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
    try {
        $len = $fs.Length
        $start = [long]0
        # Si CBS.log se rotó durante el análisis (archivo nuevo más pequeño), se lee desde el principio.
        if ($null -ne $Offset -and [long]$Offset -le $len) { $start = [long]$Offset }
        if (($len - $start) -gt 64MB) { $start = $len - 64MB }
        [void]$fs.Seek($start, [IO.SeekOrigin]::Begin)
        $count = [int]($len - $start)
        $buf = New-Object byte[] $count
        $read = 0
        while ($read -lt $count) {
            $n = $fs.Read($buf, $read, $count - $read)
            if ($n -le 0) { break }
            $read += $n
        }
        $text = [Text.Encoding]::UTF8.GetString($buf, 0, $read)
    } finally { $fs.Dispose() }
    $lines = New-Object System.Collections.ArrayList
    foreach ($m in [regex]::Matches($text, '(?m)^[^\r\n]*\[SR\][^\r\n]*')) {
        $line = $m.Value
        if ($Since -and $line.Length -ge 19) {
            $ts = [datetime]::MinValue
            if ([datetime]::TryParseExact($line.Substring(0, 19), 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$ts)) {
                if ($ts -lt $Since) { continue }
            }
        }
        [void]$lines.Add($line)
    }
    return , $lines
}

function Get-ArsSfcFileName([string]$Line) {
    $m = [regex]::Match($Line, '\[l:\d+\]"([^"]+)"')
    if ($m.Success) { return $m.Groups[1].Value }
    $m = [regex]::Match($Line, '\\\?\?\\([^\s,]+)')
    if ($m.Success) { return $m.Groups[1].Value }
    $m = [regex]::Match($Line, 'file\s+(\S+)')
    if ($m.Success) { return $m.Groups[1].Value.Trim('"') }
    return ''
}

function ConvertFrom-ArsOutput_Sfc([string]$Output, $ExitCode, $Job) {
    $text = ([string]$Output) -replace "`r", "`n"
    $ev = "sfc /scannow · exit code: $(Format-ArsExitCode $ExitCode)"

    # Texto de pantalla (inglés y español), solo como confirmación.
    $tNoViol = $text -match 'did not find any integrity violations|no encontr\S* ninguna infracci'
    $tRepaired = $text -match 'found corrupt files and successfully repaired them|encontr\S* archivos da\S+ y los repar'
    $tUnrepaired = $text -match 'unable to fix some of them|no pudo (corregir|reparar) algunos'
    $tCouldNot = $text -match 'could not perform the requested operation|no pudo (realizar|llevar a cabo) la operaci'
    $tNotStart = $text -match 'could not start the repair service|no pudo iniciar el servicio de reparaci'
    $tPending = $text -match 'system repair pending|reparaci\S+ del sistema pendiente'
    $tAdmin = $text -match 'must be an administrator|debe ser (un )?administrador'

    # Evidencia principal: líneas [SR] de CBS.log escritas durante este análisis.
    $sr = $null; $cbsErr = $null
    $since = $null
    $started = ConvertTo-ArsDateTime $Job.startedAt
    if ($started) { $since = $started.AddSeconds(-5) }
    try { $sr = Get-ArsCbsSrLines -Path (Get-ArsCbsLogPath) -Offset $Job.cbsOffset -Since $since } catch { $cbsErr = $_.Exception.Message }
    $srList = @($sr | Where-Object { $_ })
    $cCannot = @($srList | Where-Object { $_ -match 'Cannot repair member file|Could not reproject corrupted file|cannot repair' })
    $cRepaired = @($srList | Where-Object { $_ -match 'Repairing corrupted file|Repaired file|have been successfully repaired|Repairing [1-9]\d* components' })
    $cVerify = @($srList | Where-Object { $_ -match 'Verify complete|Verifying \d+ components' }).Count -gt 0

    $r = New-ArsResult
    if ($srList.Count -gt 0 -and $Job.id -and $script:ArsJobsDir) {
        try {
            $detailFile = Join-Path (Join-Path $script:ArsJobsDir $Job.id) 'sfc-details.txt'
            Write-ArsTextFile $detailFile (($srList -join "`r`n") + "`r`n")
            Add-ArsFile $r 'Líneas [SR] de CBS.log (sfc-details.txt)' ("jobs/$($Job.id)/sfc-details.txt")
        } catch { }
    }
    $cbsEv = $(if ($cbsErr) { "CBS.log no disponible: $cbsErr" } elseif ($null -eq $sr) { 'CBS.log no encontrado' } else { "CBS.log: $($srList.Count) líneas [SR] · $($cCannot.Count) sin reparar · $($cRepaired.Count) reparadas" })

    if ($tAdmin) {
        $r.status = 'REQUIRES_ADMIN'; $r.summary = 'SFC requiere ejecutar ARSNET como administrador.'
        Add-ArsFinding $r 'REQUIRES_ADMIN' 'Sin privilegios de administrador' 'Reinicia ARSNET como administrador.' $ev
        return $r
    }
    if ($tPending) {
        $r.status = 'WARNING'; $r.summary = 'Hay una reparación del sistema pendiente de reinicio.'
        Add-ArsFinding $r 'WARNING' 'Reparación pendiente de reinicio' 'Reinicia el equipo (Restart) y vuelve a ejecutar SFC.' "$ev · $(Get-ArsMatchLine $text 'pending|pendiente')"
        return $r
    }
    if ($tNotStart) {
        $r.status = 'FAIL'; $r.summary = 'SFC no pudo iniciar el servicio de reparación.'
        Add-ArsFinding $r 'FAIL' 'Servicio Windows Modules Installer no disponible' 'Comprueba en Services que "Windows Modules Installer" (TrustedInstaller) no esté deshabilitado (inicio Manual) y vuelve a intentarlo.' $ev
        return $r
    }
    if ($tCouldNot -and $cCannot.Count -eq 0 -and $cRepaired.Count -eq 0) {
        $r.status = 'FAIL'; $r.summary = 'SFC no pudo realizar la operación.'
        Add-ArsFinding $r 'FAIL' 'SFC no pudo completar el análisis' 'Reinicia el equipo y repite. Si persiste, ejecuta DISM RestoreHealth y vuelve a probar; como último recurso, ejecuta SFC desde Safe Mode o desde Windows RE.' "$ev · $cbsEv"
        return $r
    }
    if ($cCannot.Count -gt 0 -or $tUnrepaired) {
        $r.status = 'FAIL'; $r.summary = 'SFC encontró archivos dañados que no pudo reparar.'
        Add-ArsFinding $r 'FAIL' 'Archivos dañados sin reparar' 'Ejecuta DISM RestoreHealth (paso 4), reinicia y vuelve a ejecutar SFC. Revisa sfc-details.txt para ver los archivos afectados.' "$ev · $cbsEv"
        if ($tNoViol -and $cCannot.Count -gt 0) { Add-ArsFinding $r 'WARNING' 'Discrepancia entre pantalla y CBS.log' 'La pantalla no informó problemas, pero CBS.log registra archivos sin reparar. Prevalece CBS.log.' '' }
        $files = @($cCannot | ForEach-Object { Get-ArsSfcFileName $_ } | Where-Object { $_ } | Select-Object -Unique -First 25)
        if ($files.Count) { Add-ArsTable $r 'Archivos sin reparar (CBS.log)' @('Archivo') ($files | ForEach-Object { , @($_) }) }
        return $r
    }
    if ($cRepaired.Count -gt 0 -or $tRepaired) {
        $r.status = 'WARNING'; $r.summary = 'SFC reparó archivos dañados. Reinicia y repite SFC para confirmar.'
        Add-ArsFinding $r 'PASS' 'Archivos dañados reparados' 'Windows reemplazó archivos protegidos desde el component store.' "$ev · $cbsEv"
        Add-ArsFinding $r 'WARNING' 'Verificación pendiente' 'Reinicia el equipo (Restart) y ejecuta SFC de nuevo (paso 6) hasta obtener "sin infracciones de integridad".' ''
        $files = @($cRepaired | ForEach-Object { Get-ArsSfcFileName $_ } | Where-Object { $_ } | Select-Object -Unique -First 25)
        if ($files.Count) { Add-ArsTable $r 'Archivos reparados (CBS.log)' @('Archivo') ($files | ForEach-Object { , @($_) }) }
        return $r
    }
    if ($tNoViol -or ($cVerify -and $ExitCode -eq 0)) {
        $r.status = 'PASS'; $r.summary = 'SFC no encontró infracciones de integridad.'
        $src = @()
        if ($tNoViol) { $src += 'texto de SFC' }
        if ($cVerify) { $src += 'CBS.log' }
        Add-ArsFinding $r 'PASS' 'Sin infracciones de integridad' ('Evidencia: ' + ($src -join ' y ') + '.') "$ev · $cbsEv"
        return $r
    }
    $r.status = 'NOT_INTERPRETED'; $r.summary = 'No se pudo interpretar el resultado de SFC. Revisa la salida original y CBS.log.'
    Add-ArsFinding $r 'NOT_INTERPRETED' 'Sin evidencia suficiente' (Get-ArsOutputExcerpt $Output) "$ev · $cbsEv"
    return $r
}

# ------------------------------------------------------------ CHKDSK /scan

function ConvertFrom-ArsOutput_Chkdsk([string]$Output, $ExitCode, $Job) {
    $text = ([string]$Output) -replace "`r", "`n"
    $drive = 'C'
    if ($Job.params -and $Job.params.drive) { $drive = [string]$Job.params.drive }
    $ev = "chkdsk ${drive}: /scan · exit code: $(Format-ArsExitCode $ExitCode)"
    $limit = 'CHKDSK /scan revisa el sistema de archivos; no es una prueba física del disco ni sustituye SMART.'
    if ($text -match 'Access Denied|sufficient privileges|privilegios suficientes|Acceso denegado') {
        $r = New-ArsResult 'REQUIRES_ADMIN' 'CHKDSK requiere ejecutar ARSNET como administrador.'
        Add-ArsFinding $r 'REQUIRES_ADMIN' 'Sin privilegios de administrador' '' $ev
        return $r
    }
    $offline = $text -match '(?i)spotfix|offline repair|reparaci\S+ sin conexi'
    switch ([int64]$(if ($null -eq $ExitCode) { -1 } else { $ExitCode })) {
        0 {
            $r = New-ArsResult 'PASS' "No se encontraron problemas en el sistema de archivos de ${drive}:."
            Add-ArsFinding $r 'PASS' 'Sistema de archivos sin problemas' $limit "$ev · $(Get-ArsMatchLine $text 'no problems|ning\S+ problema')"
            if ($offline) { Add-ArsFinding $r 'WARNING' 'Revisa la salida' 'La salida menciona reparaciones sin conexión (spotfix). Revísala.' '' }
            return $r
        }
        1 {
            $r = New-ArsResult 'WARNING' "CHKDSK encontró errores en ${drive}: y los corrigió."
            Add-ArsFinding $r 'WARNING' 'Errores corregidos en línea' "Revisa la salud física del disco (SMART) y los eventos de disco en Event Viewer. $limit" $ev
            return $r
        }
        2 {
            $r = New-ArsResult 'PASS' "Análisis de ${drive}: completado (limpieza menor del disco)."
            Add-ArsFinding $r 'PASS' 'Sin errores que requieran reparación' "Exit code 2: limpieza del disco (por ejemplo, índices) realizada o no necesaria sin /f. $limit" $ev
            return $r
        }
        3 {
            $r = New-ArsResult 'FAIL' "CHKDSK no pudo comprobar ${drive}: o hay errores que requieren reparación sin conexión."
            Add-ArsFinding $r 'FAIL' 'Se requiere reparación sin conexión' "Programa la reparación (paso manual, requiere reinicio y autorización del cliente): chkdsk ${drive}: /spotfix o chkdsk ${drive}: /f. Antes, comprueba el backup y la salud SMART del disco." "$ev · $(Get-ArsMatchLine $text 'spotfix|error|errores')"
            return $r
        }
    }
    $r = New-ArsResult 'FAIL' "CHKDSK terminó con un código no documentado ($ExitCode)."
    Add-ArsFinding $r 'FAIL' 'Resultado no reconocido' (Get-ArsOutputExcerpt $Output) $ev
    return $r
}

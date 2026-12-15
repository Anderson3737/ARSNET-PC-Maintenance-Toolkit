# ARSNET - Red: prueba en cadena adaptador -> IP -> gateway -> Internet -> DNS -> HTTP/HTTPS.
# Se detiene en la primera capa que falla e indica dónde está el problema. Es la única prueba de ARSNET que sale
# del equipo, y solo cuando el técnico la lanza: ping al gateway, a 1.1.1.1 y 8.8.8.8, DNS de www.microsoft.com,
# http://www.msftconnecttest.com/connecttest.txt (prueba de Windows) y HEAD a https://www.microsoft.com/.

$script:ArsVirtualNic = 'Hyper-V|VirtualBox|VMware|TAP-|Wintun|WireGuard|Npcap|Loopback|Virtual|vEthernet|Bluetooth'

function Get-ArsNetAdapters {
    $list = New-Object System.Collections.ArrayList
    foreach ($n in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        $type = [string]$n.NetworkInterfaceType
        if (@('Loopback', 'Tunnel') -contains $type) { continue }
        $p = $n.GetIPProperties()
        $v4 = $null; try { $v4 = $p.GetIPv4Properties() } catch { }
        $ips = @($p.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' } | ForEach-Object { $_.Address.ToString() })
        $gws = @($p.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and $_.Address.ToString() -ne '0.0.0.0' } | ForEach-Object { $_.Address.ToString() })
        $dns = @($p.DnsAddresses | ForEach-Object { $_.ToString() } | Where-Object { $_ -notlike 'fec0:*' } | Select-Object -Unique)
        $mac = ''
        try { $mac = (($n.GetPhysicalAddress().GetAddressBytes() | ForEach-Object { '{0:X2}' -f $_ }) -join '-') } catch { }
        [void]$list.Add([ordered]@{
                name = [string]$n.Name; description = [string]$n.Description; type = $type; status = [string]$n.OperationalStatus
                speedMbps = $(if ($n.Speed -gt 0) { [Math]::Round($n.Speed / 1e6) } else { $null }); mac = $mac
                ipv4 = $ips; gateways = $gws; dns = $dns; dhcp = $(if ($v4) { [bool]$v4.IsDhcpEnabled } else { $null })
                virtual = ([string]$n.Description -match $script:ArsVirtualNic -or [string]$n.Name -match $script:ArsVirtualNic)
            })
    }
    return , $list
}

function Test-ArsPing([string]$Ip, [int]$TimeoutMs = 1500, [int]$Tries = 2) {
    for ($i = 0; $i -lt $Tries; $i++) {
        try { $r = (New-Object Net.NetworkInformation.Ping).Send($Ip, $TimeoutMs); if ($r.Status -eq 'Success') { return [int]$r.RoundtripTime } } catch { }
    }
    return $null
}

function Test-ArsTcp([string]$HostName, [int]$Port, [int]$TimeoutMs = 3000) {
    $c = New-Object Net.Sockets.TcpClient
    try {
        $ar = $c.BeginConnect($HostName, $Port, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $c.EndConnect($ar)
        return $c.Connected
    } catch { return $false } finally { $c.Close() }
}

# Pruebas reales (se sustituyen por simuladas en los tests).
function Get-ArsNetworkTests {
    return @{
        GatewayPing  = { param($ip) Test-ArsPing $ip 1500 2 }
        InternetPing = { $ms = Test-ArsPing '1.1.1.1' 2000 2; if ($null -eq $ms) { $ms = Test-ArsPing '8.8.8.8' 2000 1 }; $ms }
        InternetTcp  = { Test-ArsTcp '1.1.1.1' 443 3000 }
        Dns          = {
            $sw = [Diagnostics.Stopwatch]::StartNew()
            try { $a = @([Net.Dns]::GetHostAddresses('www.microsoft.com')); @{ ok = ($a.Count -gt 0); ms = $sw.ElapsedMilliseconds; detail = (($a | Select-Object -First 2 | ForEach-Object { $_.ToString() }) -join ', ') } }
            catch { @{ ok = $false; ms = $sw.ElapsedMilliseconds; detail = $_.Exception.InnerException.Message } }
        }
        Http         = {
            try {
                $q = [Net.WebRequest]::Create('http://www.msftconnecttest.com/connecttest.txt'); $q.Timeout = 8000
                $resp = $q.GetResponse(); $sr = New-Object IO.StreamReader($resp.GetResponseStream()); $body = $sr.ReadToEnd(); $resp.Close()
                if ($body.Trim() -eq 'Microsoft Connect Test') { 'ok' } else { 'captive' }
            } catch { 'fail:' + $_.Exception.InnerException.Message }
        }
        Https        = {
            try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
            try {
                $q = [Net.HttpWebRequest]::Create('https://www.microsoft.com/'); $q.Method = 'HEAD'; $q.Timeout = 10000; $q.AllowAutoRedirect = $false; $q.UserAgent = 'ARSNET-ConnectivityTest'
                $resp = $q.GetResponse(); $resp.Close(); 'ok'
            } catch [Net.WebException] {
                $we = $_.Exception
                if ($we.Response) { $we.Response.Close(); 'ok' }
                elseif (@('TrustFailure', 'SecureChannelFailure') -contains [string]$we.Status) { 'trust' }
                elseif ([string]$we.Status -eq 'Timeout') { 'timeout' }
                else { 'fail:' + [string]$we.Status }
            } catch { 'fail:' + $_.Exception.Message }
        }
    }
}

function Select-ArsPrimaryAdapter($Adapters) {
    $up = @($Adapters | Where-Object { $_.status -eq 'Up' })
    foreach ($set in @(
            @($up | Where-Object { $_.gateways.Count -and -not $_.virtual }),
            @($up | Where-Object { $_.gateways.Count }),
            @($up | Where-Object { -not $_.virtual -and $_.ipv4.Count }),
            @($up | Where-Object { $_.ipv4.Count }))) {
        if ($set.Count) { return $set[0] }
    }
    return $null
}

# Pura (con pruebas inyectables): ejecuta la cadena y se detiene en la primera capa que falla.
function Test-ArsNetworkChain($Adapters, $T) {
    $layers = New-Object System.Collections.ArrayList
    $res = @{ layers = $layers; failedLayer = $null; dhcpProblem = $false; primary = $null }
    function Add-Layer([string]$Name, [string]$Status, [string]$Result, [string]$Detail) { [void]$layers.Add([ordered]@{ layer = $Name; status = $Status; result = $Result; detail = $Detail }) }
    $names = @('Adaptador', 'Dirección IP', 'Puerta de enlace', 'Internet (IP)', 'DNS', 'HTTP', 'HTTPS')
    function Skip-From([int]$Index) { for ($i = $Index; $i -lt $names.Count; $i++) { Add-Layer $names[$i] 'NOT_TESTED' 'No se probó' 'Falla una capa anterior.' } }

    $prim = Select-ArsPrimaryAdapter $Adapters
    if (-not $prim) {
        Add-Layer 'Adaptador' 'FAIL' 'Ningún adaptador de red conectado' 'Comprueba el Wi-Fi o el cable, el modo avión y el adaptador en Device Manager (driver, deshabilitado).'
        $res.failedLayer = 'Adaptador'; Skip-From 1; return $res
    }
    $res.primary = $prim
    $speed = $(if ($prim.speedMbps) { " · $($prim.speedMbps) Mbps" } else { '' })
    Add-Layer 'Adaptador' 'PASS' "$($prim.name) conectado" "$($prim.description) ($($prim.type)$speed)"

    $real = @($prim.ipv4 | Where-Object { $_ -notlike '169.254.*' })
    if (-not $real.Count) {
        if (@($prim.ipv4 | Where-Object { $_ -like '169.254.*' }).Count) {
            Add-Layer 'Dirección IP' 'FAIL' "IP automática $(@($prim.ipv4)[0]) (APIPA)" 'El equipo no recibió una IP del servidor DHCP (router). Reinicia el router, revisa el cable o el Wi-Fi y prueba "Renovar IP (DHCP)".'
            $res.dhcpProblem = [bool]$prim.dhcp
        } else {
            Add-Layer 'Dirección IP' 'FAIL' 'Sin dirección IPv4' 'El adaptador no tiene IPv4. Revisa la configuración del adaptador (ncpa.cpl).'
        }
        $res.failedLayer = 'Dirección IP'; Skip-From 2; return $res
    }
    Add-Layer 'Dirección IP' 'PASS' ($real -join ', ') $(if ($prim.dhcp) { 'Asignada por DHCP' } elseif ($null -ne $prim.dhcp) { 'IP estática' } else { '' })

    if (-not $prim.gateways.Count) {
        Add-Layer 'Puerta de enlace' 'FAIL' 'Sin puerta de enlace' 'La configuración IP está incompleta (IP estática mal configurada o DHCP incompleto). Sin gateway no hay salida a Internet.'
        $res.dhcpProblem = [bool]$prim.dhcp
        $res.failedLayer = 'Puerta de enlace'; Skip-From 3; return $res
    }
    $gw = $prim.gateways[0]
    $gwMs = & $T.GatewayPing $gw
    $inetMs = & $T.InternetPing
    $inetTcp = $false
    if ($null -eq $inetMs) { $inetTcp = [bool](& $T.InternetTcp) }
    $inetOk = ($null -ne $inetMs -or $inetTcp)
    if ($null -ne $gwMs) { Add-Layer 'Puerta de enlace' 'PASS' "$gw responde ($gwMs ms)" '' }
    elseif ($inetOk) { Add-Layer 'Puerta de enlace' 'WARNING' "$gw no responde a ping" 'Algunos routers no responden a ping; como Internet responde, no es un fallo.' }
    else {
        Add-Layer 'Puerta de enlace' 'FAIL' "$gw no responde" 'El router no responde: comprueba que esté encendido, el cable o la señal Wi-Fi, y reinícialo.'
        $res.failedLayer = 'Puerta de enlace'; Skip-From 3; return $res
    }
    if ($null -ne $inetMs) { Add-Layer 'Internet (IP)' 'PASS' "Responde 1.1.1.1/8.8.8.8 ($inetMs ms)" '' }
    elseif ($inetTcp) { Add-Layer 'Internet (IP)' 'PASS' 'Conexión TCP 443 con 1.1.1.1 correcta' 'El ping está bloqueado (firewall o red corporativa), pero hay salida a Internet.' }
    else {
        Add-Layer 'Internet (IP)' 'FAIL' 'Sin salida a Internet' 'El router responde, pero no hay conexión con Internet: el router no tiene conexión del proveedor, avería del ISP o un firewall lo bloquea.'
        $res.failedLayer = 'Internet (IP)'; Skip-From 4; return $res
    }

    $d = & $T.Dns
    if ($d.ok) { Add-Layer 'DNS' 'PASS' "www.microsoft.com resuelto ($($d.ms) ms)" "Servidores DNS: $(@($prim.dns) -join ', ')" }
    else {
        Add-Layer 'DNS' 'FAIL' 'No se resuelven nombres' "Hay Internet pero el DNS no responde. Prueba Flush DNS; si sigue, el DNS del router o del proveedor falla (cámbialo en el router o en el adaptador con autorización). Servidores: $(@($prim.dns) -join ', ')"
        $res.failedLayer = 'DNS'; Skip-From 5; return $res
    }

    $h = [string](& $T.Http)
    if ($h -eq 'ok') { Add-Layer 'HTTP' 'PASS' 'Prueba de conectividad de Windows correcta' 'http://www.msftconnecttest.com/connecttest.txt' }
    elseif ($h -eq 'captive') { Add-Layer 'HTTP' 'WARNING' 'Respuesta alterada' 'Portal cautivo (hotel, aeropuerto, red de invitados) o proxy que modifica el tráfico: abre el navegador y acepta las condiciones de la red.' }
    else { Add-Layer 'HTTP' 'WARNING' 'Sin respuesta HTTP' ($h -replace '^fail:', '') }

    $s = [string](& $T.Https)
    if ($s -eq 'ok') { Add-Layer 'HTTPS' 'PASS' 'Conexión segura con https://www.microsoft.com correcta' 'TLS y certificados funcionan.' }
    elseif ($s -eq 'trust') {
        Add-Layer 'HTTPS' 'FAIL' 'Error de certificado' 'Revisa la fecha y la hora del equipo; también puede deberse a un proxy o un antivirus que inspecciona HTTPS.'
        $res.failedLayer = 'HTTPS'
    } else {
        Add-Layer 'HTTPS' 'FAIL' 'No se completó una conexión HTTPS' ("Proxy, firewall o antivirus con inspección HTTPS. Detalle: " + ($s -replace '^fail:', ''))
        $res.failedLayer = 'HTTPS'
    }
    return $res
}

function Get-ArsProxyInfo {
    try {
        $p = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ([int]$p.ProxyEnable -eq 1 -or $p.AutoConfigURL) { return "Proxy: $(if ($p.ProxyServer) { $p.ProxyServer } else { '—' })$(if ($p.AutoConfigURL) { ' · PAC ' + $p.AutoConfigURL } else { '' })" }
    } catch { }
    return $null
}

function Add-ArsAdapterTable($R, $Adapters, [string]$Title = 'Adaptadores de red') {
    $rows = New-Object System.Collections.ArrayList
    foreach ($a in @($Adapters | Sort-Object @{ Expression = { $_.status -ne 'Up' } }, @{ Expression = { $_.virtual } })) {
        [void]$rows.Add(@($a.name, $a.description, $a.type, $a.status, $(if ($a.speedMbps) { "$($a.speedMbps) Mbps" } else { '' }), (@($a.ipv4) -join ', '), (@($a.gateways) -join ', '), (@($a.dns) -join ', '), $(if ($null -eq $a.dhcp) { '' } elseif ($a.dhcp) { 'Sí' } else { 'No' }), $a.mac))
    }
    Add-ArsTable $R $Title @('Nombre', 'Descripción', 'Tipo', 'Conexión', 'Velocidad', 'IPv4', 'Gateway', 'DNS', 'DHCP', 'MAC') $rows
}

function Invoke-DiagNetwork($Params, $JobDir) {
    $r = New-ArsResult
    $adapters = Get-ArsNetAdapters
    $chain = Test-ArsNetworkChain $adapters (Get-ArsNetworkTests)
    $rows = New-Object System.Collections.ArrayList
    foreach ($l in $chain.layers) { [void]$rows.Add(@($l.layer, $l.status, $l.result, $l.detail)) }
    Add-ArsTable $r 'Prueba en cadena' @('Capa', 'Estado', 'Resultado', 'Detalle') $rows

    if ($chain.failedLayer) {
        $l = @($chain.layers | Where-Object { $_.layer -eq $chain.failedLayer })[0]
        Add-ArsFinding $r 'FAIL' "Falla la capa: $($chain.failedLayer) · $($l.result)" $l.detail 'Las capas siguientes no se probaron: arreglar esta suele resolver el resto.'
        if ($chain.dhcpProblem) { Add-ArsFinding $r 'INFO' 'Problema de DHCP detectado' 'Puedes probar "Renovar IP (DHCP)" (requiere administrador). Corta la red unos segundos.' '' }
    } else {
        Add-ArsFinding $r 'PASS' 'Conectividad completa' '' 'Adaptador → IP → gateway → Internet → DNS → HTTP → HTTPS'
    }
    foreach ($l in @($chain.layers | Where-Object { $_.status -eq 'WARNING' })) { Add-ArsFinding $r 'WARNING' "$($l.layer): $($l.result)" $l.detail '' }
    $proxy = Get-ArsProxyInfo
    if ($proxy) { Add-ArsFinding $r 'INFO' 'Hay un proxy configurado para el usuario' 'Si la red no es corporativa y el cliente no lo reconoce, puede ser adware: revísalo en Settings > Network & internet > Proxy.' $proxy }
    Add-ArsAdapterTable $r $adapters

    $r.metrics.failedLayer = $chain.failedLayer
    $r.metrics.dhcpProblem = $chain.dhcpProblem
    $r.metrics.chain = $chain.layers
    $st = $(if ($chain.failedLayer) { 'FAIL' } elseif (@($chain.layers | Where-Object { $_.status -eq 'WARNING' }).Count) { 'WARNING' } else { 'PASS' })
    $txt = $(if ($chain.failedLayer) { "Falla: $($chain.failedLayer)" } else { 'Conectividad completa' })
    if ($chain.primary) { $txt = "$($chain.primary.name) · $txt" }
    $r.metrics.hints = [ordered]@{ network = [ordered]@{ status = $st; text = $txt } }
    $r.summary = $txt
    return $r
}

# ------------------------------------------------------------ Renovar IP (M, administrador)

function Invoke-ArsIpconfig([string]$Verb) {
    return (Invoke-ArsNative (Get-ArsSystemExe 'ipconfig.exe') @($Verb) 90)
}

function Invoke-DiagNetworkRenew($Params, $JobDir) {
    $before = Get-ArsNetAdapters
    $dhcp = @($before | Where-Object { $_.status -eq 'Up' -and $_.dhcp -and -not $_.virtual })
    if (-not $dhcp.Count) {
        $r = New-ArsResult 'NOT_AVAILABLE' 'Ningún adaptador conectado usa DHCP: renovar la IP no aplica (IP estática).'
        Add-ArsFinding $r 'NOT_AVAILABLE' 'Sin adaptadores con DHCP' 'Con IP estática, revisa la configuración en Network Connections (ncpa.cpl).' ''
        return $r
    }
    Write-ArsProgress '[ARSNET] ipconfig /release'
    $a = Invoke-ArsIpconfig '/release'; Write-ArsProgress $a.Output
    Start-Sleep -Seconds 2
    Write-ArsProgress '[ARSNET] ipconfig /renew'
    $b = Invoke-ArsIpconfig '/renew'; Write-ArsProgress $b.Output
    Start-Sleep -Seconds 3
    $after = Get-ArsNetAdapters
    $ok = @($after | Where-Object { $_.status -eq 'Up' -and -not $_.virtual -and @($_.ipv4 | Where-Object { $_ -notlike '169.254.*' }).Count -and $_.gateways.Count })
    if ($ok.Count) {
        $r = New-ArsResult 'PASS' "IP renovada: $($ok[0].name) $(@($ok[0].ipv4)[0]) · gateway $(@($ok[0].gateways)[0])."
        Add-ArsFinding $r 'PASS' 'El servidor DHCP asignó una IP válida' 'Vuelve a ejecutar la prueba de red para comprobar Internet, DNS y HTTPS.' "ipconfig /release exit $($a.Exit) · /renew exit $($b.Exit)"
    } else {
        $r = New-ArsResult 'FAIL' 'Tras renovar, el equipo sigue sin una IP válida con gateway.'
        Add-ArsFinding $r 'FAIL' 'El servidor DHCP (router) no responde' 'Reinicia el router, revisa el cable o la señal Wi-Fi y comprueba que el router tenga DHCP activo.' "ipconfig /release exit $($a.Exit) · /renew exit $($b.Exit)"
    }
    Add-ArsAdapterTable $r $after 'Adaptadores después de renovar'
    return $r
}

# ARSNET - controles de seguridad de las peticiones

function New-ArsToken {
    $bytes = New-Object byte[] 32
    $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Test-ArsTokenEquals([string]$A, [string]$B) {
    if ($null -eq $A -or $null -eq $B -or $A.Length -ne $B.Length) { return $false }
    $diff = 0
    for ($i = 0; $i -lt $A.Length; $i++) { $diff = $diff -bor ([int][char]$A[$i] -bxor [int][char]$B[$i]) }
    return ($diff -eq 0)
}

# Devuelve $null si la petición es aceptable o el motivo del rechazo.
function Test-ArsRequestSecurity($Req, [int]$Port, [string]$Token, [bool]$IsApi) {
    $hostHeader = [string]$Req.Headers['Host']
    $allowedHosts = @("127.0.0.1:$Port", "localhost:$Port")
    if (-not $hostHeader -or ($allowedHosts -notcontains $hostHeader.ToLowerInvariant())) { return 'host' }

    $origin = [string]$Req.Headers['Origin']
    if ($origin) {
        $allowedOrigins = @("http://127.0.0.1:$Port", "http://localhost:$Port")
        if ($allowedOrigins -notcontains $origin.ToLowerInvariant()) { return 'origin' }
    }
    if (-not $IsApi) { return $null }

    $fetchSite = [string]$Req.Headers['Sec-Fetch-Site']
    if ($fetchSite -and @('same-origin', 'none') -notcontains $fetchSite.ToLowerInvariant()) { return 'fetch-site' }

    if (-not (Test-ArsTokenEquals ([string]$Req.Headers['X-ARSNET-Token']) $Token)) { return 'token' }

    if ($Req.Method -eq 'POST') {
        $ct = [string]$Req.Headers['Content-Type']
        if (-not $ct -or -not $ct.ToLowerInvariant().StartsWith('application/json')) { return 'content-type' }
    }
    return $null
}

# Valida los parámetros recibidos contra el esquema de la acción (solo claves conocidas, regex obligatorio).
# Devuelve @{ Ok; Params; Error }.
function Test-ArsActionParams($Action, $Incoming) {
    $clean = [ordered]@{}
    $schema = $Action.params
    $incomingKeys = @()
    if ($null -ne $Incoming) { $incomingKeys = @($Incoming.PSObject.Properties | ForEach-Object { $_.Name }) }
    foreach ($k in $incomingKeys) {
        if (-not $schema -or -not $schema.Contains($k)) { return @{ Ok = $false; Error = "Parámetro no permitido: $k" } }
    }
    if ($schema) {
        foreach ($k in $schema.Keys) {
            $def = $schema[$k]
            $value = $null
            if ($incomingKeys -contains $k) { $value = [string]$Incoming.$k }
            if ($null -eq $value -or $value -eq '') { $value = $def.default }
            if ($null -eq $value) { return @{ Ok = $false; Error = "Falta el parámetro: $k" } }
            if ($value -notmatch $def.pattern) { return @{ Ok = $false; Error = "Valor no válido para ${k}: $value" } }
            $clean[$k] = $value
        }
    }
    return @{ Ok = $true; Params = $clean }
}

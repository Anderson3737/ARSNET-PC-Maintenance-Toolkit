# ARSNET - herramientas opcionales de terceros en tools\ (Fase 4). Se carga después de Api.ps1.
#
# Solo se abren las herramientas del catálogo tools\tools.json, sin argumentos, y solo si el ejecutable:
#   - tiene firma Authenticode válida (y del editor esperado, si el catálogo lo indica), o
#   - tiene el SHA256 que aprobó el técnico (data\tools-trusted.json).
# Si el archivo cambia después de aprobarlo, queda bloqueado hasta aprobarlo de nuevo. Una firma que no coincide
# con el contenido (archivo alterado) no se puede aprobar.

$script:ArsToolCache = @{}

function Initialize-ArsTools([string]$Root, [string]$DataDir) {
    $script:ArsToolsDir = Join-Path $Root 'tools'
    $script:ArsToolsCatalogFile = Join-Path $script:ArsToolsDir 'tools.json'
    $script:ArsToolsTrustFile = Join-Path $DataDir 'tools-trusted.json'
    $script:ArsToolCache = @{}
}

function Get-ArsToolCatalog {
    $c = $null
    try { $c = Read-ArsJsonFile $script:ArsToolsCatalogFile } catch { Write-ArsLog 'ERROR' "tools.json no válido: $($_.Exception.Message)"; return @() }
    if (-not $c -or -not $c.tools) { return @() }
    return @($c.tools | Where-Object { $_ -and ([string]$_.id) -match '^[a-z0-9_-]{2,40}$' })
}

function Get-ArsToolTrustList {
    $h = @{}
    $t = $null
    try { $t = Read-ArsJsonFile $script:ArsToolsTrustFile } catch { }
    if ($t -and $t.approved) { foreach ($p in $t.approved.PSObject.Properties) { $h[$p.Name] = $p.Value } }
    return $h
}

function Save-ArsToolTrustList($Hash) {
    $o = [ordered]@{}
    foreach ($k in ($Hash.Keys | Sort-Object)) { $o[$k] = $Hash[$k] }
    Write-ArsJsonFile $script:ArsToolsTrustFile ([ordered]@{ _comentario = 'SHA256 aprobados por el técnico para herramientas sin firma válida (tools\). Si el archivo cambia, ARSNET lo bloquea.'; approved = $o })
}

function Get-ArsCertName([string]$Subject) {
    $m = [regex]::Match([string]$Subject, '(?:^|,\s*)CN=(?:"([^"]+)"|([^,]+))')
    if ($m.Success) { return ($m.Groups[1].Value + $m.Groups[2].Value).Trim() }
    return [string]$Subject
}

# Hash, firma y versión de un ejecutable (en caché mientras no cambien tamaño ni fecha).
function Get-ArsToolFileInfo([string]$Full, [switch]$NoCache) {
    $fi = Get-Item -LiteralPath $Full
    $stamp = "$($fi.Length)|$($fi.LastWriteTimeUtc.Ticks)"
    $c = $script:ArsToolCache[$Full]
    if (-not $NoCache -and $c -and $c.stamp -eq $stamp) { return $c.info }
    $sha = (Get-FileHash -LiteralPath $Full -Algorithm SHA256).Hash
    $sigStatus = 'UnknownError'; $signer = $null
    try {
        $sig = Get-AuthenticodeSignature -LiteralPath $Full -ErrorAction Stop
        $sigStatus = [string]$sig.Status
        if ($sig.SignerCertificate) { $signer = Get-ArsCertName $sig.SignerCertificate.Subject }
    } catch { $sigStatus = 'UnknownError' }
    $ver = $null
    try { $ver = [string]$fi.VersionInfo.FileVersion } catch { }
    $info = @{ sha256 = $sha; signature = $sigStatus; signer = $signer; version = $ver; size = [int64]$fi.Length; modified = (ConvertTo-ArsIso $fi.LastWriteTime) }
    $script:ArsToolCache[$Full] = @{ stamp = $stamp; info = $info }
    return $info
}

# Decide si se puede abrir. Devuelve @{ trust; allowed; approvable; reason }.
function Get-ArsToolTrust([string]$SignatureStatus, [string]$Signer, [string]$ExpectedSigner, [string]$Sha256, $Approved) {
    $validSig = ($SignatureStatus -eq 'Valid')
    $signerOk = (-not $ExpectedSigner) -or ($Signer -eq $ExpectedSigner)
    if ($SignatureStatus -eq 'HashMismatch') {
        return @{ trust = 'tampered'; allowed = $false; approvable = $false; reason = 'La firma digital no coincide con el contenido: el archivo fue alterado. Bórralo y descárgalo de nuevo de la web oficial.' }
    }
    if ($validSig -and $signerOk) { return @{ trust = 'signed'; allowed = $true; approvable = $false; reason = "Firma digital válida de $Signer." } }
    if ($Approved -and ([string]$Approved.sha256) -eq $Sha256) {
        return @{ trust = 'approved'; allowed = $true; approvable = $false; reason = "SHA256 aprobado por el técnico el $(Format-ArsDate $Approved.approvedAt)." }
    }
    if ($Approved) {
        return @{ trust = 'changed'; allowed = $false; approvable = $true; reason = 'El archivo cambió desde que se aprobó (SHA256 distinto). Comprueba de dónde salió la nueva versión antes de aprobarla.' }
    }
    if ($validSig) {
        return @{ trust = 'signer-mismatch'; allowed = $false; approvable = $true; reason = "Firmado por «$Signer», pero se esperaba «$ExpectedSigner». Apruébalo solo si sabes de dónde procede." }
    }
    $why = $(switch ($SignatureStatus) { 'NotSigned' { 'Sin firma digital.' } 'NotTrusted' { 'Firma de un certificado no confiable.' } default { "Firma no válida ($SignatureStatus)." } })
    return @{ trust = 'unapproved'; allowed = $false; approvable = $true; reason = "$why Compara el SHA256 con el que publica el fabricante y apruébalo una vez." }
}

function Find-ArsToolFile($Tool) {
    foreach ($f in @($Tool.files)) {
        $full = Resolve-ArsSafePath $script:ArsToolsDir ([string]$f)
        if ($full -and [IO.Path]::GetExtension($full) -eq '.exe') { return @{ Full = $full; Rel = [string]$f } }
    }
    return $null
}

function Get-ArsToolState($Tool, $Trusted, [switch]$NoCache) {
    $id = [string]$Tool.id
    $e = [ordered]@{
        id = $id; title = [string]$Tool.title; vendor = [string]$Tool.vendor; category = [string]$Tool.category
        description = [string]$Tool.description; url = [string]$Tool.url; expectedSigner = $Tool.signer
        expectedPath = [string](@($Tool.files)[0])
        found = $false; path = $null; version = $null; size = $null; modified = $null; sha256 = $null; signature = $null; signer = $null
        trust = 'missing'; allowed = $false; approvable = $false; reason = 'No está en la carpeta tools\.'; approvedAt = $null
    }
    $file = Find-ArsToolFile $Tool
    if (-not $file) { return $e }
    $info = Get-ArsToolFileInfo $file.Full -NoCache:$NoCache
    $ap = $Trusted[$id]
    $tr = Get-ArsToolTrust $info.signature $info.signer ([string]$Tool.signer) $info.sha256 $ap
    $e.found = $true; $e.path = $file.Rel; $e.version = $info.version; $e.size = $info.size; $e.modified = $info.modified
    $e.sha256 = $info.sha256; $e.signature = $info.signature; $e.signer = $info.signer
    $e.trust = $tr.trust; $e.allowed = $tr.allowed; $e.approvable = $tr.approvable; $e.reason = $tr.reason
    if ($ap) { $e.approvedAt = $ap.approvedAt }
    $e._full = $file.Full
    return $e
}

function Get-ArsToolsList {
    $trusted = Get-ArsToolTrustList
    $list = New-Object System.Collections.ArrayList
    foreach ($t in (Get-ArsToolCatalog)) {
        $s = Get-ArsToolState $t $trusted
        $s.Remove('_full')
        [void]$list.Add($s)
    }
    return , $list
}

function Get-ArsToolById([string]$Id) {
    if ($Id -notmatch '^[a-z0-9_-]{2,40}$') { return $null }
    return (@(Get-ArsToolCatalog | Where-Object { [string]$_.id -eq $Id }) | Select-Object -First 1)
}

# ------------------------------------------------------------ Rutas

$script:ArsRoutes['GET /api/tools'] = {
    param($Client, $Req, $Body)
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; toolsDir = $script:ArsToolsDir; catalog = (Test-Path -LiteralPath $script:ArsToolsCatalogFile); isAdmin = [bool]$script:ArsIsAdmin; tools = (Get-ArsToolsList) })
}

$script:ArsRoutes['POST /api/tools/approve'] = {
    param($Client, $Req, $Body)
    $tool = Get-ArsToolById ([string]$Body.id)
    if (-not $tool) { Send-ArsError $Client 400 'Herramienta desconocida: no está en tools.json.' 'unknown-tool'; return }
    if (-not (Test-ArsConfirmed $Body)) { Send-ArsError $Client 409 'Confirma que verificaste el SHA256 de la herramienta.' 'confirm-required'; return }
    $sha = ([string]$Body.sha256).ToUpperInvariant()
    if ($sha -notmatch '^[0-9A-F]{64}$') { Send-ArsError $Client 400 'SHA256 no válido.' 'bad-sha'; return }
    $trusted = Get-ArsToolTrustList
    $s = Get-ArsToolState $tool $trusted -NoCache
    if (-not $s.found) { Send-ArsError $Client 409 'La herramienta no está en la carpeta tools\.' 'missing'; return }
    if ($s.sha256 -ne $sha) { Send-ArsError $Client 409 'El archivo cambió mientras lo revisabas (SHA256 distinto). Vuelve a cargar la lista.' 'changed'; return }
    if (-not $s.approvable) { Send-ArsError $Client 409 $s.reason $s.trust; return }
    $trusted[[string]$tool.id] = [ordered]@{ sha256 = $sha; path = $s.path; signature = $s.signature; signer = $s.signer; version = $s.version; approvedAt = (Get-ArsNowIso); approvedBy = "$env:USERDOMAIN\$env:USERNAME" }
    Save-ArsToolTrustList $trusted
    Write-ArsAudit ([ordered]@{ event = 'tool.approve'; tool = [string]$tool.id; path = $s.path; sha256 = $sha; signature = $s.signature; signer = $s.signer })
    Write-ArsLog 'INFO' "Herramienta aprobada: $($tool.id) ($sha)"
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; tools = (Get-ArsToolsList) })
}

$script:ArsRoutes['POST /api/tools/revoke'] = {
    param($Client, $Req, $Body)
    $tool = Get-ArsToolById ([string]$Body.id)
    if (-not $tool) { Send-ArsError $Client 400 'Herramienta desconocida.' 'unknown-tool'; return }
    if (-not (Test-ArsConfirmed $Body)) { Send-ArsError $Client 409 'Confirma la retirada de la aprobación.' 'confirm-required'; return }
    $trusted = Get-ArsToolTrustList
    if ($trusted.ContainsKey([string]$tool.id)) {
        $trusted.Remove([string]$tool.id)
        Save-ArsToolTrustList $trusted
        Write-ArsAudit ([ordered]@{ event = 'tool.revoke'; tool = [string]$tool.id })
    }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; tools = (Get-ArsToolsList) })
}

$script:ArsRoutes['POST /api/tools/open'] = {
    param($Client, $Req, $Body)
    $tool = Get-ArsToolById ([string]$Body.id)
    if (-not $tool) { Send-ArsError $Client 400 'Herramienta desconocida: no está en tools.json.' 'unknown-tool'; return }
    # Se recalcula hash y firma justo antes de abrir (sin caché).
    $s = Get-ArsToolState $tool (Get-ArsToolTrustList) -NoCache
    if (-not $s.found) { Send-ArsError $Client 409 "$($s.title) no está en la carpeta tools\." 'missing'; return }
    if (-not $s.allowed) {
        Write-ArsAudit ([ordered]@{ event = 'tool.blocked'; tool = $s.id; trust = $s.trust; sha256 = $s.sha256 })
        Send-ArsError $Client 409 $s.reason $s.trust
        return
    }
    try {
        Start-Process -FilePath $s._full -WorkingDirectory (Split-Path -Parent $s._full) | Out-Null
    } catch {
        Write-ArsAudit ([ordered]@{ event = 'tool.open-failed'; tool = $s.id; error = $_.Exception.Message })
        Send-ArsError $Client 409 "No se pudo abrir: $($_.Exception.Message)" 'open-failed'
        return
    }
    Write-ArsAudit ([ordered]@{ event = 'tool.open-external'; tool = $s.id; path = $s.path; sha256 = $s.sha256; trust = $s.trust; signer = $s.signer; elevated = [bool]$script:ArsIsAdmin })
    if (Get-Command 'Add-ArsSessionTool' -ErrorAction SilentlyContinue) {
        try { Add-ArsSessionTool ('tool:' + $s.id) $s.title } catch { Write-ArsLog 'ERROR' "Sesión (herramienta externa): $($_.Exception.Message)" }
    }
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true; status = 'OPENED'; message = "$($s.title) abierto." })
}

$script:ArsRoutes['POST /api/tools/open-folder'] = {
    param($Client, $Req, $Body)
    if (-not (Test-Path -LiteralPath $script:ArsToolsDir)) { New-Item -ItemType Directory -Path $script:ArsToolsDir -Force | Out-Null }
    Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"' + $script:ArsToolsDir + '"')
    Write-ArsAudit ([ordered]@{ event = 'tools.open-folder' })
    Send-ArsJson $Client 200 ([ordered]@{ ok = $true })
}

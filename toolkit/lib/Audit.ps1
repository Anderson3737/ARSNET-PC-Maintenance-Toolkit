# ARSNET - registro (log técnico) y auditoría append-only (JSONL)

function Initialize-ArsAudit([string]$DataDir) {
    $script:ArsAuditDir = Join-Path $DataDir 'audit'
    $script:ArsLogDir = Join-Path $DataDir 'logs'
    foreach ($d in @($script:ArsAuditDir, $script:ArsLogDir)) {
        if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    }
    $script:ArsLogFile = Join-Path $script:ArsLogDir 'arsnet.log'
}

function Write-ArsLog([string]$Level, [string]$Message) {
    $line = '{0} [{1}] {2}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Level, $Message
    try {
        if ((Test-Path -LiteralPath $script:ArsLogFile) -and ((Get-Item -LiteralPath $script:ArsLogFile).Length -gt 2MB)) {
            $old = Join-Path $script:ArsLogDir 'arsnet.1.log'
            if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
            Rename-Item -LiteralPath $script:ArsLogFile -NewName 'arsnet.1.log'
        }
        [IO.File]::AppendAllText($script:ArsLogFile, $line + "`r`n", $script:Utf8NoBom)
    } catch { }
    if ($Level -eq 'ERROR') { Write-Host "  [ERROR] $Message" -ForegroundColor Red }
    elseif ($Level -eq 'WARN') { Write-Host "  [AVISO] $Message" -ForegroundColor Yellow }
}

function Write-ArsAudit([System.Collections.IDictionary]$Entry) {
    $record = [ordered]@{
        ts       = Get-ArsNowIso
        user     = "$env:USERDOMAIN\$env:USERNAME"
        computer = $env:COMPUTERNAME
        elevated = [bool]$script:ArsIsAdmin
        session  = $script:ArsCurrentSessionId
    }
    foreach ($k in $Entry.Keys) { $record[$k] = $Entry[$k] }
    $file = Join-Path $script:ArsAuditDir ('audit-{0}.jsonl' -f (Get-Date).ToString('yyyy-MM'))
    try {
        [IO.File]::AppendAllText($file, (ConvertTo-ArsJson $record -Compress) + "`n", $script:Utf8NoBom)
    } catch {
        Write-ArsLog 'ERROR' "No se pudo escribir la auditoría: $($_.Exception.Message)"
    }
}

function Get-ArsAuditTail([int]$Limit = 200) {
    $files = @(Get-ChildItem -LiteralPath $script:ArsAuditDir -Filter 'audit-*.jsonl' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    $out = New-Object System.Collections.ArrayList
    foreach ($f in $files) {
        $lines = [IO.File]::ReadAllLines($f.FullName, [Text.Encoding]::UTF8)
        for ($i = $lines.Length - 1; $i -ge 0 -and $out.Count -lt $Limit; $i--) {
            if ($lines[$i].Trim()) {
                try { [void]$out.Add(($lines[$i] | ConvertFrom-Json)) } catch { }
            }
        }
        if ($out.Count -ge $Limit) { break }
    }
    return , $out
}

[CmdletBinding()]
param(
    [string]$LabRoot = "C:\SysAdminArena",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [int]$TargetActive = 1,
    [switch]$UseRealOsTicket,
    [switch]$NoRemoting,
    [PSCredential]$Credential,
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

if ($TargetActive -lt 1) {
    throw "TargetActive must be at least 1."
}

$bridgeRoot = Join-Path $LabRoot "ticket-engine\bridge"
$stateScript = Join-Path $bridgeRoot "Invoke-BridgeState.ps1"
$queueScript = Join-Path $bridgeRoot "Invoke-BridgeQueueRefill.ps1"

foreach ($requiredScript in @($stateScript, $queueScript)) {
    if (-not (Test-Path $requiredScript)) {
        throw "Required smoke test script missing: $requiredScript"
    }
}

$before = (& $stateScript -Action summary -ConfigPath $ConfigPath) | ConvertFrom-Json

$queueParams = @{
    TargetActive = $TargetActive
    ConfigPath = $ConfigPath
}

if ($NoRemoting) {
    $queueParams.NoRemoting = $true
}
if ($Credential) {
    $queueParams.Credential = $Credential
}
if (-not $UseRealOsTicket) {
    $queueParams.SkipOsTicket = $true
}

$queueResult = (& $queueScript @queueParams) | ConvertFrom-Json
$after = (& $stateScript -Action summary -ConfigPath $ConfigPath) | ConvertFrom-Json

$passed = ($queueResult.createdCount -ge 1) -and ($after.open -ge 1)

$result = [pscustomobject]@{
    passed = $passed
    mode = if ($UseRealOsTicket) { "real-osticket" } else { "skip-osticket" }
    targetActive = $TargetActive
    before = $before
    queueRefill = $queueResult
    after = $after
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 12
} else {
    $result
}

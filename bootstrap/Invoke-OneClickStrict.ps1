[CmdletBinding()]
param(
    [string]$LabRoot = "C:\SysAdminArena",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [Parameter(Mandatory = $true)][string]$ServicesOsTicketDbPassword,
    [switch]$RequireIsos = $true,
    [switch]$IncludeCoreVms = $true,
    [switch]$EnableUnattendedInstall = $true,
    [switch]$StartVMs = $true,
    [string]$HostOnlyAdapterName = "",
    [string]$UnattendedUser = "arenaadmin",
    [string]$UnattendedPassword = "",
    [int]$TargetActive = 1,
    [string]$ServicesSshHost = "",
    [string]$ServicesSshUser = "",
    [string]$ServicesApiClientIp = "",
    [int]$ServicesBridgeEndpointPort = 8087,
    [string]$ServicesOsTicketDbName = "osticket",
    [string]$ServicesOsTicketDbUser = "osticket",
    [string]$ServicesBridgeAutomationToken = "",
    [int]$ServicesPluginEventScanLimit = 1000,
    [switch]$RequirePluginEvidence,
    [int]$ServicesSshTimeoutMinutes = 25,
    [switch]$TryRemoteDcBootstrap,
    [PSCredential]$DcBootstrapCredential,
    [switch]$TryRemoteClientFinalize,
    [PSCredential]$ClientFinalizeCredential,
    [PSCredential]$DomainCredential,
    [string]$ReportPath = "reports\oneclick-strict.json",
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

$orchestratorScript = Join-Path $LabRoot "bootstrap\Invoke-OneClickProvision.ps1"
if (-not (Test-Path $orchestratorScript)) {
    throw "Required script missing: $orchestratorScript"
}

$invokeParams = @{
    LabRoot = $LabRoot
    ConfigPath = $ConfigPath
    RequireIsos = $RequireIsos
    IncludeCoreVms = $IncludeCoreVms
    EnableUnattendedInstall = $EnableUnattendedInstall
    StartVMs = $StartVMs
    UnattendedUser = $UnattendedUser
    TargetActive = $TargetActive
    ServicesOsTicketDbPassword = $ServicesOsTicketDbPassword
    ServicesBridgeEndpointPort = $ServicesBridgeEndpointPort
    ServicesOsTicketDbName = $ServicesOsTicketDbName
    ServicesOsTicketDbUser = $ServicesOsTicketDbUser
    ServicesSshTimeoutMinutes = $ServicesSshTimeoutMinutes
    TryServices01AutoRemediation = $true
    SyncServicesApiKeyToConfig = $true
    RunServices01EventProbe = $true
    RequireServices01EventProbe = $true
    RunServices01PluginEventScan = $true
    ServicesPluginEventScanLimit = $ServicesPluginEventScanLimit
    UseRealOsTicketSmokeInFinalize = $true
    ApplyServices01Lockdown = $true
    CompactReport = $true
    ReportPath = $ReportPath
    AsJson = $true
}

if ($RequirePluginEvidence) {
    $invokeParams.RequireServices01PluginEventSeen = $true
}

if (-not [string]::IsNullOrWhiteSpace($HostOnlyAdapterName)) {
    $invokeParams.HostOnlyAdapterName = $HostOnlyAdapterName
}

if ($PSBoundParameters.ContainsKey("UnattendedPassword") -and -not [string]::IsNullOrWhiteSpace($UnattendedPassword)) {
    $invokeParams.UnattendedPassword = $UnattendedPassword
}

if (-not [string]::IsNullOrWhiteSpace($ServicesSshHost)) {
    $invokeParams.ServicesSshHost = $ServicesSshHost
}

if (-not [string]::IsNullOrWhiteSpace($ServicesSshUser)) {
    $invokeParams.ServicesSshUser = $ServicesSshUser
}

if (-not [string]::IsNullOrWhiteSpace($ServicesApiClientIp)) {
    $invokeParams.ServicesApiClientIp = $ServicesApiClientIp
}

if (-not [string]::IsNullOrWhiteSpace($ServicesBridgeAutomationToken)) {
    $invokeParams.ServicesBridgeAutomationToken = $ServicesBridgeAutomationToken
}

if ($TryRemoteDcBootstrap) {
    $invokeParams.TryRemoteDcBootstrap = $true
}

if ($DcBootstrapCredential) {
    $invokeParams.DcBootstrapCredential = $DcBootstrapCredential
}

if ($TryRemoteClientFinalize) {
    $invokeParams.TryRemoteClientFinalize = $true
}

if ($ClientFinalizeCredential) {
    $invokeParams.ClientFinalizeCredential = $ClientFinalizeCredential
}

if ($DomainCredential) {
    $invokeParams.DomainCredential = $DomainCredential
}

$raw = & $orchestratorScript @invokeParams

$result = $raw
if ($raw -is [string]) {
    try {
        $result = $raw | ConvertFrom-Json
    } catch {
        $result = [pscustomobject]@{
            readyForTickets = $false
            blockerCount = 1
            blockers = @("Unable to parse orchestrator output as JSON.")
            raw = $raw
        }
    }
}

$ready = $false
if ($result -and $result.PSObject.Properties["readyForTickets"]) {
    $ready = [bool]$result.readyForTickets
}

if ($AsJson) {
    if ($raw -is [string]) {
        $raw
    } else {
        $result | ConvertTo-Json -Depth 22
    }
} else {
    $result
}

if (-not $ready) {
    exit 2
}
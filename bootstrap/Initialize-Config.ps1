[CmdletBinding()]
param(
    [string]$LabRoot = "C:\SysAdminArena",
    [string]$TemplatePath = "C:\SysAdminArena\config.template.ps1",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [switch]$Force,
    [string]$WinServerIso,
    [string]$Win11Iso,
    [string]$UbuntuIso,
    [string]$VBoxManagePath,
    [string]$VmStoragePath,
    [string]$OsTicketApiKey,
    [string]$OsTicketApiUrl,
    [string]$OsTicketAutomationUrl,
    [string]$OsTicketAutomationToken,
    [string]$OperatorSeatHost,
    [string]$TicketPlatformHost,
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $TemplatePath)) {
    throw "Config template not found: $TemplatePath"
}

$created = $false
$overwritten = $false
$updatedFields = @()

if (-not (Test-Path $ConfigPath)) {
    Copy-Item -Path $TemplatePath -Destination $ConfigPath -Force
    $created = $true
} elseif ($Force) {
    Copy-Item -Path $TemplatePath -Destination $ConfigPath -Force
    $overwritten = $true
}

if (-not (Test-Path $ConfigPath)) {
    throw "Config file could not be created: $ConfigPath"
}

function Get-PsStringLiteral {
    param([Parameter(Mandatory = $true)][string]$Value)
    return "'" + ($Value -replace "'", "''") + "'"
}

function Set-ConfigValue {
    param(
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][string]$VariableName,
        [Parameter(Mandatory = $true)][string]$LiteralValue
    )

    $line = "$" + $VariableName + " = " + $LiteralValue
    $pattern = "(?m)^\s*\$" + [regex]::Escape($VariableName) + "\s*=.*$"

    if ([regex]::IsMatch($Content, $pattern)) {
        return [regex]::Replace($Content, $pattern, $line)
    }

    $nl = [Environment]::NewLine
    $trimmed = $Content.TrimEnd()
    if ([string]::IsNullOrWhiteSpace($trimmed)) {
        return $line + $nl
    }

    return $trimmed + $nl + $line + $nl
}

$content = Get-Content -Path $ConfigPath -Raw

$overrideMap = @{}

if ($PSBoundParameters.ContainsKey("WinServerIso")) {
    $overrideMap["ISO_WinServer"] = Get-PsStringLiteral -Value $WinServerIso
}
if ($PSBoundParameters.ContainsKey("Win11Iso")) {
    $overrideMap["ISO_Win11"] = Get-PsStringLiteral -Value $Win11Iso
}
if ($PSBoundParameters.ContainsKey("UbuntuIso")) {
    $overrideMap["ISO_Ubuntu"] = Get-PsStringLiteral -Value $UbuntuIso
}
if ($PSBoundParameters.ContainsKey("VBoxManagePath")) {
    $overrideMap["VBoxManage"] = Get-PsStringLiteral -Value $VBoxManagePath
}
if ($PSBoundParameters.ContainsKey("VmStoragePath")) {
    $overrideMap["VMStoragePath"] = Get-PsStringLiteral -Value $VmStoragePath
}
if ($PSBoundParameters.ContainsKey("OsTicketApiKey")) {
    $overrideMap["OsTicketAPIKey"] = Get-PsStringLiteral -Value $OsTicketApiKey
}
if ($PSBoundParameters.ContainsKey("OsTicketApiUrl")) {
    $overrideMap["OsTicketApiUrl"] = Get-PsStringLiteral -Value $OsTicketApiUrl
}
if ($PSBoundParameters.ContainsKey("OsTicketAutomationUrl")) {
    $overrideMap["OsTicketAutomationUrl"] = Get-PsStringLiteral -Value $OsTicketAutomationUrl
}
if ($PSBoundParameters.ContainsKey("OsTicketAutomationToken")) {
    $overrideMap["OsTicketAutomationToken"] = Get-PsStringLiteral -Value $OsTicketAutomationToken
}
if ($PSBoundParameters.ContainsKey("OperatorSeatHost")) {
    $overrideMap["OperatorSeatHost"] = Get-PsStringLiteral -Value $OperatorSeatHost
}
if ($PSBoundParameters.ContainsKey("TicketPlatformHost")) {
    $overrideMap["TicketPlatformHost"] = Get-PsStringLiteral -Value $TicketPlatformHost
}

foreach ($name in $overrideMap.Keys) {
    $content = Set-ConfigValue -Content $content -VariableName $name -LiteralValue $overrideMap[$name]
    $updatedFields += $name
}

Set-Content -Path $ConfigPath -Value $content

$result = [pscustomobject]@{
    created = $created
    overwrittenFromTemplate = $overwritten
    configPath = $ConfigPath
    templatePath = $TemplatePath
    updatedFieldCount = $updatedFields.Count
    updatedFields = $updatedFields
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 8
} else {
    $result
}

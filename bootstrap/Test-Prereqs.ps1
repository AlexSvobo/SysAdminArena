[CmdletBinding()]
param(
    [string]$LabRoot = "C:\SysAdminArena",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [string]$ConfigTemplatePath = "C:\SysAdminArena\config.template.ps1",
    [switch]$RequireIsos,
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

$checks = @()
$configSource = ""

function Add-Check {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][bool]$Passed,
        [Parameter(Mandatory = $true)][string]$Details,
        [ValidateSet("error", "warning", "info")][string]$Severity = "error"
    )

    $script:checks += [pscustomobject]@{
        name = $Name
        passed = $Passed
        severity = $Severity
        details = $Details
    }
}

$isAdmin = $false
try {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($id)
    $isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltinRole]::Administrator)
} catch {
    $isAdmin = $false
}
$adminDetails = "Run bootstrap from an elevated PowerShell session."
if ($isAdmin) {
    $adminDetails = "Current session is elevated."
}
Add-Check -Name "RunningAsAdmin" -Passed $isAdmin -Details $adminDetails -Severity "error"

$psOk = $PSVersionTable.PSVersion.Major -ge 5
Add-Check -Name "PowerShellVersion" -Passed $psOk -Details "Detected PowerShell $($PSVersionTable.PSVersion)." -Severity "error"

$labRootExists = Test-Path $LabRoot
$labRootDetails = "Lab root is missing at $LabRoot."
if ($labRootExists) {
    $labRootDetails = "Lab root exists at $LabRoot."
}
Add-Check -Name "LabRootExists" -Passed $labRootExists -Details $labRootDetails -Severity "error"

$templateExists = Test-Path $ConfigTemplatePath
$templateDetails = "Config template missing at $ConfigTemplatePath."
if ($templateExists) {
    $templateDetails = "Config template found at $ConfigTemplatePath."
}
Add-Check -Name "ConfigTemplateExists" -Passed $templateExists -Details $templateDetails -Severity "error"

$configExists = Test-Path $ConfigPath
if ($configExists) {
    $configSource = $ConfigPath
} elseif ($templateExists) {
    $configSource = $ConfigTemplatePath
}

if (-not [string]::IsNullOrWhiteSpace($configSource)) {
    try {
        . $configSource
        Add-Check -Name "ConfigLoads" -Passed $true -Details "Loaded config from $configSource." -Severity "info"
    } catch {
        Add-Check -Name "ConfigLoads" -Passed $false -Details "Unable to load config from $configSource. $($_.Exception.Message)" -Severity "error"
    }
} else {
    Add-Check -Name "ConfigLoads" -Passed $false -Details "No config source available to load." -Severity "error"
}

$defaultVBox = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$vboxPath = if ($VBoxManage) { [string]$VBoxManage } else { $defaultVBox }
$vboxOk = Test-Path $vboxPath
$vboxDetails = "VBoxManage not found at $vboxPath."
if ($vboxOk) {
    $vboxDetails = "VBoxManage found at $vboxPath."
}
Add-Check -Name "VBoxManagePath" -Passed $vboxOk -Details $vboxDetails -Severity "error"

$vmSetupScript = Join-Path $LabRoot "vms\setup-client01-services01-vms.ps1"
$vmSetupOk = Test-Path $vmSetupScript
$vmSetupDetails = "VM setup script missing at $vmSetupScript."
if ($vmSetupOk) {
    $vmSetupDetails = "VM setup script found."
}
Add-Check -Name "VmSetupScript" -Passed $vmSetupOk -Details $vmSetupDetails -Severity "error"

$bridgeScripts = @(
    (Join-Path $LabRoot "ticket-engine\bridge\Invoke-BridgeQueueRefill.ps1"),
    (Join-Path $LabRoot "ticket-engine\bridge\Invoke-BridgeState.ps1"),
    (Join-Path $LabRoot "ticket-engine\bridge\Invoke-BridgeVerifierPoll.ps1")
)

$missingBridge = @($bridgeScripts | Where-Object { -not (Test-Path $_) })
$bridgeOk = $missingBridge.Count -eq 0
$bridgeDetails = "Missing bridge scripts: $($missingBridge -join ', ')"
if ($bridgeOk) {
    $bridgeDetails = "Bridge scripts are present."
}
Add-Check -Name "BridgeScripts" -Passed $bridgeOk -Details $bridgeDetails -Severity "error"

$virtualizationEnabled = $false
try {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    if ($cpu -and $cpu.VirtualizationFirmwareEnabled) {
        $virtualizationEnabled = [bool]$cpu.VirtualizationFirmwareEnabled
    }
} catch {
    $virtualizationEnabled = $false
}
$virtualizationDetails = "Unable to verify virtualization firmware or it appears disabled."
if ($virtualizationEnabled) {
    $virtualizationDetails = "CPU virtualization firmware is enabled."
}
Add-Check -Name "VirtualizationFirmware" -Passed $virtualizationEnabled -Details $virtualizationDetails -Severity "warning"

$isoWinServer = if ($ISO_WinServer) { [string]$ISO_WinServer } else { Join-Path $LabRoot "isos\WinServer2022.iso" }
$isoWin11 = if ($ISO_Win11) { [string]$ISO_Win11 } else { Join-Path $LabRoot "isos\Windows11.iso" }
$isoUbuntu = if ($ISO_Ubuntu) { [string]$ISO_Ubuntu } else { Join-Path $LabRoot "isos\Ubuntu2204.iso" }

$isoChecks = @(
    @{ name = "ISO_WinServer"; path = $isoWinServer },
    @{ name = "ISO_Win11"; path = $isoWin11 },
    @{ name = "ISO_Ubuntu"; path = $isoUbuntu }
)

foreach ($iso in $isoChecks) {
    $exists = Test-Path $iso.path
    $severity = if ($RequireIsos) { "error" } else { "warning" }
    $isoDetails = "$($iso.name) missing at $($iso.path)."
    if ($exists) {
        $isoDetails = "$($iso.name) found at $($iso.path)."
    }
    Add-Check -Name $iso.name -Passed $exists -Details $isoDetails -Severity $severity
}

$gitAvailable = [bool](Get-Command git -ErrorAction SilentlyContinue)
$gitDetails = "Git is not installed or not in PATH."
if ($gitAvailable) {
    $gitDetails = "Git is available."
}
Add-Check -Name "GitAvailable" -Passed $gitAvailable -Details $gitDetails -Severity "warning"

$blockingErrors = @($checks | Where-Object { -not $_.passed -and $_.severity -eq "error" })
$result = [pscustomobject]@{
    passed = ($blockingErrors.Count -eq 0)
    configSource = $configSource
    checks = $checks
    blockingErrorCount = $blockingErrors.Count
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 10
} else {
    $result
}

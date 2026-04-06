[CmdletBinding()]
param(
    [string]$LabRoot = "C:\SysAdminArena",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [string]$TemplatePath = "C:\SysAdminArena\config.template.ps1",
    [switch]$ForceConfigFromTemplate,
    [switch]$RequireIsos,
    [switch]$SkipVmCreate,
    [switch]$IncludeCoreVms,
    [switch]$EnableUnattendedInstall,
    [string]$UnattendedUser = "arenaadmin",
    [string]$UnattendedPassword = "",
    [switch]$StartVMs,
    [string]$HostOnlyAdapterName = "",
    [switch]$SkipSmokeTest,
    [int]$SmokeTargetActive = 1,
    [switch]$UseRealOsTicketSmokeTest,
    [switch]$RunFinalize,
    [switch]$FinalizeAllowNonOperatorHost,
    [switch]$FinalizeJoinDomainIfNeeded,
    [switch]$FinalizeInstallRSAT,
    [switch]$FinalizeSkipAdSeed,
    [switch]$FinalizeSkipBaselines,
    [switch]$FinalizeSkipLocalSeatSetup,
    [switch]$FinalizeNoRemoting,
    [PSCredential]$Credential,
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

$bootstrapRoot = Join-Path $LabRoot "bootstrap"
$prereqScript = Join-Path $bootstrapRoot "Test-Prereqs.ps1"
$initConfigScript = Join-Path $bootstrapRoot "Initialize-Config.ps1"
$smokeScript = Join-Path $bootstrapRoot "Run-SmokeTest.ps1"
$finalizeScript = Join-Path $bootstrapRoot "Finalize-TicketReady.ps1"
$vmCreateScript = if ($IncludeCoreVms) {
    Join-Path $LabRoot "vms\setup-all-lab-vms.ps1"
} else {
    Join-Path $LabRoot "vms\setup-client01-services01-vms.ps1"
}

if ($SmokeTargetActive -lt 1) {
    throw "SmokeTargetActive must be at least 1."
}

foreach ($requiredScript in @($prereqScript, $initConfigScript, $vmCreateScript, $smokeScript, $finalizeScript)) {
    if (-not (Test-Path $requiredScript)) {
        throw "Required script missing: $requiredScript"
    }
}

$totalSteps = if ($RunFinalize) { 5 } else { 4 }

Write-Host "[1/$totalSteps] Checking prerequisites..." -ForegroundColor Cyan
$prereq = & $prereqScript -LabRoot $LabRoot -ConfigPath $ConfigPath -ConfigTemplatePath $TemplatePath -RequireIsos:$RequireIsos
if (-not $prereq.passed) {
    $blocking = @($prereq.checks | Where-Object { -not $_.passed -and $_.severity -eq "error" })
    $blockingText = @($blocking | ForEach-Object { $_.details }) -join " | "
    throw "Prerequisite checks failed: $blockingText"
}

Write-Host "[2/$totalSteps] Initializing config..." -ForegroundColor Cyan
$initParams = @{
    LabRoot = $LabRoot
    TemplatePath = $TemplatePath
    ConfigPath = $ConfigPath
    Force = $ForceConfigFromTemplate
}

foreach ($opt in @(
    "WinServerIso",
    "Win11Iso",
    "UbuntuIso",
    "VBoxManagePath",
    "VmStoragePath",
    "OsTicketApiKey",
    "OsTicketApiUrl",
    "OsTicketAutomationUrl",
    "OsTicketAutomationToken",
    "OperatorSeatHost",
    "TicketPlatformHost"
)) {
    if ($PSBoundParameters.ContainsKey($opt)) {
        $initParams[$opt] = $PSBoundParameters[$opt]
    }
}

$configInit = & $initConfigScript @initParams

$vmResult = $null
if (-not $SkipVmCreate) {
    if ($IncludeCoreVms) {
        Write-Host "[3/$totalSteps] Creating/updating DC01, MEMBERSRV01, CLIENT01, SERVICES01 VMs..." -ForegroundColor Cyan
    } else {
        Write-Host "[3/$totalSteps] Creating/updating CLIENT01 and SERVICES01 VMs..." -ForegroundColor Cyan
    }

    $vmParams = @{
        ConfigPath = $ConfigPath
        StartVMs = $StartVMs
    }

    if (-not [string]::IsNullOrWhiteSpace($HostOnlyAdapterName)) {
        $vmParams.HostOnlyAdapterName = $HostOnlyAdapterName
    }

    if ($IncludeCoreVms) {
        $vmParams.EnableUnattendedInstall = $EnableUnattendedInstall
        $vmParams.UnattendedUser = $UnattendedUser
        if (-not [string]::IsNullOrWhiteSpace($UnattendedPassword)) {
            $vmParams.UnattendedPassword = $UnattendedPassword
        }
    }

    $vmRaw = & $vmCreateScript @vmParams
    if ($vmRaw -is [string]) {
        $vmResult = $vmRaw | ConvertFrom-Json
    } else {
        $vmResult = $vmRaw
    }
} else {
    Write-Host "[3/$totalSteps] VM creation skipped by flag." -ForegroundColor Yellow
}

$smokeResult = $null
$finalizeResult = $null

$runStandaloneSmoke = (-not $SkipSmokeTest) -and (-not $RunFinalize)
if ($runStandaloneSmoke) {
    Write-Host "[4/$totalSteps] Running smoke test..." -ForegroundColor Cyan
    $smokeParams = @{
        LabRoot = $LabRoot
        ConfigPath = $ConfigPath
        TargetActive = $SmokeTargetActive
    }

    if ($UseRealOsTicketSmokeTest) {
        $smokeParams.UseRealOsTicket = $true
    }

    if ($Credential) {
        $smokeParams.Credential = $Credential
    }

    $smokeResult = & $smokeScript @smokeParams
} elseif (-not $SkipSmokeTest -and $RunFinalize) {
    Write-Host "[4/$totalSteps] Host smoke test skipped because -RunFinalize is enabled." -ForegroundColor Yellow
} else {
    Write-Host "[4/$totalSteps] Smoke test skipped by flag." -ForegroundColor Yellow
}

if ($RunFinalize) {
    Write-Host "[5/$totalSteps] Running ticket-ready finalizer..." -ForegroundColor Cyan

    $finalizeParams = @{
        LabRoot = $LabRoot
        ConfigPath = $ConfigPath
        TargetActive = $SmokeTargetActive
    }

    if ($SkipSmokeTest) {
        $finalizeParams.SkipSmokeTest = $true
    }
    if ($UseRealOsTicketSmokeTest) {
        $finalizeParams.UseRealOsTicketSmokeTest = $true
    }
    if ($Credential) {
        $finalizeParams.Credential = $Credential
    }
    if ($FinalizeJoinDomainIfNeeded) {
        $finalizeParams.JoinDomainIfNeeded = $true
    }
    if ($FinalizeAllowNonOperatorHost) {
        $finalizeParams.AllowNonOperatorHost = $true
    }
    if ($FinalizeInstallRSAT) {
        $finalizeParams.InstallRSAT = $true
    }
    if ($FinalizeSkipAdSeed) {
        $finalizeParams.SkipAdSeed = $true
    }
    if ($FinalizeSkipBaselines) {
        $finalizeParams.SkipBaselines = $true
    }
    if ($FinalizeSkipLocalSeatSetup) {
        $finalizeParams.SkipLocalSeatSetup = $true
    }
    if ($FinalizeNoRemoting) {
        $finalizeParams.NoRemoting = $true
    }

    $finalizeResult = & $finalizeScript @finalizeParams
}

$next = @()
if ($RunFinalize) {
    if ($finalizeResult -and $finalizeResult.ticketReady) {
        $next += "Lab is ticket-ready. Start the worker on CLIENT01 for normal gameplay."
    } else {
        $next += "Review finalizer checks and rerun Finalize-TicketReady.ps1 on CLIENT01 after fixing blockers."
    }
} else {
    $next += "If VMs are newly created, complete OS installs in CLIENT01 and SERVICES01."
    if ($IncludeCoreVms) {
        $next += "If DC01 or MEMBERSRV01 unattended install fails, complete those OS installs manually from ISO and continue."
    }
    $next += "On CLIENT01, run: powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Finalize-TicketReady.ps1 -Credential (Get-Credential -UserName CORP\Administrator)"
    $next += "Use Start-BridgeWorker.ps1 on CLIENT01 for normal gameplay."
}

$result = [pscustomobject]@{
    completedAt = (Get-Date).ToString("s")
    labRoot = $LabRoot
    configPath = $ConfigPath
    prerequisites = $prereq
    configInitialization = $configInit
    vmProvisioning = $vmResult
    smokeTest = $smokeResult
    finalization = $finalizeResult
    next = $next
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 14
} else {
    $result
}

[CmdletBinding()]
param(
    [string]$LabRoot = "C:\SysAdminArena",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [switch]$RequireIsos = $true,
    [switch]$IncludeCoreVms = $true,
    [switch]$EnableUnattendedInstall = $true,
    [switch]$StartVMs = $true,
    [string]$HostOnlyAdapterName = "",
    [string]$UnattendedUser = "arenaadmin",
    [string]$UnattendedPassword = "",
    [int]$TargetActive = 1,
    [switch]$SkipServices01Automation,
    [switch]$SkipServices01ReadinessCheck,
    [switch]$ApplyServices01Lockdown,
    [switch]$AllowServices01SetupDirectory,
    [switch]$AllowServices01PluginDisabled,
    [switch]$AllowServices01ApiKeyMissing,
    [switch]$TryServices01AutoRemediation,
    [switch]$SyncServicesApiKeyToConfig,
    [switch]$RunServices01EventProbe,
    [switch]$RequireServices01EventProbe,
    [switch]$RunServices01PluginEventScan,
    [switch]$RequireServices01PluginEventSeen,
    [int]$ServicesPluginEventScanLimit = 500,
    [switch]$UseRealOsTicketSmokeInFinalize,
    [string]$ServicesSshHost = "",
    [string]$ServicesSshUser = "",
    [string]$ServicesApiClientIp = "",
    [int]$ServicesBridgeEndpointPort = 8087,
    [string]$ServicesOsTicketDbName = "osticket",
    [string]$ServicesOsTicketDbUser = "osticket",
    [string]$ServicesOsTicketDbPassword = "",
    [string]$ServicesBridgeAutomationToken = "",
    [int]$ServicesSshTimeoutMinutes = 25,
    [switch]$TryRemoteDcBootstrap,
    [PSCredential]$DcBootstrapCredential,
    [switch]$TryRemoteClientFinalize,
    [PSCredential]$ClientFinalizeCredential,
    [PSCredential]$DomainCredential,
    [string]$ReportPath = "",
    [switch]$CompactReport,
    [switch]$FailOnBlockers,
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $ConfigPath)) {
    throw "Config file not found: $ConfigPath"
}

. $ConfigPath

function Convert-MaybeJson {
    param($InputValue)

    if ($null -eq $InputValue) {
        return $null
    }

    if ($InputValue -is [string]) {
        try {
            return $InputValue | ConvertFrom-Json
        } catch {
            return $InputValue
        }
    }

    return $InputValue
}

function Wait-ForTcp {
    param(
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][int]$Port,
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds,
        [int]$IntervalSeconds = 10
    )

    $stopAt = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $stopAt) {
        try {
            $test = Test-NetConnection -ComputerName $ComputerName -Port $Port -WarningAction SilentlyContinue
            if ($test.TcpTestSucceeded) {
                return $true
            }
        } catch {
        }

        Start-Sleep -Seconds $IntervalSeconds
    }

    return $false
}

function Add-Stage {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][bool]$Success,
        [Parameter(Mandatory = $true)][string]$Details,
        $Data
    )

    $script:stages += [pscustomobject]@{
        name = $Name
        success = $Success
        details = $Details
        data = $Data
    }
}

function Add-Blocker {
    param([Parameter(Mandatory = $true)][string]$Message)
    $script:blockers += $Message
}

function Resolve-ReportPath {
    param(
        [Parameter(Mandatory = $true)][string]$RequestedPath,
        [Parameter(Mandatory = $true)][string]$BasePath
    )

    if ([System.IO.Path]::IsPathRooted($RequestedPath)) {
        return $RequestedPath
    }

    return (Join-Path $BasePath $RequestedPath)
}

function Ensure-ParentDirectory {
    param([Parameter(Mandatory = $true)][string]$Path)

    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -Path $parent -ItemType Directory -Force | Out-Null
    }
}

$installScript = Join-Path $LabRoot "bootstrap\Install-SysAdminArena.ps1"
$initConfigScript = Join-Path $LabRoot "bootstrap\Initialize-Config.ps1"
$servicesScript = Join-Path $LabRoot "bootstrap\Install-Services01Automation.ps1"
$servicesReadinessScript = Join-Path $LabRoot "bootstrap\Test-Services01Readiness.ps1"
$dcScript = Join-Path $LabRoot "vms\dc01\setup-domain-controller.ps1"
$finalizeScript = Join-Path $LabRoot "bootstrap\Finalize-TicketReady.ps1"

foreach ($required in @($installScript, $initConfigScript, $servicesScript, $servicesReadinessScript, $dcScript, $finalizeScript)) {
    if (-not (Test-Path $required)) {
        throw "Required script missing: $required"
    }
}

$servicesHost = if (-not [string]::IsNullOrWhiteSpace($ServicesSshHost)) {
    $ServicesSshHost
} elseif ($IP_SERVICES01) {
    [string]$IP_SERVICES01
} elseif ($TicketPlatformHost) {
    [string]$TicketPlatformHost
} else {
    "192.168.100.60"
}

$servicesUser = if (-not [string]::IsNullOrWhiteSpace($ServicesSshUser)) {
    $ServicesSshUser
} elseif ($LinuxAdminUser) {
    [string]$LinuxAdminUser
} else {
    "arenaadmin"
}

$operatorHost = if ($OperatorSeatHost) { [string]$OperatorSeatHost } else { "CLIENT01" }
$dcHost = if ($IP_DC01) { [string]$IP_DC01 } else { "DC01" }

$stages = @()
$blockers = @()
$installResult = $null
$servicesResult = $null
$servicesReadinessResult = $null
$servicesConfigSyncResult = $null
$dcBootstrapResult = $null
$finalizeResult = $null

try {
    $installParams = @{
        LabRoot = $LabRoot
        ConfigPath = $ConfigPath
        RequireIsos = $RequireIsos
        IncludeCoreVms = $IncludeCoreVms
        EnableUnattendedInstall = $EnableUnattendedInstall
        StartVMs = $StartVMs
        SkipSmokeTest = $true
        SkipVmCreate = $false
    }

    if (-not [string]::IsNullOrWhiteSpace($HostOnlyAdapterName)) {
        $installParams.HostOnlyAdapterName = $HostOnlyAdapterName
    }

    if (-not [string]::IsNullOrWhiteSpace($UnattendedUser)) {
        $installParams.UnattendedUser = $UnattendedUser
    }

    if (-not [string]::IsNullOrWhiteSpace($UnattendedPassword)) {
        $installParams.UnattendedPassword = $UnattendedPassword
    }

    $installRaw = & $installScript @installParams
    $installResult = Convert-MaybeJson -InputValue $installRaw
    Add-Stage -Name "HostProvision" -Success $true -Details "VM provisioning stage completed." -Data $installResult
} catch {
    Add-Stage -Name "HostProvision" -Success $false -Details $_.Exception.Message -Data $null
    Add-Blocker "Host provisioning failed: $($_.Exception.Message)"
}

if (-not $SkipServices01Automation) {
    if (-not [string]::IsNullOrWhiteSpace($ServicesOsTicketDbPassword)) {
        $sshUp = Wait-ForTcp -ComputerName $servicesHost -Port 22 -TimeoutSeconds ($ServicesSshTimeoutMinutes * 60)
        if ($sshUp) {
            try {
                $servicesParams = @{
                    LabRoot = $LabRoot
                    ConfigPath = $ConfigPath
                    ServicesHost = $servicesHost
                    ServicesUser = $servicesUser
                    OsTicketDbPassword = $ServicesOsTicketDbPassword
                }

                if (-not [string]::IsNullOrWhiteSpace($ServicesBridgeAutomationToken)) {
                    $servicesParams.BridgeAutomationToken = $ServicesBridgeAutomationToken
                }

                $servicesRaw = & $servicesScript @servicesParams
                $servicesResult = Convert-MaybeJson -InputValue $servicesRaw
                Add-Stage -Name "Services01Automation" -Success $true -Details "SERVICES01 automation completed." -Data $servicesResult
            } catch {
                Add-Stage -Name "Services01Automation" -Success $false -Details $_.Exception.Message -Data $null
                Add-Blocker "SERVICES01 automation failed: $($_.Exception.Message)"
            }
        } else {
            Add-Stage -Name "Services01Automation" -Success $false -Details "SSH did not become reachable on $servicesHost:22 within timeout." -Data $null
            Add-Blocker "SERVICES01 SSH unavailable on $servicesHost:22."
        }
    } else {
        Add-Stage -Name "Services01Automation" -Success $false -Details "Skipped because ServicesOsTicketDbPassword was not provided." -Data $null
        Add-Blocker "SERVICES01 automation skipped: provide -ServicesOsTicketDbPassword."
    }
} else {
    Add-Stage -Name "Services01Automation" -Success $true -Details "Skipped by flag." -Data $null
}

if (-not $SkipServices01ReadinessCheck) {
    $sshUpForReadiness = Wait-ForTcp -ComputerName $servicesHost -Port 22 -TimeoutSeconds ($ServicesSshTimeoutMinutes * 60)
    if ($sshUpForReadiness) {
        try {
            $readinessParams = @{
                LabRoot = $LabRoot
                ConfigPath = $ConfigPath
                ServicesHost = $servicesHost
                ServicesUser = $servicesUser
                OsTicketDbName = $ServicesOsTicketDbName
                OsTicketDbUser = $ServicesOsTicketDbUser
                BridgeEndpointPort = $ServicesBridgeEndpointPort
                RequirePluginEnabled = (-not $AllowServices01PluginDisabled)
                RequireSetupRemoved = (-not $AllowServices01SetupDirectory)
                RequireApiKeyForClient = (-not $AllowServices01ApiKeyMissing)
                RequireEventIngestRoundTrip = $RequireServices01EventProbe
                RunEventIngestProbe = ($RunServices01EventProbe -or $RequireServices01EventProbe)
                RequirePluginOriginEventSeen = $RequireServices01PluginEventSeen
                RunPluginOriginEventScan = ($RunServices01PluginEventScan -or $RequireServices01PluginEventSeen)
                PluginOriginEventScanLimit = $ServicesPluginEventScanLimit
                ApplyLockdown = $ApplyServices01Lockdown
                AutoEnablePlugin = $TryServices01AutoRemediation
                AutoRegisterPlugin = $TryServices01AutoRemediation
                AutoProvisionApiKey = $TryServices01AutoRemediation
                IncludeApiKeyInOutput = $SyncServicesApiKeyToConfig
                AsJson = $true
            }

            if (-not [string]::IsNullOrWhiteSpace($ServicesOsTicketDbPassword)) {
                $readinessParams.OsTicketDbPassword = $ServicesOsTicketDbPassword
            }

            if (-not [string]::IsNullOrWhiteSpace($ServicesApiClientIp)) {
                $readinessParams.ApiClientIp = $ServicesApiClientIp
            }

            if (-not [string]::IsNullOrWhiteSpace($ServicesBridgeAutomationToken)) {
                $readinessParams.BridgeAutomationToken = $ServicesBridgeAutomationToken
            }

            $readinessRaw = & $servicesReadinessScript @readinessParams
            $servicesReadinessResult = Convert-MaybeJson -InputValue $readinessRaw

            $readinessPassed = $false
            if ($servicesReadinessResult -and $servicesReadinessResult.PSObject.Properties["passed"]) {
                $readinessPassed = [bool]$servicesReadinessResult.passed
            }

            $readinessDetails = if ($readinessPassed) {
                "SERVICES01 readiness checks passed."
            } else {
                "SERVICES01 readiness checks reported blocking failures."
            }

            Add-Stage -Name "Services01Readiness" -Success $readinessPassed -Details $readinessDetails -Data $servicesReadinessResult

            if (-not $readinessPassed) {
                $failedChecks = @()
                if ($servicesReadinessResult -and $servicesReadinessResult.PSObject.Properties["checks"]) {
                    $failedChecks = @($servicesReadinessResult.checks | Where-Object { -not $_.passed -and $_.severity -eq "error" })
                }

                if ($failedChecks.Count -gt 0) {
                    foreach ($check in $failedChecks) {
                        Add-Blocker "SERVICES01 readiness check '$($check.name)' failed: $($check.details)"
                    }
                } else {
                    Add-Blocker "SERVICES01 readiness checks failed. Run Test-Services01Readiness.ps1 for full details."
                }
            }

            if ($SyncServicesApiKeyToConfig) {
                $apiKeyValue = ""
                if ($servicesReadinessResult -and $servicesReadinessResult.PSObject.Properties["apiKey"]) {
                    $apiKeyObj = $servicesReadinessResult.apiKey
                    if ($apiKeyObj -and $apiKeyObj.PSObject.Properties["value"]) {
                        $apiKeyValue = [string]$apiKeyObj.value
                    }
                }

                if ([string]::IsNullOrWhiteSpace($apiKeyValue) -or ($apiKeyValue -eq "present")) {
                    Add-Stage -Name "Services01ConfigSync" -Success $false -Details "API key value not available from readiness output." -Data $null
                    Add-Blocker "SERVICES01 config sync requested, but API key value is unavailable. Rerun with -TryServices01AutoRemediation and completed osTicket wizard state."
                } else {
                    try {
                        $syncParams = @{
                            LabRoot = $LabRoot
                            ConfigPath = $ConfigPath
                            OsTicketApiKey = $apiKeyValue
                            OsTicketApiUrl = "http://$servicesHost/osticket/api/tickets.json"
                            OsTicketAutomationUrl = "http://${servicesHost}:$ServicesBridgeEndpointPort/bridge/v1"
                        }

                        $syncRaw = & $initConfigScript @syncParams
                        $servicesConfigSyncResult = Convert-MaybeJson -InputValue $syncRaw
                        Add-Stage -Name "Services01ConfigSync" -Success $true -Details "Config updated with osTicket API key and endpoint URLs." -Data $servicesConfigSyncResult
                    } catch {
                        Add-Stage -Name "Services01ConfigSync" -Success $false -Details $_.Exception.Message -Data $null
                        Add-Blocker "SERVICES01 config sync failed: $($_.Exception.Message)"
                    }
                }
            }
        } catch {
            Add-Stage -Name "Services01Readiness" -Success $false -Details $_.Exception.Message -Data $null
            Add-Blocker "SERVICES01 readiness check failed: $($_.Exception.Message)"

            if ($SyncServicesApiKeyToConfig) {
                Add-Stage -Name "Services01ConfigSync" -Success $false -Details "Skipped because readiness stage failed." -Data $null
            }
        }
    } else {
        Add-Stage -Name "Services01Readiness" -Success $false -Details "SSH did not become reachable on $servicesHost:22 within timeout." -Data $null
        Add-Blocker "SERVICES01 readiness could not run: SSH unavailable on $servicesHost:22."

        if ($SyncServicesApiKeyToConfig) {
            Add-Stage -Name "Services01ConfigSync" -Success $false -Details "Skipped because readiness transport was unavailable." -Data $null
            Add-Blocker "SERVICES01 config sync could not run because SSH/readiness precondition failed."
        }
    }
} else {
    Add-Stage -Name "Services01Readiness" -Success $true -Details "Skipped by flag." -Data $null

    if ($SyncServicesApiKeyToConfig) {
        Add-Stage -Name "Services01ConfigSync" -Success $false -Details "Cannot sync config when readiness check is skipped." -Data $null
        Add-Blocker "SERVICES01 config sync requires readiness stage. Remove -SkipServices01ReadinessCheck."
    }
}

if ($TryRemoteDcBootstrap) {
    if ($null -eq $DcBootstrapCredential) {
        Add-Stage -Name "DcBootstrap" -Success $false -Details "TryRemoteDcBootstrap was set but DcBootstrapCredential was not provided." -Data $null
        Add-Blocker "DC bootstrap requires -DcBootstrapCredential when -TryRemoteDcBootstrap is used."
    } else {
        try {
            $dcRaw = Invoke-Command -ComputerName $dcHost -Credential $DcBootstrapCredential -ScriptBlock {
                param($ScriptPath, $ConfigPathRemote)
                & $ScriptPath -ConfigPath $ConfigPathRemote -AsJson
            } -ArgumentList $dcScript, $ConfigPath -ErrorAction Stop

            $dcBootstrapResult = Convert-MaybeJson -InputValue ($dcRaw | Out-String)
            Add-Stage -Name "DcBootstrap" -Success $true -Details "Remote DC bootstrap command completed." -Data $dcBootstrapResult
        } catch {
            Add-Stage -Name "DcBootstrap" -Success $false -Details $_.Exception.Message -Data $null
            Add-Blocker "Remote DC bootstrap failed. Run setup-domain-controller.ps1 in DC01 console."
        }
    }
} else {
    Add-Stage -Name "DcBootstrap" -Success $false -Details "Not attempted remotely."
    Add-Blocker "Run C:\SysAdminArena\vms\dc01\setup-domain-controller.ps1 on DC01 at least once after fresh install."
}

$localHost = $env:COMPUTERNAME.ToUpperInvariant()
$operatorUpper = $operatorHost.ToUpperInvariant()
$onOperatorSeat = ($localHost -eq $operatorUpper)

if ($onOperatorSeat) {
    try {
        $finalizeParams = @{
            LabRoot = $LabRoot
            ConfigPath = $ConfigPath
            TargetActive = $TargetActive
        }

        if ($DomainCredential) {
            $finalizeParams.Credential = $DomainCredential
        }

        if ($UseRealOsTicketSmokeInFinalize) {
            $finalizeParams.UseRealOsTicketSmokeTest = $true
        }

        $finalizeRaw = & $finalizeScript @finalizeParams
        $finalizeResult = Convert-MaybeJson -InputValue $finalizeRaw
        $ok = $false
        if ($finalizeResult -and $finalizeResult.PSObject.Properties["ticketReady"]) {
            $ok = [bool]$finalizeResult.ticketReady
        }

        Add-Stage -Name "ClientFinalize" -Success $ok -Details "Finalizer executed locally on operator seat." -Data $finalizeResult
        if (-not $ok) {
            Add-Blocker "Client finalizer completed but ticketReady=false. Review blockers in finalizer output."
        }
    } catch {
        Add-Stage -Name "ClientFinalize" -Success $false -Details $_.Exception.Message -Data $null
        Add-Blocker "Client finalizer failed: $($_.Exception.Message)"
    }
} elseif ($TryRemoteClientFinalize) {
    if ($null -eq $ClientFinalizeCredential) {
        Add-Stage -Name "ClientFinalize" -Success $false -Details "TryRemoteClientFinalize was set but ClientFinalizeCredential was not provided." -Data $null
        Add-Blocker "Provide -ClientFinalizeCredential to attempt remote finalizer on $operatorHost."
    } else {
        try {
            $finalizeRaw = Invoke-Command -ComputerName $operatorHost -Credential $ClientFinalizeCredential -ScriptBlock {
                param($ScriptPath, $ConfigPathRemote, $TargetActiveRemote, $UseRealSmokeRemote)

                $params = @{
                    ConfigPath = $ConfigPathRemote
                    TargetActive = $TargetActiveRemote
                    AsJson = $true
                }

                if ($UseRealSmokeRemote) {
                    $params.UseRealOsTicketSmokeTest = $true
                }

                & $ScriptPath @params
            } -ArgumentList $finalizeScript, $ConfigPath, $TargetActive, [bool]$UseRealOsTicketSmokeInFinalize -ErrorAction Stop

            $finalizeResult = Convert-MaybeJson -InputValue ($finalizeRaw | Out-String)
            $ok = $false
            if ($finalizeResult -and $finalizeResult.PSObject.Properties["ticketReady"]) {
                $ok = [bool]$finalizeResult.ticketReady
            }

            Add-Stage -Name "ClientFinalize" -Success $ok -Details "Remote finalizer invoked on $operatorHost." -Data $finalizeResult
            if (-not $ok) {
                Add-Blocker "Remote finalizer executed but ticketReady=false on $operatorHost."
            }
        } catch {
            Add-Stage -Name "ClientFinalize" -Success $false -Details $_.Exception.Message -Data $null
            Add-Blocker "Remote finalizer on $operatorHost failed. Run Finalize-TicketReady.ps1 directly on CLIENT01."
        }
    }
} else {
    Add-Stage -Name "ClientFinalize" -Success $false -Details "Not run because current host is $env:COMPUTERNAME and TryRemoteClientFinalize was not set." -Data $null
    Add-Blocker "Run Finalize-TicketReady.ps1 on $operatorHost, or rerun this orchestrator with -TryRemoteClientFinalize and credentials."
}

$ready = ($blockers.Count -eq 0)

$result = [pscustomobject]@{
    completedAt = (Get-Date).ToString("s")
    host = $env:COMPUTERNAME
    operatorSeatHost = $operatorHost
    servicesHost = $servicesHost
    readyForTickets = $ready
    stageCount = $stages.Count
    blockerCount = $blockers.Count
    stages = $stages
    blockers = $blockers
    hostProvision = $installResult
    servicesAutomation = $servicesResult
    servicesReadiness = $servicesReadinessResult
    servicesConfigSync = $servicesConfigSyncResult
    dcBootstrap = $dcBootstrapResult
    clientFinalize = $finalizeResult
    next = if ($ready) {
        @(
            "Start bridge worker on CLIENT01.",
            "Work tickets in osTicket UI."
        )
    } else {
        @(
            "Resolve blockers listed in blockers[].",
            "Rerun Invoke-OneClickProvision.ps1 after fixing blockers."
        )
    }
}

$outputResult = $result
if ($CompactReport) {
    $failedStages = @($stages | Where-Object { -not $_.success } | ForEach-Object {
        [pscustomobject]@{
            name = $_.name
            details = $_.details
        }
    })

    $outputResult = [pscustomobject]@{
        completedAt = $result.completedAt
        host = $result.host
        operatorSeatHost = $result.operatorSeatHost
        servicesHost = $result.servicesHost
        readyForTickets = $result.readyForTickets
        stageCount = $result.stageCount
        blockerCount = $result.blockerCount
        blockers = $result.blockers
        failedStages = $failedStages
        next = $result.next
    }
}

$resolvedReportPath = ""
if (-not [string]::IsNullOrWhiteSpace($ReportPath)) {
    $resolvedReportPath = Resolve-ReportPath -RequestedPath $ReportPath -BasePath $LabRoot
    Ensure-ParentDirectory -Path $resolvedReportPath
    ($outputResult | ConvertTo-Json -Depth 22) | Set-Content -Path $resolvedReportPath

    if ($outputResult.PSObject.Properties["reportPath"]) {
        $outputResult.reportPath = $resolvedReportPath
    } else {
        $outputResult | Add-Member -MemberType NoteProperty -Name reportPath -Value $resolvedReportPath
    }
}

if ($AsJson) {
    $outputResult | ConvertTo-Json -Depth 22
} else {
    $outputResult
}

if ($FailOnBlockers -and -not $ready) {
    exit 2
}
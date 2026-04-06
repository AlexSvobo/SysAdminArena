[CmdletBinding()]
param(
    [string]$LabRoot = "C:\SysAdminArena",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [PSCredential]$Credential,
    [switch]$SkipLocalSeatSetup,
    [switch]$AllowNonOperatorHost,
    [switch]$JoinDomainIfNeeded,
    [switch]$InstallRSAT,
    [switch]$SkipAdSeed,
    [switch]$SkipBaselines,
    [switch]$ProvisionServices01,
    [string]$ServicesSshHost = "",
    [string]$ServicesSshUser = "",
    [string]$ServicesOsTicketDbPassword = "",
    [string]$ServicesBridgeAutomationToken = "",
    [switch]$SkipSmokeTest,
    [switch]$UseRealOsTicketSmokeTest,
    [switch]$NoRemoting,
    [int]$TargetActive = 1,
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

if ($TargetActive -lt 1) {
    throw "TargetActive must be at least 1."
}

function Test-IsAdmin {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltinRole]::Administrator)
    } catch {
        return $false
    }
}

if (-not (Test-IsAdmin)) {
    throw "Finalize-TicketReady.ps1 must be run from an elevated PowerShell session."
}

if (-not (Test-Path $ConfigPath)) {
    throw "Config not found: $ConfigPath"
}

$bridgeCommonPath = Join-Path $LabRoot "ticket-engine\bridge\bridge-common.ps1"
$opsSeatScript = Join-Path $LabRoot "vms\client01\setup-client01-ops-seat.ps1"
$adSeedScript = Join-Path $LabRoot "ad-config\setup-ad.ps1"
$servicesInstallScript = Join-Path $LabRoot "bootstrap\Install-Services01Automation.ps1"
$smokeScript = Join-Path $LabRoot "bootstrap\Run-SmokeTest.ps1"
$stateScript = Join-Path $LabRoot "ticket-engine\bridge\Invoke-BridgeState.ps1"

foreach ($required in @($bridgeCommonPath, $smokeScript, $stateScript)) {
    if (-not (Test-Path $required)) {
        throw "Required script missing: $required"
    }
}

. $ConfigPath
. $bridgeCommonPath

$config = Get-BridgeConfig -ConfigPath $ConfigPath

$servicesAddress = [string]$config.TicketPlatformHost
if (-not [string]::IsNullOrWhiteSpace([string]$config.OsTicketApiUrl)) {
    try {
        $uri = [System.Uri]$config.OsTicketApiUrl
        if (-not [string]::IsNullOrWhiteSpace($uri.Host)) {
            $servicesAddress = $uri.Host
        }
    } catch {
        $servicesAddress = [string]$config.TicketPlatformHost
    }
}
if ([string]::IsNullOrWhiteSpace($servicesAddress)) {
    $servicesAddress = "SERVICES01"
}

$domainNetBIOS = if ($LabNetBIOS) { [string]$LabNetBIOS } else { "CORP" }

$checks = @()
$steps = @()
$baselineRuns = @()
$localSeatResult = $null
$adSeedResult = $null
$servicesInstallResult = $null
$smokeResult = $null
$bridgeState = $null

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

function Get-CandidateHosts {
    param([Parameter(Mandatory = $true)][string]$TargetHost)

    $candidates = @($TargetHost)
    $candidates += Get-BridgeHostAliases -HostName $TargetHost

    $domainSuffix = [string]$env:USERDNSDOMAIN
    if (-not [string]::IsNullOrWhiteSpace($domainSuffix)) {
        foreach ($host in @($candidates)) {
            if ($host -and $host -notlike "*.*") {
                $candidates += "$host.$domainSuffix"
            }
        }
    }

    return @($candidates | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
}

function Test-LabRemoting {
    param(
        [Parameter(Mandatory = $true)][string]$TargetHost,
        [PSCredential]$Credential,
        [switch]$NoRemoting
    )

    if (Test-BridgeHostLocal -TargetHost $TargetHost) {
        return [pscustomobject]@{
            passed = $true
            via = "local"
            details = "Target host resolves to local machine."
        }
    }

    if ($NoRemoting) {
        return [pscustomobject]@{
            passed = $false
            via = "disabled"
            details = "NoRemoting was set."
        }
    }

    $attempts = @()
    foreach ($candidate in (Get-CandidateHosts -TargetHost $TargetHost)) {
        try {
            $invokeParams = @{
                ComputerName = $candidate
                ScriptBlock = {
                    [pscustomobject]@{
                        computer = $env:COMPUTERNAME
                        user = (whoami)
                    }
                }
                ErrorAction = "Stop"
            }

            if ($Credential) {
                $invokeParams.Credential = $Credential
            }

            $response = Invoke-Command @invokeParams | Select-Object -First 1
            return [pscustomobject]@{
                passed = $true
                via = $candidate
                details = "Connected as $($response.user) on $($response.computer)."
            }
        } catch {
            $attempts += "$candidate => $($_.Exception.Message)"
        }
    }

    $detail = if ($attempts.Count -gt 0) {
        "Attempts failed: $($attempts -join ' || ')"
    } else {
        "No remoting candidates were available."
    }

    return [pscustomobject]@{
        passed = $false
        via = ""
        details = $detail
    }
}

function New-BaselineTask {
    param(
        [Parameter(Mandatory = $true)][string]$TargetHost,
        [Parameter(Mandatory = $true)][string]$ScriptPath,
        [hashtable]$Arguments = @{},
        [string]$TemplateId = "",
        [string]$Source = ""
    )

    return [pscustomobject]@{
        targetHost = $TargetHost
        scriptPath = $ScriptPath
        arguments = $Arguments
        templateId = $TemplateId
        source = $Source
    }
}

function Get-BaselineTaskKey {
    param([Parameter(Mandatory = $true)]$Task)

    $argJson = "{}"
    if ($Task.arguments -and $Task.arguments.Count -gt 0) {
        $argJson = ([pscustomobject]$Task.arguments | ConvertTo-Json -Compress -Depth 10)
    }

    return "$($Task.targetHost)|$($Task.scriptPath)|$argJson"
}

function Get-TemplateBaselineTask {
    param(
        [Parameter(Mandatory = $true)]$Template,
        [Parameter(Mandatory = $true)][string]$LabRoot,
        [Parameter(Mandatory = $true)][string]$DomainNetBIOS
    )

    $generatorScriptName = ""
    if ($Template.PSObject.Properties["generatorScript"] -and $Template.generatorScript) {
        $generatorScriptName = [System.IO.Path]::GetFileName([string]$Template.generatorScript).ToLowerInvariant()
    }

    $targetHost = if ($Template.PSObject.Properties["host"] -and $Template.host) {
        [string]$Template.host
    } else {
        ""
    }

    $generatorArgs = ConvertTo-BridgeHashtable -InputObject $Template.generatorArgs
    $verifierArgs = ConvertTo-BridgeHashtable -InputObject $Template.verifierArgs

    switch ($generatorScriptName) {
        "acc-01-lockout.ps1" {
            $args = @{}
            if ($generatorArgs.ContainsKey("UserSam")) {
                $args.UserSam = [string]$generatorArgs["UserSam"]
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\dc01\setup-accounts-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "acc-02-account-disabled.ps1" {
            $args = @{}
            if ($generatorArgs.ContainsKey("UserSam")) {
                $args.UserSam = [string]$generatorArgs["UserSam"]
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\dc01\setup-accounts-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "acc-04-wrong-group-membership.ps1" {
            $args = @{}
            foreach ($name in @("UserSam", "ExpectedGroup", "WrongGroup")) {
                if ($generatorArgs.ContainsKey($name)) {
                    $args[$name] = [string]$generatorArgs[$name]
                }
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\dc01\setup-acc04-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "dns-01-intranet-a-record-deleted.ps1" {
            $args = @{}
            foreach ($name in @("ZoneName", "RecordName", "TargetIPv4")) {
                if ($generatorArgs.ContainsKey($name)) {
                    $args[$name] = [string]$generatorArgs[$name]
                }
            }
            if (-not $args.ContainsKey("TargetIPv4") -and $verifierArgs.ContainsKey("ExpectedIPv4")) {
                $args.TargetIPv4 = [string]$verifierArgs["ExpectedIPv4"]
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\dc01\setup-dns-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "dns-02-forwarder-broken.ps1" {
            $args = @{}
            if ($verifierArgs.ContainsKey("ExpectedForwarders") -and $null -ne $verifierArgs["ExpectedForwarders"]) {
                $args.ExpectedForwarders = @($verifierArgs["ExpectedForwarders"] | ForEach-Object { [string]$_ })
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\dc01\setup-dns02-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "dns-03-reverse-zone-missing.ps1" {
            $args = @{}
            foreach ($name in @("ReverseZoneName", "DcIp", "MemberIp", "DcPtr", "MemberPtr")) {
                if ($generatorArgs.ContainsKey($name)) {
                    $args[$name] = [string]$generatorArgs[$name]
                }
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\dc01\setup-dns03-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "dhcp-02-wrong-dns-option.ps1" {
            $args = @{}
            if ($generatorArgs.ContainsKey("ScopeId")) {
                $args.ScopeId = [string]$generatorArgs["ScopeId"]
            }
            if ($verifierArgs.ContainsKey("ExpectedDns")) {
                $args.ExpectedDns = [string]$verifierArgs["ExpectedDns"]
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\dc01\setup-dhcp-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "gpo-01-hr-drive-map-link-disabled.ps1" {
            $args = @{}
            foreach ($name in @("GpoName", "HrOuDn")) {
                if ($generatorArgs.ContainsKey($name)) {
                    $args[$name] = [string]$generatorArgs[$name]
                }
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\dc01\setup-gpo-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "fs-01-hr-share-access-broken.ps1" {
            $args = @{
                DomainNetBIOS = $DomainNetBIOS
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\membersrv01\setup-fileservices.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "fs-02-finance-overprivileged.ps1" {
            $args = @{}
            foreach ($name in @("ShareName", "Path", "FinanceGroup")) {
                if ($generatorArgs.ContainsKey($name)) {
                    $args[$name] = [string]$generatorArgs[$name]
                }
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\membersrv01\setup-fs02-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "fs-03-share-missing.ps1" {
            $args = @{
                DomainNetBIOS = $DomainNetBIOS
            }
            foreach ($name in @("ShareName", "SharePath")) {
                if ($generatorArgs.ContainsKey($name)) {
                    $args[$name] = [string]$generatorArgs[$name]
                }
            }
            if (-not $args.ContainsKey("SharePath") -and $verifierArgs.ContainsKey("ExpectedPath")) {
                $args.SharePath = [string]$verifierArgs["ExpectedPath"]
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\membersrv01\setup-fs03-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "svc-01-member-service-stopped.ps1" {
            $args = @{}
            if ($generatorArgs.ContainsKey("ServiceName")) {
                $args.ServiceName = [string]$generatorArgs["ServiceName"]
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\membersrv01\setup-services-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        "svc-02-dns-service-stopped.ps1" {
            $args = @{}
            if ($generatorArgs.ContainsKey("ServiceName")) {
                $args.ServiceName = [string]$generatorArgs["ServiceName"]
            }
            return (New-BaselineTask -TargetHost $targetHost -ScriptPath (Join-Path $LabRoot "vms\dc01\setup-svc02-baseline.ps1") -Arguments $args -TemplateId $Template.id -Source $generatorScriptName)
        }
        default {
            return $null
        }
    }
}

function Get-BaselinePriority {
    param([Parameter(Mandatory = $true)]$Task)

    $name = [System.IO.Path]::GetFileName([string]$Task.scriptPath).ToLowerInvariant()
    switch ($name) {
        "setup-fileservices.ps1" { return 10 }
        "setup-fs02-baseline.ps1" { return 20 }
        "setup-fs03-baseline.ps1" { return 30 }
        default { return 100 }
    }
}

$localAliases = Get-BridgeHostAliases -HostName $env:COMPUTERNAME
$operatorAliases = Get-BridgeHostAliases -HostName $config.OperatorSeatHost
$isOperatorSeat = [bool](@($localAliases | Where-Object { $operatorAliases -contains $_ }).Count -gt 0)

Add-Check -Name "RunningOnOperatorSeat" -Passed $isOperatorSeat -Severity "warning" -Details "Current host: $env:COMPUTERNAME. Expected operator seat: $($config.OperatorSeatHost)."

if (-not $isOperatorSeat -and -not $AllowNonOperatorHost) {
    throw "Finalize-TicketReady.ps1 must run on $($config.OperatorSeatHost). Current host is $env:COMPUTERNAME. Use -AllowNonOperatorHost to override intentionally."
}

if ($NoRemoting) {
    Add-Check -Name "NoRemotingMode" -Passed $false -Severity "error" -Details "NoRemoting was set. Full multi-host ticket-ready automation requires remoting."
}

if (-not $SkipLocalSeatSetup) {
    if (-not (Test-Path $opsSeatScript)) {
        throw "Missing operator seat setup script: $opsSeatScript"
    }

    $seatParams = @{
        ConfigPath = $ConfigPath
    }

    if (-not $InstallRSAT) {
        $seatParams.SkipRSAT = $true
    }

    if ($NoRemoting) {
        $seatParams.SkipTrustedHosts = $true
    }

    $preDomainState = Get-CimInstance -ClassName Win32_ComputerSystem
    if (-not [bool]$preDomainState.PartOfDomain -and $JoinDomainIfNeeded) {
        if ($null -eq $Credential) {
            throw "JoinDomainIfNeeded was set but no -Credential was provided."
        }

        $seatParams.JoinDomain = $true
        $seatParams.DomainCredential = $Credential
    }

    try {
        $seatRaw = (& $opsSeatScript @seatParams 2>&1 | Out-String)
        $seatParsed = Convert-BridgeOutputToObject -RawText $seatRaw
        if ($null -eq $seatParsed) {
            throw "Could not parse operator seat setup output."
        }

        $localSeatResult = [pscustomobject]@{
            success = $true
            output = $seatParsed
        }

        $steps += [pscustomobject]@{
            step = "LocalSeatSetup"
            success = $true
            details = "setup-client01-ops-seat.ps1 completed."
        }

        Add-Check -Name "LocalSeatSetup" -Passed $true -Severity "info" -Details "Operator seat setup completed."

        if ([bool]$seatParsed.restartRequired) {
            Add-Check -Name "ClientRestartRequired" -Passed $false -Severity "error" -Details "CLIENT01 restart is required to finish domain join. Restart and rerun finalizer."

            $blocking = @($checks | Where-Object { -not $_.passed -and $_.severity -eq "error" })
            $resultEarly = [pscustomobject]@{
                completedAt = (Get-Date).ToString("s")
                host = $env:COMPUTERNAME
                operatorSeatHost = $config.OperatorSeatHost
                ticketPlatformHost = $config.TicketPlatformHost
                ticketReady = ($blocking.Count -eq 0)
                blockingErrorCount = $blocking.Count
                checks = $checks
                steps = $steps
                localSeatSetup = $localSeatResult
                adSeed = $null
                baselineSummary = [pscustomobject]@{
                    total = 0
                    failed = 0
                    passed = 0
                }
                baselineRuns = @()
                remoting = $null
                bridgeState = $null
                smokeTest = $null
                next = @(
                    "Restart CLIENT01.",
                    "Rerun Finalize-TicketReady.ps1 after reboot."
                )
            }

            if ($AsJson) {
                $resultEarly | ConvertTo-Json -Depth 20
            } else {
                $resultEarly
            }
            return
        }
    } catch {
        $localSeatResult = [pscustomobject]@{
            success = $false
            error = $_.Exception.Message
        }

        $steps += [pscustomobject]@{
            step = "LocalSeatSetup"
            success = $false
            details = $_.Exception.Message
        }

        Add-Check -Name "LocalSeatSetup" -Passed $false -Severity "error" -Details "Operator seat setup failed: $($_.Exception.Message)"
    }
} else {
    Add-Check -Name "LocalSeatSetup" -Passed $true -Severity "info" -Details "Skipped by flag."
}

$domainState = Get-CimInstance -ClassName Win32_ComputerSystem
$domainSeverity = if ($NoRemoting) { "warning" } else { "error" }
Add-Check -Name "DomainJoined" -Passed ([bool]$domainState.PartOfDomain) -Severity $domainSeverity -Details "PartOfDomain=$([bool]$domainState.PartOfDomain)"

$dcRemoting = Test-LabRemoting -TargetHost "DC01" -Credential $Credential -NoRemoting:$NoRemoting
$memberRemoting = Test-LabRemoting -TargetHost "MEMBERSRV01" -Credential $Credential -NoRemoting:$NoRemoting

$remotingSeverity = if ($NoRemoting) { "warning" } else { "error" }
Add-Check -Name "RemotingDC01" -Passed ([bool]$dcRemoting.passed) -Severity $remotingSeverity -Details $dcRemoting.details
Add-Check -Name "RemotingMEMBERSRV01" -Passed ([bool]$memberRemoting.passed) -Severity $remotingSeverity -Details $memberRemoting.details

if (-not $SkipAdSeed) {
    if (-not (Test-Path $adSeedScript)) {
        Add-Check -Name "AdSeed" -Passed $false -Severity "error" -Details "AD seed script missing: $adSeedScript"
        $adSeedResult = [pscustomobject]@{
            success = $false
            error = "Missing AD seed script."
        }
    } else {
        if ($NoRemoting -and -not (Test-BridgeHostLocal -TargetHost "DC01")) {
            $adSeedResult = [pscustomobject]@{
                success = $false
                skipped = $true
                error = "NoRemoting prevents running AD seed on DC01 from this host."
            }

            Add-Check -Name "AdSeed" -Passed $false -Severity "error" -Details $adSeedResult.error
        } else {
            $adRun = Invoke-BridgeScript -TargetHost "DC01" -ScriptPath $adSeedScript -NoRemoting:$NoRemoting -Credential $Credential
            $adSeedResult = [pscustomobject]@{
                success = [bool]$adRun.Success
                error = if ($adRun.Success) { "" } else { $adRun.Error }
            }

            $steps += [pscustomobject]@{
                step = "AdSeed"
                success = [bool]$adRun.Success
                details = if ($adRun.Success) { "AD seed completed on DC01." } else { $adRun.Error }
            }

            Add-Check -Name "AdSeed" -Passed ([bool]$adRun.Success) -Severity "error" -Details (if ($adRun.Success) { "AD seed completed on DC01." } else { "AD seed failed: $($adRun.Error)" })
        }
    }
} else {
    $adSeedResult = [pscustomobject]@{
        success = $true
        skipped = $true
    }
    Add-Check -Name "AdSeed" -Passed $true -Severity "info" -Details "Skipped by flag."
}

if (-not $SkipBaselines) {
    $templateTasks = @()
    $templates = Read-BridgeTemplates -TemplatePath $config.BridgeTemplatePath

    foreach ($template in $templates) {
        $task = Get-TemplateBaselineTask -Template $template -LabRoot $LabRoot -DomainNetBIOS $domainNetBIOS
        if ($task) {
            $templateTasks += $task
        }
    }

    $uniqueTaskMap = @{}
    foreach ($task in $templateTasks) {
        $taskKey = Get-BaselineTaskKey -Task $task
        if (-not $uniqueTaskMap.ContainsKey($taskKey)) {
            $uniqueTaskMap[$taskKey] = $task
        }
    }

    $orderedTasks = @($uniqueTaskMap.Values | Sort-Object @{ Expression = { Get-BaselinePriority -Task $_ } }, targetHost, scriptPath, templateId)

    foreach ($task in $orderedTasks) {
        if (-not (Test-Path $task.scriptPath)) {
            $baselineRuns += [pscustomobject]@{
                targetHost = $task.targetHost
                scriptPath = $task.scriptPath
                templateId = $task.templateId
                source = $task.source
                arguments = $task.arguments
                success = $false
                ready = $false
                skipped = $false
                error = "Baseline script missing: $($task.scriptPath)"
            }
            continue
        }

        if ($NoRemoting -and -not (Test-BridgeHostLocal -TargetHost $task.targetHost)) {
            $baselineRuns += [pscustomobject]@{
                targetHost = $task.targetHost
                scriptPath = $task.scriptPath
                templateId = $task.templateId
                source = $task.source
                arguments = $task.arguments
                success = $false
                ready = $false
                skipped = $true
                error = "NoRemoting prevents remote execution."
            }
            continue
        }

        $run = Invoke-BridgeScript -TargetHost $task.targetHost -ScriptPath $task.scriptPath -Arguments $task.arguments -NoRemoting:$NoRemoting -Credential $Credential
        $ready = [bool]$run.Success
        if ($run.Parsed -and $run.Parsed.PSObject.Properties["ready"]) {
            $ready = [bool]$run.Parsed.ready
        }

        $baselineRuns += [pscustomobject]@{
            targetHost = $task.targetHost
            scriptPath = $task.scriptPath
            templateId = $task.templateId
            source = $task.source
            arguments = $task.arguments
            success = [bool]$run.Success
            ready = $ready
            skipped = $false
            error = if ($run.Success) { "" } else { $run.Error }
        }
    }

    $failedBaselines = @($baselineRuns | Where-Object { -not $_.success -or -not $_.ready })
    Add-Check -Name "BaselineResets" -Passed ($failedBaselines.Count -eq 0) -Severity "error" -Details "Ran $($baselineRuns.Count) baseline tasks. Failed or not-ready: $($failedBaselines.Count)."

    $steps += [pscustomobject]@{
        step = "TemplateBaselineReset"
        success = ($failedBaselines.Count -eq 0)
        details = "Executed $($baselineRuns.Count) baseline tasks."
    }
} else {
    Add-Check -Name "BaselineResets" -Passed $true -Severity "info" -Details "Skipped by flag."
}

if ($ProvisionServices01) {
    if (-not (Test-Path $servicesInstallScript)) {
        Add-Check -Name "Services01Provision" -Passed $false -Severity "error" -Details "Missing script: $servicesInstallScript"
    } else {
        try {
            $servicesParams = @{
                LabRoot = $LabRoot
                ConfigPath = $ConfigPath
            }

            if (-not [string]::IsNullOrWhiteSpace($ServicesSshHost)) {
                $servicesParams.ServicesHost = $ServicesSshHost
            }
            if (-not [string]::IsNullOrWhiteSpace($ServicesSshUser)) {
                $servicesParams.ServicesUser = $ServicesSshUser
            }
            if (-not [string]::IsNullOrWhiteSpace($ServicesOsTicketDbPassword)) {
                $servicesParams.OsTicketDbPassword = $ServicesOsTicketDbPassword
            }
            if (-not [string]::IsNullOrWhiteSpace($ServicesBridgeAutomationToken)) {
                $servicesParams.BridgeAutomationToken = $ServicesBridgeAutomationToken
            }

            $servicesInstallResult = & $servicesInstallScript @servicesParams

            $steps += [pscustomobject]@{
                step = "Services01Provision"
                success = $true
                details = "SERVICES01 automation completed."
            }

            Add-Check -Name "Services01Provision" -Passed $true -Severity "info" -Details "SERVICES01 osTicket/endpoint/plugin automation executed."
        } catch {
            $servicesInstallResult = [pscustomobject]@{
                success = $false
                error = $_.Exception.Message
            }

            $steps += [pscustomobject]@{
                step = "Services01Provision"
                success = $false
                details = $_.Exception.Message
            }

            Add-Check -Name "Services01Provision" -Passed $false -Severity "error" -Details "SERVICES01 automation failed: $($_.Exception.Message)"
        }
    }
}

try {
    $bridgeState = (& $stateScript -Action summary -ConfigPath $ConfigPath) | ConvertFrom-Json
    Add-Check -Name "BridgeStateRead" -Passed $true -Severity "info" -Details "Bridge state summary loaded. Open=$($bridgeState.open), PendingClose=$($bridgeState.pendingClose)."
} catch {
    Add-Check -Name "BridgeStateRead" -Passed $false -Severity "error" -Details "Unable to read bridge state: $($_.Exception.Message)"
}

$osTicketReachable = $false
try {
    $netResult = Test-NetConnection -ComputerName $servicesAddress -Port 80 -WarningAction SilentlyContinue
    $osTicketReachable = [bool]$netResult.TcpTestSucceeded
} catch {
    $osTicketReachable = $false
}

$osTicketSeverity = if ($UseRealOsTicketSmokeTest) { "error" } else { "warning" }
Add-Check -Name "OsTicketHttpPort" -Passed $osTicketReachable -Severity $osTicketSeverity -Details "Checked $servicesAddress on TCP 80."

if ($UseRealOsTicketSmokeTest -and [string]::IsNullOrWhiteSpace([string]$config.OsTicketApiKey)) {
    Add-Check -Name "OsTicketApiKey" -Passed $false -Severity "error" -Details "UseRealOsTicketSmokeTest was requested, but OsTicketAPIKey is empty."
} elseif ($UseRealOsTicketSmokeTest) {
    Add-Check -Name "OsTicketApiKey" -Passed $true -Severity "info" -Details "OsTicketAPIKey is present."
}

if (-not $SkipSmokeTest) {
    try {
        $smokeParams = @{
            LabRoot = $LabRoot
            ConfigPath = $ConfigPath
            TargetActive = $TargetActive
        }

        if ($UseRealOsTicketSmokeTest) {
            $smokeParams.UseRealOsTicket = $true
        }
        if ($NoRemoting) {
            $smokeParams.NoRemoting = $true
        }
        if ($Credential) {
            $smokeParams.Credential = $Credential
        }

        $smokeResult = & $smokeScript @smokeParams
        Add-Check -Name "BridgeSmokeTest" -Passed ([bool]$smokeResult.passed) -Severity "error" -Details "Smoke test mode: $($smokeResult.mode)."

        $steps += [pscustomobject]@{
            step = "BridgeSmokeTest"
            success = [bool]$smokeResult.passed
            details = "Smoke test mode: $($smokeResult.mode)."
        }
    } catch {
        $smokeResult = [pscustomobject]@{
            passed = $false
            error = $_.Exception.Message
        }

        Add-Check -Name "BridgeSmokeTest" -Passed $false -Severity "error" -Details "Smoke test failed: $($_.Exception.Message)"

        $steps += [pscustomobject]@{
            step = "BridgeSmokeTest"
            success = $false
            details = $_.Exception.Message
        }
    }
} else {
    Add-Check -Name "BridgeSmokeTest" -Passed $true -Severity "info" -Details "Skipped by flag."
}

$blocking = @($checks | Where-Object { -not $_.passed -and $_.severity -eq "error" })
$ticketReady = ($blocking.Count -eq 0)

$next = @()
if ($ticketReady) {
    $next += "Start worker on $env:COMPUTERNAME: powershell -ExecutionPolicy Bypass -File $LabRoot\ticket-engine\bridge\Start-BridgeWorker.ps1 -IntervalSeconds 60"
} else {
    if (-not $isOperatorSeat) {
        $next += "Run this script from $($config.OperatorSeatHost) for normal operator workflow."
    }

    $failedChecks = @($blocking | Select-Object -ExpandProperty name)
    if ($failedChecks.Count -gt 0) {
        $next += "Fix blocking checks and rerun finalizer. Failed checks: $($failedChecks -join ', ')."
    }

    if (-not $osTicketReachable) {
        $next += "Validate SERVICES01/osTicket setup, then rerun finalizer."
    }
}

$failedBaselineCount = @($baselineRuns | Where-Object { -not $_.success -or -not $_.ready }).Count

$result = [pscustomobject]@{
    completedAt = (Get-Date).ToString("s")
    host = $env:COMPUTERNAME
    operatorSeatHost = $config.OperatorSeatHost
    ticketPlatformHost = $config.TicketPlatformHost
    ticketReady = $ticketReady
    blockingErrorCount = $blocking.Count
    checks = $checks
    steps = $steps
    localSeatSetup = $localSeatResult
    adSeed = $adSeedResult
    services01Provision = $servicesInstallResult
    baselineSummary = [pscustomobject]@{
        total = $baselineRuns.Count
        failed = $failedBaselineCount
        passed = ($baselineRuns.Count - $failedBaselineCount)
    }
    baselineRuns = $baselineRuns
    remoting = [pscustomobject]@{
        dc01 = $dcRemoting
        membersrv01 = $memberRemoting
    }
    bridgeState = $bridgeState
    smokeTest = $smokeResult
    next = $next
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 22
} else {
    $result
}
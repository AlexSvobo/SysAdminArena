param(
    [int]$TargetActive = 0,
    [switch]$NoRemoting,
    [PSCredential]$Credential,
    [switch]$SkipOsTicket,
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1"
)

$commonPath = Join-Path $PSScriptRoot "bridge-common.ps1"
. $commonPath

$config = Get-BridgeConfig -ConfigPath $ConfigPath
if ($TargetActive -le 0) {
    $TargetActive = $config.BridgeQueueDepth
}

if (-not (Test-BridgeHostLocal -TargetHost $config.OperatorSeatHost)) {
    Write-Warning "Recommended execution host is $($config.OperatorSeatHost). Current host is $env:COMPUTERNAME."
}

$templates = Read-BridgeTemplates -TemplatePath $config.BridgeTemplatePath
$state = Read-BridgeState -StatePath $config.BridgeStatePath

function Assert-BridgeStateWritable {
    param([Parameter(Mandatory = $true)][string]$StatePath)

    Ensure-ParentDirectory -Path $StatePath

    if (-not (Test-Path $StatePath)) {
        Initialize-BridgeStateFile -StatePath $StatePath
    }

    try {
        $raw = Get-Content -Path $StatePath -Raw -ErrorAction Stop
        Set-Content -Path $StatePath -Value $raw -ErrorAction Stop
    } catch {
        throw "Bridge state file is not writable: $StatePath. $($_.Exception.Message)"
    }
}

Assert-BridgeStateWritable -StatePath $config.BridgeStatePath

function New-OsTicketTicket {
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)]$Template,
        [Parameter(Mandatory = $true)][string]$BridgeId,
        [Parameter(Mandatory = $true)]$GeneratorResult,
        [switch]$SkipOsTicket
    )

    $messageLines = @($Template.messageTemplate)

    if ($GeneratorResult -and $GeneratorResult.details) {
        $messageLines += ""
        $messageLines += "Context: $($GeneratorResult.details)"
    }

    $messageLines += ""
    $messageLines += "Bridge ID: $BridgeId"
    $messageLines += "Template ID: $($Template.id)"
    $messageLines += "Simulation Host: $($Template.host)"

    $payload = [ordered]@{
        name = $Template.requesterName
        email = $Template.requesterEmail
        subject = $Template.subject
        message = ($messageLines -join "`n")
        source = "API"
        ip = "192.168.100.1"
    }

    if ($SkipOsTicket) {
        return [pscustomobject]@{
            Success = $true
            TicketRef = "LOCAL-$BridgeId"
            Response = [pscustomobject]@{ skipped = $true; reason = "SkipOsTicket" }
            Payload = $payload
        }
    }

    if ([string]::IsNullOrWhiteSpace($Config.OsTicketApiKey)) {
        throw "OsTicketAPIKey is empty. Set it in config.ps1 or OSTICKET_API_KEY environment variable."
    }

    if ([string]::IsNullOrWhiteSpace($Config.OsTicketApiUrl)) {
        throw "OsTicketApiUrl is empty. Set it in config.ps1."
    }

    $headers = @{
        "X-API-Key" = $Config.OsTicketApiKey
    }

    $timeoutSeconds = 20
    if ($Config.PSObject.Properties["OsTicketApiTimeoutSeconds"] -and [int]$Config.OsTicketApiTimeoutSeconds -gt 0) {
        $timeoutSeconds = [int]$Config.OsTicketApiTimeoutSeconds
    }

    $jsonPayload = $payload | ConvertTo-Json -Depth 10
    try {
        $webResponse = Invoke-WebRequest -Uri $Config.OsTicketApiUrl -Method Post -Headers $headers -ContentType "application/json" -Body $jsonPayload -UseBasicParsing -TimeoutSec $timeoutSeconds -ErrorAction Stop
    } catch {
        $statusCode = ""
        $statusDescription = ""
        $responseBody = ""

        if ($_.Exception.Response) {
            try {
                $statusCode = [string]([int]$_.Exception.Response.StatusCode)
            } catch {
                $statusCode = ""
            }

            try {
                $statusDescription = [string]$_.Exception.Response.StatusDescription
            } catch {
                $statusDescription = ""
            }

            try {
                $stream = $_.Exception.Response.GetResponseStream()
                if ($stream) {
                    $reader = New-Object System.IO.StreamReader($stream)
                    $responseBody = $reader.ReadToEnd()
                    $reader.Dispose()
                    $stream.Dispose()
                }
            } catch {
                $responseBody = ""
            }
        }

        $responseBody = ([string]$responseBody).Trim()
        if ($responseBody.Length -gt 300) {
            $responseBody = $responseBody.Substring(0, 300) + "..."
        }

        $detail = ""
        if (-not [string]::IsNullOrWhiteSpace($statusCode)) {
            $detail = "HTTP $statusCode"
            if (-not [string]::IsNullOrWhiteSpace($statusDescription)) {
                $detail += " $statusDescription"
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($responseBody)) {
            if (-not [string]::IsNullOrWhiteSpace($detail)) {
                $detail += "; "
            }
            $detail += "body=$responseBody"
        }

        if (-not [string]::IsNullOrWhiteSpace($detail)) {
            throw "osTicket API request failed: $detail"
        }

        throw "osTicket API request failed: $($_.Exception.Message)"
    }

    $responseBody = ""
    if ($null -ne $webResponse.Content) {
        $responseBody = ([string]$webResponse.Content).Trim()
    }

    $responseObject = $null
    if (-not [string]::IsNullOrWhiteSpace($responseBody)) {
        try {
            $responseObject = $responseBody | ConvertFrom-Json
        } catch {
            $responseObject = $responseBody
        }
    }

    $ticketRef = Get-OsTicketReference -ResponseObject $responseObject
    if ([string]::IsNullOrWhiteSpace($ticketRef)) {
        $locationHeader = ""
        if ($webResponse.Headers) {
            $locationHeader = [string]$webResponse.Headers["Location"]
        }

        if ($locationHeader -match '(\d+)(?!.*\d)') {
            $ticketRef = $matches[1]
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($ticketRef) -and [string]$ticketRef -eq [string]$webResponse.StatusCode) {
        # Some osTicket deployments return plain HTTP status text; do not treat that as a ticket reference.
        $ticketRef = ""
    }

    if ([string]::IsNullOrWhiteSpace($ticketRef)) {
        $ticketRef = "UNKNOWN-$BridgeId"
    }

    return [pscustomobject]@{
        Success = $true
        TicketRef = $ticketRef
        Response = [pscustomobject]@{
            statusCode = $webResponse.StatusCode
            location = if ($webResponse.Headers) { [string]$webResponse.Headers["Location"] } else { "" }
            body = $responseBody
            parsed = $responseObject
        }
        Payload = $payload
    }
}

$activeStatuses = @("open", "resolved-pending-close")
$activeTickets = @($state.tickets | Where-Object { $activeStatuses -contains $_.status })
$currentActiveCount = $activeTickets.Count
$created = @()
$errors = @()
$attemptedTemplateIds = @{}
$loopCount = 0
$maxLoopCount = [Math]::Max(($templates.Count * 4), 12)
$cooldownMinutes = [Math]::Max([int]$config.BridgeTemplateCooldownMinutes, 0)
$maxSameCategoryActive = [Math]::Max([int]$config.BridgeMaxSameCategoryActive, 0)
$stopOnOsTicketCreateError = if ($null -ne $config.BridgeStopOnOsTicketCreateError) { [bool]$config.BridgeStopOnOsTicketCreateError } else { $true }
$recoverOnOsTicketCreateError = if ($null -ne $config.BridgeRecoverOnOsTicketCreateError) { [bool]$config.BridgeRecoverOnOsTicketCreateError } else { $true }

function Get-TemplateRecoveryScriptPath {
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)]$Template
    )

    $scriptName = ""
    if ($Template.PSObject.Properties["generatorScript"] -and $Template.generatorScript) {
        $scriptName = [System.IO.Path]::GetFileName([string]$Template.generatorScript).ToLowerInvariant()
    }

    $labRoot = [string]$Config.LabRoot

    switch ($scriptName) {
        "acc-01-lockout.ps1" { return (Join-Path $labRoot "vms\dc01\setup-accounts-baseline.ps1") }
        "acc-02-account-disabled.ps1" { return (Join-Path $labRoot "vms\dc01\setup-accounts-baseline.ps1") }
        "acc-04-wrong-group-membership.ps1" { return (Join-Path $labRoot "vms\dc01\setup-acc04-baseline.ps1") }
        "dns-01-intranet-a-record-deleted.ps1" { return (Join-Path $labRoot "vms\dc01\setup-dns-baseline.ps1") }
        "dns-02-forwarder-broken.ps1" { return (Join-Path $labRoot "vms\dc01\setup-dns02-baseline.ps1") }
        "dns-03-reverse-zone-missing.ps1" { return (Join-Path $labRoot "vms\dc01\setup-dns03-baseline.ps1") }
        "dhcp-02-wrong-dns-option.ps1" { return (Join-Path $labRoot "vms\dc01\setup-dhcp-baseline.ps1") }
        "fs-01-hr-share-access-broken.ps1" { return (Join-Path $labRoot "vms\membersrv01\setup-fileservices.ps1") }
        "fs-02-finance-overprivileged.ps1" { return (Join-Path $labRoot "vms\membersrv01\setup-fs02-baseline.ps1") }
        "fs-03-share-missing.ps1" { return (Join-Path $labRoot "vms\membersrv01\setup-fs03-baseline.ps1") }
        "gpo-01-hr-drive-map-link-disabled.ps1" { return (Join-Path $labRoot "vms\dc01\setup-gpo-baseline.ps1") }
        "svc-01-member-service-stopped.ps1" { return (Join-Path $labRoot "vms\membersrv01\setup-services-baseline.ps1") }
        "svc-02-dns-service-stopped.ps1" { return (Join-Path $labRoot "vms\dc01\setup-svc02-baseline.ps1") }
    }

    # Backward-compatible fallback for legacy templates that may not define generatorScript.
    switch ([string]$Template.id) {
        "ACC-01" { return (Join-Path $labRoot "vms\dc01\setup-accounts-baseline.ps1") }
        "ACC-02" { return (Join-Path $labRoot "vms\dc01\setup-accounts-baseline.ps1") }
        "ACC-04" { return (Join-Path $labRoot "vms\dc01\setup-acc04-baseline.ps1") }
        "DNS-01" { return (Join-Path $labRoot "vms\dc01\setup-dns-baseline.ps1") }
        "DNS-02" { return (Join-Path $labRoot "vms\dc01\setup-dns02-baseline.ps1") }
        "DNS-03" { return (Join-Path $labRoot "vms\dc01\setup-dns03-baseline.ps1") }
        "DHCP-02" { return (Join-Path $labRoot "vms\dc01\setup-dhcp-baseline.ps1") }
        "FS-01" { return (Join-Path $labRoot "vms\membersrv01\setup-fileservices.ps1") }
        "FS-02" { return (Join-Path $labRoot "vms\membersrv01\setup-fs02-baseline.ps1") }
        "FS-03" { return (Join-Path $labRoot "vms\membersrv01\setup-fs03-baseline.ps1") }
        "GPO-01" { return (Join-Path $labRoot "vms\dc01\setup-gpo-baseline.ps1") }
        "SVC-01" { return (Join-Path $labRoot "vms\membersrv01\setup-services-baseline.ps1") }
        "SVC-02" { return (Join-Path $labRoot "vms\dc01\setup-svc02-baseline.ps1") }
        default { return "" }
    }
}

function Get-TemplateRecoveryArguments {
    param([Parameter(Mandatory = $true)]$Template)

    $args = @{}
    $templateArgs = ConvertTo-BridgeHashtable -InputObject $Template.generatorArgs
    $verifierArgs = ConvertTo-BridgeHashtable -InputObject $Template.verifierArgs
    $scriptName = ""

    if ($Template.PSObject.Properties["generatorScript"] -and $Template.generatorScript) {
        $scriptName = [System.IO.Path]::GetFileName([string]$Template.generatorScript).ToLowerInvariant()
    }

    switch ($scriptName) {
        "acc-01-lockout.ps1" {
            if ($templateArgs.ContainsKey("UserSam")) {
                $args.UserSam = [string]$templateArgs["UserSam"]
            }
        }
        "acc-02-account-disabled.ps1" {
            if ($templateArgs.ContainsKey("UserSam")) {
                $args.UserSam = [string]$templateArgs["UserSam"]
            }
        }
        "acc-04-wrong-group-membership.ps1" {
            foreach ($name in @("UserSam", "ExpectedGroup", "WrongGroup")) {
                if ($templateArgs.ContainsKey($name)) {
                    $args[$name] = [string]$templateArgs[$name]
                }
            }
        }
        "dns-01-intranet-a-record-deleted.ps1" {
            foreach ($name in @("ZoneName", "RecordName")) {
                if ($templateArgs.ContainsKey($name)) {
                    $args[$name] = [string]$templateArgs[$name]
                }
            }

            if ($templateArgs.ContainsKey("TargetIPv4")) {
                $args.TargetIPv4 = [string]$templateArgs["TargetIPv4"]
            } elseif ($verifierArgs.ContainsKey("ExpectedIPv4")) {
                $args.TargetIPv4 = [string]$verifierArgs["ExpectedIPv4"]
            }
        }
        "dns-02-forwarder-broken.ps1" {
            if ($verifierArgs.ContainsKey("ExpectedForwarders") -and $null -ne $verifierArgs["ExpectedForwarders"]) {
                $args.ExpectedForwarders = @($verifierArgs["ExpectedForwarders"])
            }
        }
        "dns-03-reverse-zone-missing.ps1" {
            foreach ($name in @("ReverseZoneName", "DcIp", "MemberIp", "DcPtr", "MemberPtr")) {
                if ($templateArgs.ContainsKey($name)) {
                    $args[$name] = [string]$templateArgs[$name]
                }
            }
        }
        "dhcp-02-wrong-dns-option.ps1" {
            if ($templateArgs.ContainsKey("ScopeId")) {
                $args.ScopeId = [string]$templateArgs["ScopeId"]
            }
            if ($verifierArgs.ContainsKey("ExpectedDns")) {
                $args.ExpectedDns = [string]$verifierArgs["ExpectedDns"]
            }
        }
        "fs-02-finance-overprivileged.ps1" {
            foreach ($name in @("ShareName", "Path", "FinanceGroup")) {
                if ($templateArgs.ContainsKey($name)) {
                    $args[$name] = [string]$templateArgs[$name]
                }
            }
        }
        "fs-03-share-missing.ps1" {
            if ($templateArgs.ContainsKey("ShareName")) {
                $args.ShareName = [string]$templateArgs["ShareName"]
            }
            if ($templateArgs.ContainsKey("SharePath")) {
                $args.SharePath = [string]$templateArgs["SharePath"]
            } elseif ($verifierArgs.ContainsKey("ExpectedPath")) {
                $args.SharePath = [string]$verifierArgs["ExpectedPath"]
            }
        }
        "gpo-01-hr-drive-map-link-disabled.ps1" {
            foreach ($name in @("GpoName", "HrOuDn")) {
                if ($templateArgs.ContainsKey($name)) {
                    $args[$name] = [string]$templateArgs[$name]
                }
            }
        }
        "svc-01-member-service-stopped.ps1" {
            if ($templateArgs.ContainsKey("ServiceName")) {
                $args.ServiceName = [string]$templateArgs["ServiceName"]
            }
        }
        "svc-02-dns-service-stopped.ps1" {
            if ($templateArgs.ContainsKey("ServiceName")) {
                $args.ServiceName = [string]$templateArgs["ServiceName"]
            }
        }
    }

    switch ([string]$Template.id) {
        "ACC-01" {
            if ($templateArgs.ContainsKey("UserSam")) {
                $args.UserSam = [string]$templateArgs["UserSam"]
            }
        }
        "ACC-02" {
            if ($templateArgs.ContainsKey("UserSam")) {
                $args.UserSam = [string]$templateArgs["UserSam"]
            }
        }
        "ACC-04" {
            foreach ($name in @("UserSam", "ExpectedGroup", "WrongGroup")) {
                if ($templateArgs.ContainsKey($name)) {
                    $args[$name] = [string]$templateArgs[$name]
                }
            }
        }
    }

    return $args
}

function Invoke-TemplateRecovery {
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)]$Template,
        [switch]$NoRemoting,
        [PSCredential]$Credential
    )

    $recoveryPath = Get-TemplateRecoveryScriptPath -Config $Config -Template $Template
    if ([string]::IsNullOrWhiteSpace($recoveryPath)) {
        return [pscustomobject]@{
            attempted = $false
            success = $false
            script = ""
            note = "No recovery mapping for template $($Template.id)."
            output = $null
        }
    }

    if (-not (Test-Path $recoveryPath)) {
        return [pscustomobject]@{
            attempted = $true
            success = $false
            script = $recoveryPath
            note = "Recovery script not found: $recoveryPath"
            output = $null
        }
    }

    $recoveryArgs = Get-TemplateRecoveryArguments -Template $Template
    $recoveryRun = Invoke-BridgeScript -TargetHost $Template.host -ScriptPath $recoveryPath -Arguments $recoveryArgs -NoRemoting:$NoRemoting -Credential $Credential
    if ($recoveryRun.Success) {
        return [pscustomobject]@{
            attempted = $true
            success = $true
            script = $recoveryPath
            note = "Recovery script executed successfully."
            output = $recoveryRun.Parsed
        }
    }

    return [pscustomobject]@{
        attempted = $true
        success = $false
        script = $recoveryPath
        note = "Recovery script failed: $($recoveryRun.Error)"
        output = $null
    }
}

function Test-TicketWithinCooldown {
    param(
        [Parameter(Mandatory = $true)]$Ticket,
        [Parameter(Mandatory = $true)][datetime]$Cutoff
    )

    if (-not $Ticket -or -not $Ticket.createdAt) {
        return $false
    }

    try {
        $createdAt = [datetime]([string]$Ticket.createdAt)
        return ($createdAt -ge $Cutoff)
    } catch {
        return $false
    }
}

if ($NoRemoting) {
    $locallyRunnable = @($templates | Where-Object { Test-BridgeHostLocal -TargetHost $_.host })
    if ($locallyRunnable.Count -eq 0) {
        $errors += "NoRemoting was set, but none of the bridge templates target this host ($env:COMPUTERNAME). Recommended mode: run bridge commands from CLIENT01 and allow remoting to DC01/MEMBERSRV01."
    }
}

while ($currentActiveCount -lt $TargetActive) {
    $loopCount++
    if ($loopCount -gt $maxLoopCount) {
        $errors += "Queue refill stopped after $maxLoopCount attempts to prevent an infinite loop."
        break
    }

    $activeTicketsNow = @($state.tickets | Where-Object { $activeStatuses -contains $_.status })
    $activeTemplateIds = @($activeTicketsNow | ForEach-Object { $_.templateId })

    $activeCategoryCounts = @{}
    foreach ($t in $activeTicketsNow) {
        $category = [string]$t.category
        if (-not [string]::IsNullOrWhiteSpace($category)) {
            if (-not $activeCategoryCounts.ContainsKey($category)) {
                $activeCategoryCounts[$category] = 0
            }
            $activeCategoryCounts[$category]++
        }
    }

    $baseCandidates = @($templates | Where-Object {
        $activeTemplateIds -notcontains $_.id -and -not $attemptedTemplateIds.ContainsKey($_.id)
    })

    if ($maxSameCategoryActive -gt 0) {
        $baseCandidates = @($baseCandidates | Where-Object {
            $category = [string]$_.category
            if ([string]::IsNullOrWhiteSpace($category)) {
                return $true
            }
            if (-not $activeCategoryCounts.ContainsKey($category)) {
                return $true
            }
            return ($activeCategoryCounts[$category] -lt $maxSameCategoryActive)
        })
    }

    $candidateTemplates = @($baseCandidates)
    if ($cooldownMinutes -gt 0 -and $candidateTemplates.Count -gt 0) {
        $cutoff = (Get-Date).AddMinutes(-$cooldownMinutes)
        $recentTemplateIds = @($state.tickets | Where-Object {
            Test-TicketWithinCooldown -Ticket $_ -Cutoff $cutoff
        } | ForEach-Object { $_.templateId })

        $cooledCandidates = @($candidateTemplates | Where-Object { $recentTemplateIds -notcontains $_.id })
        if ($cooledCandidates.Count -gt 0) {
            $candidateTemplates = $cooledCandidates
        }
    }

    if ($candidateTemplates.Count -eq 0) {
        break
    }

    $template = Get-Random -InputObject $candidateTemplates
    $attemptedTemplateIds[$template.id] = $true
    $bridgeId = Get-NewBridgeId

    $genArgs = ConvertTo-BridgeHashtable -InputObject $template.generatorArgs
    $generatorRun = Invoke-BridgeScript -TargetHost $template.host -ScriptPath $template.generatorScript -Arguments $genArgs -NoRemoting:$NoRemoting -Credential $Credential

    if (-not $generatorRun.Success) {
        $err = "Generator failed for $($template.id): $($generatorRun.Error)"
        $errors += $err
        Write-BridgeEvent -Config $config -EventType "generator-error" -Data ([ordered]@{
            bridgeId = $bridgeId
            templateId = $template.id
            host = $template.host
            error = $generatorRun.Error
        })
        continue
    }

    if ($null -eq $generatorRun.Parsed) {
        $err = "Generator for $($template.id) returned no parseable JSON output."
        $errors += $err
        Write-BridgeEvent -Config $config -EventType "generator-unparseable" -Data ([ordered]@{
            bridgeId = $bridgeId
            templateId = $template.id
            host = $template.host
            raw = $generatorRun.RawOutput
        })
        continue
    }

    if ($generatorRun.Parsed.generated -ne $true) {
        $err = "Generator for $($template.id) did not create a problem (generated=false)."
        $errors += $err
        Write-BridgeEvent -Config $config -EventType "generator-noop" -Data ([ordered]@{
            bridgeId = $bridgeId
            templateId = $template.id
            host = $template.host
            output = $generatorRun.Parsed
        })
        continue
    }

    try {
        $apiResult = New-OsTicketTicket -Config $config -Template $template -BridgeId $bridgeId -GeneratorResult $generatorRun.Parsed -SkipOsTicket:$SkipOsTicket
    } catch {
        $err = "osTicket create failed for $($template.id): $($_.Exception.Message)"

        $recovery = $null
        if (-not $SkipOsTicket -and $recoverOnOsTicketCreateError) {
            $recovery = Invoke-TemplateRecovery -Config $config -Template $template -NoRemoting:$NoRemoting -Credential $Credential

            if ($recovery.attempted) {
                if ($recovery.success) {
                    $err += " Recovery applied via $($recovery.script)."
                } else {
                    $err += " Recovery attempt failed: $($recovery.note)"
                }

                Write-BridgeEvent -Config $config -EventType "osticket-create-recovery" -Data ([ordered]@{
                    bridgeId = $bridgeId
                    templateId = $template.id
                    host = $template.host
                    attempted = $recovery.attempted
                    success = $recovery.success
                    script = $recovery.script
                    note = $recovery.note
                })
            }
        }

        $errors += $err
        Write-BridgeEvent -Config $config -EventType "osticket-create-error" -Data ([ordered]@{
            bridgeId = $bridgeId
            templateId = $template.id
            host = $template.host
            error = $_.Exception.Message
            recovery = $recovery
        })

        if (-not $SkipOsTicket -and $stopOnOsTicketCreateError) {
            $recoverySucceeded = $false
            if ($recovery -and $recovery.attempted -and $recovery.success) {
                $recoverySucceeded = $true
            }

            if (-not $recoverySucceeded) {
                $errors += "Queue refill stopped after osTicket create failure to prevent untracked drift."
                break
            }
        }

        continue
    }

    $now = (Get-Date).ToString("s")
    $entry = [pscustomobject]@{
        bridgeId = $bridgeId
        templateId = $template.id
        category = $template.category
        title = $template.name
        host = $template.host
        status = "open"
        createdAt = $now
        closedAt = ""
        osTicket = [pscustomobject]@{
            ticketRef = $apiResult.TicketRef
            createResponse = $apiResult.Response
            requestPayload = $apiResult.Payload
            skipMode = [bool]$SkipOsTicket
        }
        generator = [pscustomobject]@{
            script = $template.generatorScript
            args = $genArgs
            output = $generatorRun.Parsed
        }
        verifier = [pscustomobject]@{
            script = $template.verifierScript
            args = (ConvertTo-BridgeHashtable -InputObject $template.verifierArgs)
            lastResult = $null
        }
        hintCount = 0
        history = @(
            [pscustomobject]@{
                at = $now
                event = "created"
                note = "Bridge created ticket and injected problem"
            }
        )
    }

    $state.tickets += $entry
    $created += $entry
    $currentActiveCount++

    Write-BridgeEvent -Config $config -EventType "ticket-created" -Data ([ordered]@{
        bridgeId = $bridgeId
        templateId = $template.id
        host = $template.host
        osTicketRef = $apiResult.TicketRef
    })
}

Write-BridgeState -State $state -StatePath $config.BridgeStatePath

$result = [pscustomobject]@{
    targetActive = $TargetActive
    activeNow = @($state.tickets | Where-Object { $activeStatuses -contains $_.status }).Count
    createdCount = $created.Count
    created = @($created | Select-Object bridgeId, templateId, host, status, @{ Name = "osTicketRef"; Expression = { $_.osTicket.ticketRef } })
    errors = $errors
}

$result | ConvertTo-Json -Depth 10

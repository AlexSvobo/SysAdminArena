param(
    [switch]$NoRemoting,
    [PSCredential]$Credential,
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1"
)

$commonPath = Join-Path $PSScriptRoot "bridge-common.ps1"
. $commonPath

$config = Get-BridgeConfig -ConfigPath $ConfigPath

$result = [ordered]@{
    triggered = $false
    enabled = [bool]$config.BridgeOsTicketAutomationEnabled
    eventsReceived = 0
    eventsProcessed = 0
    ticketsClosed = 0
    reopened = 0
    hintsPosted = 0
    cursor = ""
    errors = @()
    notes = @()
}

function Get-StringPropertyValue {
    param(
        [Parameter(Mandatory = $false)]$Object,
        [Parameter(Mandatory = $true)][string]$PropertyName
    )

    if ($null -eq $Object) {
        return ""
    }

    $prop = $Object.PSObject.Properties[$PropertyName]
    if ($prop -and $null -ne $prop.Value) {
        return ([string]$prop.Value).Trim()
    }

    return ""
}

function Get-TemplateById {
    param(
        [Parameter(Mandatory = $true)]$TemplateList,
        [Parameter(Mandatory = $true)][string]$TemplateId
    )

    return ($TemplateList | Where-Object { $_.id -eq $TemplateId } | Select-Object -First 1)
}

function Resolve-BridgeTicket {
    param(
        [Parameter(Mandatory = $true)]$State,
        [string]$BridgeId,
        [string]$TicketRef
    )

    if (-not [string]::IsNullOrWhiteSpace($BridgeId)) {
        $byBridgeId = $State.tickets | Where-Object { $_.bridgeId -eq $BridgeId } | Select-Object -First 1
        if ($null -ne $byBridgeId) {
            return $byBridgeId
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($TicketRef)) {
        $byTicketRef = $State.tickets | Where-Object { $_.osTicket.ticketRef -eq $TicketRef } | Select-Object -First 1
        if ($null -ne $byTicketRef) {
            return $byTicketRef
        }
    }

    return $null
}

function Get-RunbookPath {
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)]$Template
    )

    $templateId = [string]$Template.id
    $runbookName = "run-now-" + ($templateId.ToLowerInvariant() -replace '-', '') + "-loop.md"
    $runbookPath = Join-Path $Config.LabRoot "docs\$runbookName"

    if (Test-Path $runbookPath) {
        return $runbookPath
    }

    return ""
}

function Get-FailedChecks {
    param($VerifierResult)

    if ($null -eq $VerifierResult -or $null -eq $VerifierResult.checks) {
        return @()
    }

    return @($VerifierResult.checks | Where-Object { $_.passed -eq $false } | Select-Object -First 3)
}

function New-BridgeHintFromVerifier {
    param(
        [Parameter(Mandatory = $true)]$Ticket,
        [Parameter(Mandatory = $true)]$Template,
        [Parameter(Mandatory = $true)]$VerifierResult,
        [Parameter(Mandatory = $true)]$Config
    )

    $existingHintCount = 0
    if ($Ticket.PSObject.Properties["hintCount"] -and $null -ne $Ticket.hintCount) {
        $existingHintCount = [int]$Ticket.hintCount
    }

    $hintLevel = [Math]::Min($existingHintCount + 1, 3)
    $Ticket.hintCount = $existingHintCount + 1

    $baseHint = "Re-run verifier and resolve failing checks for this ticket."
    if ($VerifierResult.PSObject.Properties["hint"] -and -not [string]::IsNullOrWhiteSpace([string]$VerifierResult.hint)) {
        $baseHint = ([string]$VerifierResult.hint).Trim()
    }

    $failedChecks = Get-FailedChecks -VerifierResult $VerifierResult
    $runbookPath = Get-RunbookPath -Config $Config -Template $Template

    $parts = @()
    $parts += "Level $hintLevel hint: $baseHint"

    if ($hintLevel -ge 2 -and $failedChecks.Count -gt 0) {
        $parts += "Failing checks:"
        $parts += @($failedChecks | ForEach-Object { "- $($_.name): $($_.details)" })
    }

    if ($hintLevel -ge 3 -and -not [string]::IsNullOrWhiteSpace($runbookPath)) {
        $parts += "Runbook: $runbookPath"
        $parts += "Use the GUI solution steps section for operator remediation."
    }

    return [pscustomobject]@{
        level = $hintLevel
        text = ($parts -join "`n")
        failedChecks = $failedChecks
        runbookPath = $runbookPath
    }
}

function Get-HttpErrorDetail {
    param([Parameter(Mandatory = $true)]$Exception)

    $statusCode = ""
    $statusDescription = ""
    $responseBody = ""

    if ($Exception.Response) {
        try {
            $statusCode = [string]([int]$Exception.Response.StatusCode)
        } catch {
            $statusCode = ""
        }

        try {
            $statusDescription = [string]$Exception.Response.StatusDescription
        } catch {
            $statusDescription = ""
        }

        try {
            $stream = $Exception.Response.GetResponseStream()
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

    if ([string]::IsNullOrWhiteSpace($detail)) {
        $detail = $Exception.Message
    }

    return $detail
}

function Invoke-OsTicketAutomationRequest {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Uri,
        [hashtable]$Headers = @{},
        $Body = $null
    )

    try {
        if ($null -ne $Body) {
            return Invoke-RestMethod -Uri $Uri -Method $Method -Headers $Headers -ContentType "application/json" -Body ($Body | ConvertTo-Json -Depth 20) -ErrorAction Stop
        }

        return Invoke-RestMethod -Uri $Uri -Method $Method -Headers $Headers -ErrorAction Stop
    } catch {
        $detail = Get-HttpErrorDetail -Exception $_.Exception
        throw "Automation request failed [$Method $Uri]: $detail"
    }
}

if (-not $config.BridgeOsTicketAutomationEnabled) {
    $result.notes += "osTicket automation sync is disabled in config."
    $result | ConvertTo-Json -Depth 12
    exit 0
}

$result.triggered = $true

if ([string]::IsNullOrWhiteSpace($config.OsTicketAutomationUrl)) {
    $result.errors += "BridgeOsTicketAutomationEnabled is true but OsTicketAutomationUrl is empty."
    $result | ConvertTo-Json -Depth 12
    exit 0
}

$cursorPath = $config.BridgeOsTicketEventCursorPath
Ensure-ParentDirectory -Path $cursorPath

$cursor = ""
if (Test-Path $cursorPath) {
    $cursor = ([string](Get-Content -Path $cursorPath -Raw -ErrorAction SilentlyContinue)).Trim()
}

$baseUrl = ([string]$config.OsTicketAutomationUrl).TrimEnd('/')
$limit = [Math]::Max([int]$config.BridgeOsTicketEventPollLimit, 1)
$eventsUri = "$baseUrl/events?limit=$limit"
if (-not [string]::IsNullOrWhiteSpace($cursor)) {
    $eventsUri += "&since=" + [uri]::EscapeDataString($cursor)
}

$headers = @{
    "X-Bridge-Host" = $env:COMPUTERNAME
}
if (-not [string]::IsNullOrWhiteSpace($config.OsTicketAutomationToken)) {
    $headers["Authorization"] = "Bearer $($config.OsTicketAutomationToken)"
}

$eventsResponse = $null
try {
    $eventsResponse = Invoke-OsTicketAutomationRequest -Method "GET" -Uri $eventsUri -Headers $headers
} catch {
    $result.errors += $_.Exception.Message
    $result | ConvertTo-Json -Depth 12
    exit 0
}

$events = @()
if ($eventsResponse -and $eventsResponse.PSObject.Properties["events"] -and $null -ne $eventsResponse.events) {
    $events = @($eventsResponse.events)
} elseif ($eventsResponse -is [System.Array]) {
    $events = @($eventsResponse)
}

$result.eventsReceived = $events.Count

$state = Read-BridgeState -StatePath $config.BridgeStatePath
$templates = Read-BridgeTemplates -TemplatePath $config.BridgeTemplatePath
$stateChanged = $false

foreach ($event in $events) {
    $result.eventsProcessed++

    $eventId = Get-StringPropertyValue -Object $event -PropertyName "id"
    $eventType = (Get-StringPropertyValue -Object $event -PropertyName "type").ToLowerInvariant()
    $bridgeId = Get-StringPropertyValue -Object $event -PropertyName "bridgeId"
    $ticketRef = Get-StringPropertyValue -Object $event -PropertyName "ticketRef"

    if ([string]::IsNullOrWhiteSpace($bridgeId) -and $event.PSObject.Properties["meta"] -and $event.meta) {
        $bridgeId = Get-StringPropertyValue -Object $event.meta -PropertyName "bridgeId"
    }

    switch ($eventType) {
        "ticket_closed" {
            $ticket = Resolve-BridgeTicket -State $state -BridgeId $bridgeId -TicketRef $ticketRef
            if ($null -eq $ticket) {
                $result.notes += "ticket_closed event could not be mapped (eventId=$eventId, bridgeId=$bridgeId, ticketRef=$ticketRef)."
                continue
            }

            $template = Get-TemplateById -TemplateList $templates -TemplateId $ticket.templateId
            if ($null -eq $template) {
                $result.errors += "Template not found for bridgeId $($ticket.bridgeId): $($ticket.templateId)"
                continue
            }

            $verifyArgs = ConvertTo-BridgeHashtable -InputObject $template.verifierArgs
            $verifyRun = Invoke-BridgeScript -TargetHost $ticket.host -ScriptPath $template.verifierScript -Arguments $verifyArgs -NoRemoting:$NoRemoting -Credential $Credential

            if (-not $verifyRun.Success) {
                $result.errors += "Verifier failed during close validation for $($ticket.bridgeId): $($verifyRun.Error)"
                continue
            }

            $parsed = $verifyRun.Parsed
            if ($null -eq $parsed) {
                $result.errors += "Verifier output was unparseable during close validation for $($ticket.bridgeId)."
                continue
            }

            $ticket.verifier.lastResult = $parsed

            if ($parsed.passed -eq $true) {
                if ($ticket.status -ne "closed") {
                    $ticket.status = "closed"
                    $ticket.closedAt = (Get-Date).ToString("s")
                    $ticket.history += [pscustomobject]@{
                        at = (Get-Date).ToString("s")
                        event = "closed-via-osticket-sync"
                        note = "Closed in osTicket and validated by bridge verifier"
                    }

                    Write-BridgeEvent -Config $config -EventType "ticket-closed-via-osticket-sync" -Data ([ordered]@{
                        bridgeId = $ticket.bridgeId
                        templateId = $ticket.templateId
                        osTicketRef = $ticket.osTicket.ticketRef
                        eventId = $eventId
                    })

                    $stateChanged = $true
                    $result.ticketsClosed++
                }
            } else {
                $ticket.status = "open"
                $ticket.closedAt = ""

                $hint = New-BridgeHintFromVerifier -Ticket $ticket -Template $template -VerifierResult $parsed -Config $config
                $stateChanged = $true

                $ticket.history += [pscustomobject]@{
                    at = (Get-Date).ToString("s")
                    event = "close-attempt-failed-verification"
                    note = "Ticket was closed in osTicket but verifier still failed"
                }

                $ticket.history += [pscustomobject]@{
                    at = (Get-Date).ToString("s")
                    event = "hint-issued-via-osticket-sync"
                    note = "Hint level $($hint.level) posted after failed close attempt"
                }

                $reopenPayload = [ordered]@{
                    eventId = $eventId
                    bridgeId = $ticket.bridgeId
                    ticketRef = if (-not [string]::IsNullOrWhiteSpace($ticketRef)) { $ticketRef } else { [string]$ticket.osTicket.ticketRef }
                    templateId = $ticket.templateId
                    reason = "Closed in osTicket but technical verification failed"
                    failedChecks = @($hint.failedChecks)
                    hint = $hint.text
                    hintLevel = $hint.level
                }

                try {
                    $null = Invoke-OsTicketAutomationRequest -Method "POST" -Uri "$baseUrl/actions/reopen-or-followup" -Headers $headers -Body $reopenPayload
                    $result.reopened++
                } catch {
                    $result.errors += $_.Exception.Message
                }

                try {
                    $replyPayload = [ordered]@{
                        eventId = $eventId
                        bridgeId = $ticket.bridgeId
                        ticketRef = if (-not [string]::IsNullOrWhiteSpace($ticketRef)) { $ticketRef } else { [string]$ticket.osTicket.ticketRef }
                        message = $hint.text
                    }
                    $null = Invoke-OsTicketAutomationRequest -Method "POST" -Uri "$baseUrl/actions/reply" -Headers $headers -Body $replyPayload
                    $result.hintsPosted++
                } catch {
                    $result.errors += $_.Exception.Message
                }

                Write-BridgeEvent -Config $config -EventType "ticket-reopen-requested-via-osticket-sync" -Data ([ordered]@{
                    bridgeId = $ticket.bridgeId
                    templateId = $ticket.templateId
                    osTicketRef = $ticket.osTicket.ticketRef
                    eventId = $eventId
                    hintLevel = $hint.level
                })
            }
        }
        "thread_command" {
            $commandText = Get-StringPropertyValue -Object $event -PropertyName "command"
            if ([string]::IsNullOrWhiteSpace($commandText)) {
                $commandText = Get-StringPropertyValue -Object $event -PropertyName "text"
            }

            if ([string]::IsNullOrWhiteSpace($commandText)) {
                continue
            }

            $isHintCommand = $false
            try {
                $isHintCommand = [bool]($commandText -match [string]$config.BridgeHintCommandRegex)
            } catch {
                $result.errors += "Invalid BridgeHintCommandRegex in config: $($config.BridgeHintCommandRegex)"
                continue
            }

            if (-not $isHintCommand) {
                continue
            }

            $ticket = Resolve-BridgeTicket -State $state -BridgeId $bridgeId -TicketRef $ticketRef
            if ($null -eq $ticket) {
                $result.errors += "Hint command event could not be mapped (eventId=$eventId, bridgeId=$bridgeId, ticketRef=$ticketRef)."
                continue
            }

            $template = Get-TemplateById -TemplateList $templates -TemplateId $ticket.templateId
            if ($null -eq $template) {
                $result.errors += "Template not found for hint event on bridgeId $($ticket.bridgeId): $($ticket.templateId)"
                continue
            }

            $verifyArgs = ConvertTo-BridgeHashtable -InputObject $template.verifierArgs
            $verifyRun = Invoke-BridgeScript -TargetHost $ticket.host -ScriptPath $template.verifierScript -Arguments $verifyArgs -NoRemoting:$NoRemoting -Credential $Credential

            if (-not $verifyRun.Success -or $null -eq $verifyRun.Parsed) {
                $fallbackMessage = if (-not $verifyRun.Success) {
                    "Hint unavailable because verifier could not run: $($verifyRun.Error)"
                } else {
                    "Hint unavailable because verifier output was unparseable."
                }

                try {
                    $replyPayload = [ordered]@{
                        eventId = $eventId
                        bridgeId = $ticket.bridgeId
                        ticketRef = if (-not [string]::IsNullOrWhiteSpace($ticketRef)) { $ticketRef } else { [string]$ticket.osTicket.ticketRef }
                        message = $fallbackMessage
                    }
                    $null = Invoke-OsTicketAutomationRequest -Method "POST" -Uri "$baseUrl/actions/reply" -Headers $headers -Body $replyPayload
                    $result.hintsPosted++
                } catch {
                    $result.errors += $_.Exception.Message
                }

                continue
            }

            $ticket.verifier.lastResult = $verifyRun.Parsed
            $hint = New-BridgeHintFromVerifier -Ticket $ticket -Template $template -VerifierResult $verifyRun.Parsed -Config $config
            $stateChanged = $true

            $ticket.history += [pscustomobject]@{
                at = (Get-Date).ToString("s")
                event = "hint-issued-via-osticket-command"
                note = "Hint level $($hint.level) requested from ticket thread"
            }

            try {
                $replyPayload = [ordered]@{
                    eventId = $eventId
                    bridgeId = $ticket.bridgeId
                    ticketRef = if (-not [string]::IsNullOrWhiteSpace($ticketRef)) { $ticketRef } else { [string]$ticket.osTicket.ticketRef }
                    message = $hint.text
                }
                $null = Invoke-OsTicketAutomationRequest -Method "POST" -Uri "$baseUrl/actions/reply" -Headers $headers -Body $replyPayload
                $result.hintsPosted++
            } catch {
                $result.errors += $_.Exception.Message
            }

            Write-BridgeEvent -Config $config -EventType "ticket-hint-issued-via-osticket-command" -Data ([ordered]@{
                bridgeId = $ticket.bridgeId
                templateId = $ticket.templateId
                osTicketRef = $ticket.osTicket.ticketRef
                eventId = $eventId
                hintLevel = $hint.level
            })
        }
        default {
            if (-not [string]::IsNullOrWhiteSpace($eventType)) {
                $result.notes += "Ignoring unsupported event type '$eventType' (eventId=$eventId)."
            }
        }
    }
}

if ($stateChanged) {
    Write-BridgeState -State $state -StatePath $config.BridgeStatePath
}

$nextCursor = ""
if ($eventsResponse -and $eventsResponse.PSObject.Properties["nextCursor"] -and $null -ne $eventsResponse.nextCursor) {
    $nextCursor = ([string]$eventsResponse.nextCursor).Trim()
}

if ([string]::IsNullOrWhiteSpace($nextCursor) -and $events.Count -gt 0) {
    $maxEventId = ""
    foreach ($event in $events) {
        $currentId = Get-StringPropertyValue -Object $event -PropertyName "id"
        if (-not [string]::IsNullOrWhiteSpace($currentId)) {
            if ([string]::IsNullOrWhiteSpace($maxEventId) -or ($currentId -gt $maxEventId)) {
                $maxEventId = $currentId
            }
        }
    }
    $nextCursor = $maxEventId
}

if (-not [string]::IsNullOrWhiteSpace($nextCursor)) {
    $result.cursor = $nextCursor
    Set-Content -Path $cursorPath -Value $nextCursor
}

$result | ConvertTo-Json -Depth 12
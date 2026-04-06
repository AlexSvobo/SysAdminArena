param(
    [switch]$NoRemoting,
    [PSCredential]$Credential,
    [switch]$SkipClose,
    [switch]$AutoFinalizePending,
    [switch]$NoAutoFinalizePending,
    [switch]$RefillQueue,
    [switch]$NoRefillQueue,
    [string]$CloseMode = "",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1"
)

$commonPath = Join-Path $PSScriptRoot "bridge-common.ps1"
. $commonPath

$config = Get-BridgeConfig -ConfigPath $ConfigPath
$templates = Read-BridgeTemplates -TemplatePath $config.BridgeTemplatePath
$state = Read-BridgeState -StatePath $config.BridgeStatePath

if (-not (Test-BridgeHostLocal -TargetHost $config.OperatorSeatHost)) {
    Write-Warning "Recommended execution host is $($config.OperatorSeatHost). Current host is $env:COMPUTERNAME."
}

if ([string]::IsNullOrWhiteSpace($CloseMode)) {
    $CloseMode = $config.OsTicketCloseMode
}

$effectiveAutoFinalizePending = [bool]$config.BridgeAutoFinalizePending
if ($AutoFinalizePending) {
    $effectiveAutoFinalizePending = $true
}
if ($NoAutoFinalizePending) {
    $effectiveAutoFinalizePending = $false
}

$effectiveRefillQueue = if ($null -ne $config.BridgeAutoRefillOnPoll) { [bool]$config.BridgeAutoRefillOnPoll } else { $false }
if ($RefillQueue) {
    $effectiveRefillQueue = $true
}
if ($NoRefillQueue) {
    $effectiveRefillQueue = $false
}

function Get-TemplateById {
    param(
        [Parameter(Mandatory = $true)]$TemplateList,
        [Parameter(Mandatory = $true)][string]$TemplateId
    )

    return ($TemplateList | Where-Object { $_.id -eq $TemplateId } | Select-Object -First 1)
}

function Invoke-BridgeClose {
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)]$Ticket,
        [Parameter(Mandatory = $true)][string]$Mode,
        [switch]$SkipClose
    )

    if ($SkipClose) {
        return [pscustomobject]@{
            closed = $false
            mode = "skip-close"
            note = "SkipClose was set"
            response = $null
        }
    }

    switch ($Mode.ToLowerInvariant()) {
        "state-only" {
            return [pscustomobject]@{
                closed = $true
                mode = "state-only"
                note = "Marked closed in bridge state only"
                response = $null
            }
        }
        "webhook" {
            if ([string]::IsNullOrWhiteSpace($Config.OsTicketCloseWebhook)) {
                return [pscustomobject]@{
                    closed = $false
                    mode = "webhook"
                    note = "OsTicketCloseWebhook is not configured"
                    response = $null
                }
            }

            $payload = [ordered]@{
                bridgeId = $Ticket.bridgeId
                templateId = $Ticket.templateId
                osTicketRef = $Ticket.osTicket.ticketRef
                status = "resolved"
                resolvedAt = (Get-Date).ToString("s")
            }

            try {
                $resp = Invoke-RestMethod -Uri $Config.OsTicketCloseWebhook -Method Post -ContentType "application/json" -Body ($payload | ConvertTo-Json -Depth 10) -ErrorAction Stop
                return [pscustomobject]@{
                    closed = $true
                    mode = "webhook"
                    note = "Close webhook accepted"
                    response = $resp
                }
            } catch {
                return [pscustomobject]@{
                    closed = $false
                    mode = "webhook"
                    note = $_.Exception.Message
                    response = $null
                }
            }
        }
        default {
            return [pscustomobject]@{
                closed = $false
                mode = "manual"
                note = "Manual osTicket closure required"
                response = $null
            }
        }
    }
}

$openTickets = @($state.tickets | Where-Object { $_.status -eq "open" })
$pendingBeforePoll = @($state.tickets | Where-Object { $_.status -eq "resolved-pending-close" })
$pendingBeforeMap = @{}
foreach ($p in $pendingBeforePoll) {
    $pendingBeforeMap[$p.bridgeId] = $true
}

$checked = 0
$resolved = 0
$pendingClose = 0
$autoFinalizedPending = 0
$errors = @()
$updatedTickets = @()

foreach ($ticket in $openTickets) {
    $checked++

    $template = Get-TemplateById -TemplateList $templates -TemplateId $ticket.templateId
    if ($null -eq $template) {
        $msg = "Template not found for ticket $($ticket.bridgeId): $($ticket.templateId)"
        $errors += $msg
        Write-BridgeEvent -Config $config -EventType "poll-template-missing" -Data ([ordered]@{
            bridgeId = $ticket.bridgeId
            templateId = $ticket.templateId
        })
        continue
    }

    $verifyArgs = ConvertTo-BridgeHashtable -InputObject $template.verifierArgs
    $verifyRun = Invoke-BridgeScript -TargetHost $ticket.host -ScriptPath $template.verifierScript -Arguments $verifyArgs -NoRemoting:$NoRemoting -Credential $Credential

    if (-not $verifyRun.Success) {
        $msg = "Verifier failed for $($ticket.bridgeId): $($verifyRun.Error)"
        $errors += $msg

        $ticket.history += [pscustomobject]@{
            at = (Get-Date).ToString("s")
            event = "verify-error"
            note = $verifyRun.Error
        }

        Write-BridgeEvent -Config $config -EventType "verify-error" -Data ([ordered]@{
            bridgeId = $ticket.bridgeId
            templateId = $ticket.templateId
            host = $ticket.host
            error = $verifyRun.Error
        })

        $updatedTickets += $ticket
        continue
    }

    $parsed = $verifyRun.Parsed
    if ($null -eq $parsed) {
        $msg = "Verifier for $($ticket.bridgeId) returned unparseable output."
        $errors += $msg

        $ticket.history += [pscustomobject]@{
            at = (Get-Date).ToString("s")
            event = "verify-unparseable"
            note = "Verifier output could not be parsed as JSON"
        }

        Write-BridgeEvent -Config $config -EventType "verify-unparseable" -Data ([ordered]@{
            bridgeId = $ticket.bridgeId
            templateId = $ticket.templateId
            host = $ticket.host
            raw = $verifyRun.RawOutput
        })

        $updatedTickets += $ticket
        continue
    }

    $ticket.verifier.lastResult = $parsed

    if ($parsed.passed -eq $true) {
        $closeResult = Invoke-BridgeClose -Config $config -Ticket $ticket -Mode $CloseMode -SkipClose:$SkipClose

        if ($closeResult.closed) {
            $ticket.status = "closed"
            $ticket.closedAt = (Get-Date).ToString("s")
            $resolved++

            $ticket.history += [pscustomobject]@{
                at = (Get-Date).ToString("s")
                event = "closed"
                note = $closeResult.note
            }

            Write-BridgeEvent -Config $config -EventType "ticket-closed" -Data ([ordered]@{
                bridgeId = $ticket.bridgeId
                templateId = $ticket.templateId
                osTicketRef = $ticket.osTicket.ticketRef
                mode = $closeResult.mode
                note = $closeResult.note
            })
        } else {
            $ticket.status = "resolved-pending-close"
            $pendingClose++

            $ticket.history += [pscustomobject]@{
                at = (Get-Date).ToString("s")
                event = "resolved-pending-close"
                note = $closeResult.note
            }

            Write-BridgeEvent -Config $config -EventType "ticket-pending-close" -Data ([ordered]@{
                bridgeId = $ticket.bridgeId
                templateId = $ticket.templateId
                osTicketRef = $ticket.osTicket.ticketRef
                mode = $closeResult.mode
                note = $closeResult.note
            })
        }
    } else {
        $ticket.history += [pscustomobject]@{
            at = (Get-Date).ToString("s")
            event = "verify-failed"
            note = "Ticket issue still present"
        }

        Write-BridgeEvent -Config $config -EventType "verify-failed" -Data ([ordered]@{
            bridgeId = $ticket.bridgeId
            templateId = $ticket.templateId
            host = $ticket.host
            verifier = $parsed
        })
    }

    $updatedTickets += $ticket
}

if ($effectiveAutoFinalizePending -and -not $SkipClose -and $CloseMode.ToLowerInvariant() -eq "manual") {
    $pendingToFinalize = @($state.tickets | Where-Object { $_.status -eq "resolved-pending-close" -and $pendingBeforeMap.ContainsKey($_.bridgeId) })

    foreach ($ticket in $pendingToFinalize) {
        $ticket.status = "closed"
        $ticket.closedAt = (Get-Date).ToString("s")
        $autoFinalizedPending++

        $ticket.history += [pscustomobject]@{
            at = (Get-Date).ToString("s")
            event = "auto-finalized-pending-close"
            note = "Auto-finalized pending-close ticket on poll"
        }

        Write-BridgeEvent -Config $config -EventType "ticket-auto-finalized-pending" -Data ([ordered]@{
            bridgeId = $ticket.bridgeId
            templateId = $ticket.templateId
            osTicketRef = $ticket.osTicket.ticketRef
        })

        $updatedTickets += $ticket
    }
}

Write-BridgeState -State $state -StatePath $config.BridgeStatePath

$refillSummary = [pscustomobject]@{
    triggered = $false
    success = $false
    targetActive = 0
    createdCount = 0
    activeNow = 0
    errors = @()
}

if ($effectiveRefillQueue) {
    $refillSummary.triggered = $true
    $refillScriptPath = Join-Path $PSScriptRoot "Invoke-BridgeQueueRefill.ps1"

    if (-not (Test-Path $refillScriptPath)) {
        $msg = "Queue refill script not found: $refillScriptPath"
        $errors += $msg
        $refillSummary.errors += $msg
    } else {
        try {
            $refillParams = @{
                TargetActive = $config.BridgeQueueDepth
                ConfigPath = $ConfigPath
                NoRemoting = $NoRemoting
            }

            if ($Credential) {
                $refillParams.Credential = $Credential
            }

            $refillRaw = (& $refillScriptPath @refillParams 2>&1 | Out-String)
            $refillParsed = Convert-BridgeOutputToObject -RawText $refillRaw

            if ($null -ne $refillParsed) {
                $refillSummary.success = $true
                $refillSummary.targetActive = [int]$refillParsed.targetActive
                $refillSummary.createdCount = [int]$refillParsed.createdCount
                $refillSummary.activeNow = [int]$refillParsed.activeNow
                if ($refillParsed.errors) {
                    $refillErrors = @($refillParsed.errors)
                    $refillSummary.errors = $refillErrors
                    $errors += $refillErrors
                }
            } else {
                $msg = "Queue refill did not return parseable JSON output."
                $errors += $msg
                $refillSummary.errors += $msg
            }
        } catch {
            $msg = "Queue refill execution failed: $($_.Exception.Message)"
            $errors += $msg
            $refillSummary.errors += $msg
        }
    }
}

$state = Read-BridgeState -StatePath $config.BridgeStatePath

$updatedOutput = @($updatedTickets | Group-Object bridgeId | ForEach-Object { $_.Group | Select-Object -Last 1 })

$result = [pscustomobject]@{
    checked = $checked
    resolved = $resolved
    pendingCloseTransitions = $pendingClose
    autoFinalizedPending = $autoFinalizedPending
    pendingClose = @($state.tickets | Where-Object { $_.status -eq "resolved-pending-close" }).Count
    openRemaining = @($state.tickets | Where-Object { $_.status -eq "open" }).Count
    refillQueue = $refillSummary
    errors = $errors
    updated = @($updatedOutput | Select-Object bridgeId, templateId, host, status, @{ Name = "osTicketRef"; Expression = { $_.osTicket.ticketRef } })
}

$result | ConvertTo-Json -Depth 10

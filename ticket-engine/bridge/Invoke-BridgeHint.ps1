param(
    [string]$BridgeId = "",
    [switch]$NoRemoting,
    [PSCredential]$Credential,
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1"
)

$commonPath = Join-Path $PSScriptRoot "bridge-common.ps1"
. $commonPath

$config = Get-BridgeConfig -ConfigPath $ConfigPath
$templates = Read-BridgeTemplates -TemplatePath $config.BridgeTemplatePath
$state = Read-BridgeState -StatePath $config.BridgeStatePath

function Get-TemplateById {
    param(
        [Parameter(Mandatory = $true)]$TemplateList,
        [Parameter(Mandatory = $true)][string]$TemplateId
    )

    return ($TemplateList | Where-Object { $_.id -eq $TemplateId } | Select-Object -First 1)
}

function Get-RunbookPath {
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][string]$TemplateId
    )

    $runbookName = "run-now-" + ($TemplateId.ToLowerInvariant() -replace '-', '') + "-loop.md"
    $path = Join-Path $Config.LabRoot "docs\$runbookName"
    if (Test-Path $path) {
        return $path
    }

    return ""
}

function Get-FailedCheckDetails {
    param($VerifierResult)

    if ($null -eq $VerifierResult -or $null -eq $VerifierResult.checks) {
        return @()
    }

    return @($VerifierResult.checks | Where-Object { $_.passed -eq $false } | Select-Object -First 3)
}

function Get-TicketHint {
    param(
        [Parameter(Mandatory = $true)]$Ticket,
        [Parameter(Mandatory = $true)]$Template,
        [Parameter(Mandatory = $true)]$Config,
        [switch]$NoRemoting,
        [PSCredential]$Credential
    )

    $verifyArgs = ConvertTo-BridgeHashtable -InputObject $Template.verifierArgs
    $verifyRun = Invoke-BridgeScript -TargetHost $Ticket.host -ScriptPath $Template.verifierScript -Arguments $verifyArgs -NoRemoting:$NoRemoting -Credential $Credential

    if (-not $verifyRun.Success) {
        return [pscustomobject]@{
            success = $false
            verifierPassed = $false
            hintLevel = 0
            hintText = "Verifier could not run: $($verifyRun.Error)"
            failedChecks = @()
            runbookPath = ""
            verifierResult = $null
        }
    }

    $parsed = $verifyRun.Parsed
    if ($null -eq $parsed) {
        return [pscustomobject]@{
            success = $false
            verifierPassed = $false
            hintLevel = 0
            hintText = "Verifier output was not parseable. Re-run poll and inspect verifier script output."
            failedChecks = @()
            runbookPath = ""
            verifierResult = $null
        }
    }

    $Ticket.verifier.lastResult = $parsed

    if ($parsed.passed -eq $true) {
        return [pscustomobject]@{
            success = $true
            verifierPassed = $true
            hintLevel = 0
            hintText = "Verifier already passes. Move this ticket to resolved/close flow."
            failedChecks = @()
            runbookPath = ""
            verifierResult = $parsed
        }
    }

    $existingHintCount = 0
    if ($Ticket.PSObject.Properties["hintCount"] -and $null -ne $Ticket.hintCount) {
        $existingHintCount = [int]$Ticket.hintCount
    }

    $hintLevel = [Math]::Min($existingHintCount + 1, 3)
    $Ticket.hintCount = $existingHintCount + 1

    $baseHint = ""
    if ($parsed.PSObject.Properties["hint"] -and -not [string]::IsNullOrWhiteSpace([string]$parsed.hint)) {
        $baseHint = ([string]$parsed.hint).Trim()
    } else {
        $baseHint = "Re-run the verifier and resolve failing checks for this ticket."
    }

    $failedChecks = Get-FailedCheckDetails -VerifierResult $parsed
    $runbookPath = Get-RunbookPath -Config $Config -TemplateId $Template.id

    $hintParts = @()
    $hintParts += "Level $hintLevel hint: $baseHint"

    if ($hintLevel -ge 2 -and $failedChecks.Count -gt 0) {
        $checkDetails = @($failedChecks | ForEach-Object { "- $($_.name): $($_.details)" })
        $hintParts += "Failing checks:"
        $hintParts += $checkDetails
    }

    if ($hintLevel -ge 3 -and -not [string]::IsNullOrWhiteSpace($runbookPath)) {
        $hintParts += "Runbook: $runbookPath"
        $hintParts += "Use the GUI solution steps section in that runbook for operator workflow."
    }

    $finalHint = ($hintParts -join "`n")

    $Ticket.history += [pscustomobject]@{
        at = (Get-Date).ToString("s")
        event = "hint-issued"
        note = "Hint level $hintLevel issued"
    }

    Write-BridgeEvent -Config $Config -EventType "ticket-hint-issued" -Data ([ordered]@{
        bridgeId = $Ticket.bridgeId
        templateId = $Ticket.templateId
        host = $Ticket.host
        hintLevel = $hintLevel
        hintCount = $Ticket.hintCount
    })

    return [pscustomobject]@{
        success = $true
        verifierPassed = $false
        hintLevel = $hintLevel
        hintText = $finalHint
        failedChecks = $failedChecks
        runbookPath = $runbookPath
        verifierResult = $parsed
    }
}

$targetTickets = @()
if (-not [string]::IsNullOrWhiteSpace($BridgeId)) {
    $ticket = $state.tickets | Where-Object { $_.bridgeId -eq $BridgeId } | Select-Object -First 1
    if ($null -eq $ticket) {
        throw "Bridge ticket not found: $BridgeId"
    }
    $targetTickets = @($ticket)
} else {
    $targetTickets = @($state.tickets | Where-Object { $_.status -eq "open" } | Sort-Object createdAt | Select-Object -First 1)
}

if ($targetTickets.Count -eq 0) {
    [pscustomobject]@{
        issued = 0
        message = "No open bridge tickets available for hints."
        hints = @()
    } | ConvertTo-Json -Depth 10
    exit 0
}

$hintResults = @()
foreach ($ticket in $targetTickets) {
    $template = Get-TemplateById -TemplateList $templates -TemplateId $ticket.templateId
    if ($null -eq $template) {
        $hintResults += [pscustomobject]@{
            bridgeId = $ticket.bridgeId
            templateId = $ticket.templateId
            host = $ticket.host
            status = $ticket.status
            issued = $false
            reason = "Template not found"
            hintLevel = 0
            hintCount = if ($ticket.PSObject.Properties["hintCount"]) { [int]$ticket.hintCount } else { 0 }
            hint = ""
            runbookPath = ""
        }
        continue
    }

    $hint = Get-TicketHint -Ticket $ticket -Template $template -Config $config -NoRemoting:$NoRemoting -Credential $Credential

    $hintResults += [pscustomobject]@{
        bridgeId = $ticket.bridgeId
        templateId = $ticket.templateId
        host = $ticket.host
        status = $ticket.status
        issued = [bool]$hint.success
        verifierPassed = [bool]$hint.verifierPassed
        hintLevel = [int]$hint.hintLevel
        hintCount = if ($ticket.PSObject.Properties["hintCount"]) { [int]$ticket.hintCount } else { 0 }
        hint = $hint.hintText
        runbookPath = $hint.runbookPath
    }
}

Write-BridgeState -State $state -StatePath $config.BridgeStatePath

[pscustomobject]@{
    issued = @($hintResults | Where-Object { $_.issued -eq $true }).Count
    total = $hintResults.Count
    hints = $hintResults
} | ConvertTo-Json -Depth 12
param(
    [ValidateSet("summary", "open", "pending", "closed", "mark-closed", "mark-all-pending-closed")]
    [string]$Action = "summary",
    [string]$BridgeId = "",
    [switch]$Force,
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1"
)

$commonPath = Join-Path $PSScriptRoot "bridge-common.ps1"
. $commonPath

$config = Get-BridgeConfig -ConfigPath $ConfigPath
$state = Read-BridgeState -StatePath $config.BridgeStatePath

switch ($Action) {
    "summary" {
        [pscustomobject]@{
            total = @($state.tickets).Count
            open = @($state.tickets | Where-Object { $_.status -eq "open" }).Count
            pendingClose = @($state.tickets | Where-Object { $_.status -eq "resolved-pending-close" }).Count
            closed = @($state.tickets | Where-Object { $_.status -eq "closed" }).Count
            updated = $state.updated
        } | ConvertTo-Json -Depth 5
    }
    "open" {
        @($state.tickets | Where-Object { $_.status -eq "open" } | Select-Object bridgeId, templateId, host, status, createdAt, @{ Name = "osTicketRef"; Expression = { $_.osTicket.ticketRef } }) | ConvertTo-Json -Depth 10
    }
    "pending" {
        @($state.tickets | Where-Object { $_.status -eq "resolved-pending-close" } | Select-Object bridgeId, templateId, host, status, createdAt, @{ Name = "osTicketRef"; Expression = { $_.osTicket.ticketRef } }) | ConvertTo-Json -Depth 10
    }
    "closed" {
        @($state.tickets | Where-Object { $_.status -eq "closed" } | Select-Object bridgeId, templateId, host, status, createdAt, closedAt, @{ Name = "osTicketRef"; Expression = { $_.osTicket.ticketRef } }) | ConvertTo-Json -Depth 10
    }
    "mark-closed" {
        if ([string]::IsNullOrWhiteSpace($BridgeId)) {
            throw "BridgeId is required for action 'mark-closed'."
        }

        $ticket = $state.tickets | Where-Object { $_.bridgeId -eq $BridgeId } | Select-Object -First 1
        if ($null -eq $ticket) {
            throw "Bridge ticket not found: $BridgeId"
        }

        if ($ticket.status -eq "open" -and -not $Force) {
            throw "Bridge ticket '$BridgeId' is still open. Run verifier poll and close only when status is resolved-pending-close. Use -Force to override."
        }

        $closeEvent = if ($ticket.status -eq "open" -and $Force) { "manually-force-marked-closed" } else { "manually-marked-closed" }
        $closeNote = if ($ticket.status -eq "open" -and $Force) {
            "Forced closed while still open. Verify technical remediation before continuing."
        } else {
            "Marked closed after osTicket manual closure"
        }

        $ticket.status = "closed"
        $ticket.closedAt = (Get-Date).ToString("s")
        $ticket.history += [pscustomobject]@{
            at = (Get-Date).ToString("s")
            event = $closeEvent
            note = $closeNote
        }

        Write-BridgeState -State $state -StatePath $config.BridgeStatePath
        Write-BridgeEvent -Config $config -EventType "manual-mark-closed" -Data ([ordered]@{
            bridgeId = $BridgeId
            templateId = $ticket.templateId
            osTicketRef = $ticket.osTicket.ticketRef
        })

        [pscustomobject]@{
            updated = $true
            bridgeId = $BridgeId
            status = $ticket.status
            osTicketRef = $ticket.osTicket.ticketRef
        } | ConvertTo-Json -Depth 5
    }
    "mark-all-pending-closed" {
        $pending = @($state.tickets | Where-Object { $_.status -eq "resolved-pending-close" })
        foreach ($ticket in $pending) {
            $ticket.status = "closed"
            $ticket.closedAt = (Get-Date).ToString("s")
            $ticket.history += [pscustomobject]@{
                at = (Get-Date).ToString("s")
                event = "bulk-manually-marked-closed"
                note = "Bulk close after manual osTicket closure"
            }

            Write-BridgeEvent -Config $config -EventType "manual-mark-closed" -Data ([ordered]@{
                bridgeId = $ticket.bridgeId
                templateId = $ticket.templateId
                osTicketRef = $ticket.osTicket.ticketRef
            })
        }

        Write-BridgeState -State $state -StatePath $config.BridgeStatePath

        [pscustomobject]@{
            updated = $true
            count = $pending.Count
        } | ConvertTo-Json -Depth 5
    }
}

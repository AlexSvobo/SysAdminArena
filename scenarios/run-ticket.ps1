param(
    [string]$TicketId,
    [string]$Category,
    [switch]$Random,
    [switch]$AutoFix,
    [switch]$List,
    [switch]$ForceHost
)

$ErrorActionPreference = "Stop"

$catalogPath = "C:\SysAdminArena\ticket-engine\ticket-catalog.json"
if (-not (Test-Path $catalogPath)) {
    throw "Ticket catalog not found: $catalogPath"
}

$catalog = Get-Content -Path $catalogPath -Raw | ConvertFrom-Json
$tickets = @($catalog.tickets)

function Get-HostAliases {
    param([Parameter(Mandatory = $true)][string]$HostName)

    $aliases = @()
    $upper = $HostName.ToUpperInvariant()
    $aliases += $upper

    if ($upper -like "*.*") {
        $aliases += ($upper.Split('.')[0])
    }

    $aliasMap = @{
        "DC" = @("DC01")
        "DC01" = @("DC")
        "MEMBERSRV" = @("MEMBERSRV01")
        "MEMBERSRV01" = @("MEMBERSRV")
    }

    foreach ($a in @($aliases)) {
        if ($aliasMap.ContainsKey($a)) {
            $aliases += $aliasMap[$a]
        }
    }

    return @($aliases | Sort-Object -Unique)
}

if (-not $tickets -or $tickets.Count -eq 0) {
    throw "No tickets found in catalog."
}

if ($List -or (-not $TicketId -and -not $Random -and -not $Category)) {
    $tickets |
        Sort-Object category, id |
        Select-Object id, category, name, @{Name = "runOn"; Expression = { $_.runOn -join "," } }, validated |
        Format-Table -AutoSize
    Write-Host "Use -TicketId <ID> or -Random (optionally with -Category)." -ForegroundColor Cyan
    return
}

$candidates = $tickets

if ($Category) {
    $categoryLower = $Category.ToLowerInvariant()
    $candidates = @($candidates | Where-Object { $_.category.ToLowerInvariant() -eq $categoryLower })
}

if ($TicketId) {
    $targetId = $TicketId.ToUpperInvariant()
    $selected = @($candidates | Where-Object { $_.id.ToUpperInvariant() -eq $targetId } | Select-Object -First 1)
    if (-not $selected) {
        throw "Ticket '$TicketId' not found in catalog with current filters."
    }
    $ticket = $selected[0]
} elseif ($Random) {
    if (-not $candidates -or $candidates.Count -eq 0) {
        throw "No tickets available for the selected filters."
    }
    $ticket = Get-Random -InputObject $candidates
} else {
    throw "Provide -TicketId or -Random. Use -List to view options."
}

$currentHost = $env:COMPUTERNAME.ToUpperInvariant()
$allowedHosts = @($ticket.runOn | ForEach-Object { ([string]$_).ToUpperInvariant() })

$currentHostAliases = Get-HostAliases -HostName $currentHost
$isAllowed = [bool](@($allowedHosts | Where-Object { $currentHostAliases -contains $_ }).Count -gt 0)

if (-not $ForceHost -and -not $isAllowed) {
    throw "Ticket $($ticket.id) should run on: $($ticket.runOn -join ', '). Current host: $env:COMPUTERNAME. Use -ForceHost to override."
}

$runner = [string]$ticket.runner
if (-not (Test-Path $runner)) {
    throw "Runner script not found: $runner"
}

Write-Host "Running ticket $($ticket.id) - $($ticket.name)" -ForegroundColor Cyan
Write-Host "Runner: $runner" -ForegroundColor Gray
Write-Host "AutoFix: $AutoFix" -ForegroundColor Gray

& $runner -AutoFix:$AutoFix

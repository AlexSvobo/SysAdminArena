param(
    [string]$Scenario = "beginner",
    [switch]$AutoFix,
    [switch]$Shuffle,
    [int]$Limit = 0,
    [switch]$List
)

$ErrorActionPreference = "Stop"

$root = "C:\SysAdminArena"
$scenarioDir = Join-Path $root "scenarios"
$catalogPath = Join-Path $root "ticket-engine\ticket-catalog.json"
$runTicketScript = Join-Path $scenarioDir "run-ticket.ps1"

if (-not (Test-Path $catalogPath)) {
    throw "Missing ticket catalog: $catalogPath"
}
if (-not (Test-Path $runTicketScript)) {
    throw "Missing runner script: $runTicketScript"
}

function Resolve-ScenarioPath {
    param([string]$Input)

    if ([string]::IsNullOrWhiteSpace($Input)) {
        return (Join-Path $scenarioDir "beginner.json")
    }

    if (Test-Path $Input) {
        return (Resolve-Path $Input).Path
    }

    $withJson = if ($Input.ToLowerInvariant().EndsWith(".json")) { $Input } else { "$Input.json" }
    $candidate = Join-Path $scenarioDir $withJson

    if (Test-Path $candidate) {
        return $candidate
    }

    throw "Scenario file not found for '$Input'."
}

function Get-HostAliases {
    param([string]$HostName)

    $upper = $HostName.ToUpperInvariant()
    $aliases = @($upper)

    if ($upper -like "*.*") {
        $aliases += $upper.Split('.')[0]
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

if ($List) {
    Get-ChildItem -Path $scenarioDir -Filter "*.json" |
        Select-Object Name, LastWriteTime |
        Sort-Object Name |
        Format-Table -AutoSize
    return
}

$scenarioPath = Resolve-ScenarioPath -Input $Scenario
$scenarioObj = Get-Content -Path $scenarioPath -Raw | ConvertFrom-Json

if (-not $scenarioObj.tickets -or $scenarioObj.tickets.Count -eq 0) {
    throw "Scenario '$scenarioPath' has no tickets."
}

$catalog = Get-Content -Path $catalogPath -Raw | ConvertFrom-Json
$catalogMap = @{}
foreach ($t in @($catalog.tickets)) {
    $catalogMap[$t.id.ToUpperInvariant()] = $t
}

$currentHostAliases = Get-HostAliases -HostName $env:COMPUTERNAME
$ticketIds = @($scenarioObj.tickets | ForEach-Object { ([string]$_).ToUpperInvariant() })

if ($Shuffle) {
    $ticketIds = @($ticketIds | Sort-Object { Get-Random })
}

if ($Limit -gt 0 -and $Limit -lt $ticketIds.Count) {
    $ticketIds = @($ticketIds | Select-Object -First $Limit)
}

$selected = @()
$skipped = @()

foreach ($id in $ticketIds) {
    if (-not $catalogMap.ContainsKey($id)) {
        $skipped += [pscustomobject]@{ id = $id; reason = "Not in catalog" }
        continue
    }

    $ticket = $catalogMap[$id]
    $allowed = @($ticket.runOn | ForEach-Object { ([string]$_).ToUpperInvariant() })
    $isAllowed = [bool](@($allowed | Where-Object { $currentHostAliases -contains $_ }).Count -gt 0)

    if ($isAllowed) {
        $selected += $id
    } else {
        $skipped += [pscustomobject]@{ id = $id; reason = "Run on $($ticket.runOn -join ', ')" }
    }
}

Write-Host "Scenario: $($scenarioObj.name)" -ForegroundColor Cyan
Write-Host "Description: $($scenarioObj.description)" -ForegroundColor Gray
Write-Host "Host: $env:COMPUTERNAME" -ForegroundColor Gray
Write-Host "AutoFix: $AutoFix" -ForegroundColor Gray
Write-Host "Selected tickets for this host: $($selected.Count)" -ForegroundColor Gray

if ($skipped.Count -gt 0) {
    Write-Host "Skipped tickets:" -ForegroundColor Yellow
    $skipped | Format-Table -AutoSize
}

if ($selected.Count -eq 0) {
    Write-Host "No runnable tickets for this host in this scenario." -ForegroundColor Yellow
    return
}

foreach ($id in $selected) {
    Write-Host "`n=== Scenario ticket: $id ===" -ForegroundColor Cyan
    & $runTicketScript -TicketId $id -AutoFix:$AutoFix
}

param(
    [string[]]$ExpectedForwarders = @("1.1.1.1", "8.8.8.8")
)

$ErrorActionPreference = "Stop"
Import-Module DnsServer -ErrorAction Stop

$configured = @((Get-DnsServerForwarder -ErrorAction SilentlyContinue | Select-Object -ExpandProperty IPAddress) | ForEach-Object { $_.ToString() })
$configuredSorted = @($configured | Sort-Object -Unique)
$expectedSorted = @($ExpectedForwarders | Sort-Object -Unique)

$checks = @()
$hasAllExpected = -not (Compare-Object -ReferenceObject $expectedSorted -DifferenceObject $configuredSorted -IncludeEqual | Where-Object { $_.SideIndicator -eq "<=" })
$exactMatch = ($configuredSorted.Count -eq $expectedSorted.Count) -and $hasAllExpected

$checks += @{
    name = "ForwarderSetCorrect"
    passed = $exactMatch
    details = if ($exactMatch) {
        "Forwarders are correctly set to $($expectedSorted -join ', ')."
    } else {
        "Forwarders are currently: $($configuredSorted -join ', ')."
    }
}

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Set DNS forwarders back to 1.1.1.1 and 8.8.8.8."
    }
} | ConvertTo-Json -Depth 8

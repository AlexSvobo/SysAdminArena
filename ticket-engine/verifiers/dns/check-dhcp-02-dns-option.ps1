param(
    [string]$ScopeId = "192.168.100.0",
    [string]$ExpectedDns = "192.168.100.10"
)

$ErrorActionPreference = "Stop"
Import-Module DhcpServer -ErrorAction Stop

$checks = @()
$scope = Get-DhcpServerv4Scope -ScopeId $ScopeId -ErrorAction SilentlyContinue

if (-not $scope) {
    [ordered]@{
        passed = $false
        checks = @(
            @{ name = "ScopeExists"; passed = $false; details = "Scope '$ScopeId' is missing." }
        )
        hint = "Create or restore DHCP scope baseline first."
    } | ConvertTo-Json -Depth 8
    exit 0
}

$scopeActive = ($scope.State -eq "Active")
$checks += @{ name = "ScopeActive"; passed = $scopeActive; details = if ($scopeActive) { "DHCP scope is active." } else { "DHCP scope state is $($scope.State)." } }

$dnsOption = Get-DhcpServerv4OptionValue -ScopeId $ScopeId -OptionId 6 -ErrorAction SilentlyContinue
$dnsValues = @($dnsOption.Value | ForEach-Object { $_.ToString() })

$dnsCorrect = ($dnsValues.Count -eq 1 -and $dnsValues[0] -eq $ExpectedDns)
$checks += @{ name = "DnsOption006"; passed = $dnsCorrect; details = if ($dnsCorrect) { "DNS option 006 points to $ExpectedDns." } else { "DNS option 006 is: $($dnsValues -join ', ')." } }

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Set DHCP option 006 to $ExpectedDns and keep the scope active."
    }
} | ConvertTo-Json -Depth 8

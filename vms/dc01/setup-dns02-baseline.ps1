param(
    [string[]]$ExpectedForwarders = @("1.1.1.1", "8.8.8.8")
)

$ErrorActionPreference = "Stop"
Import-Module DnsServer -ErrorAction Stop

Set-DnsServerForwarder -IPAddress $ExpectedForwarders | Out-Null

$current = @((Get-DnsServerForwarder -ErrorAction SilentlyContinue | Select-Object -ExpandProperty IPAddress) | ForEach-Object { $_.ToString() })
$currentSorted = @($current | Sort-Object -Unique)
$expectedSorted = @($ExpectedForwarders | Sort-Object -Unique)

$ready = ($currentSorted.Count -eq $expectedSorted.Count) -and -not (Compare-Object -ReferenceObject $expectedSorted -DifferenceObject $currentSorted)

[ordered]@{
    baseline = "DNS"
    ticket = "DNS-02"
    expected_forwarders = $expectedSorted
    configured_forwarders = $currentSorted
    ready = [bool]$ready
} | ConvertTo-Json -Depth 6

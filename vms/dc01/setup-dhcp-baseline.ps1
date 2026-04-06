param(
    [string]$ScopeId = "192.168.100.0",
    [string]$StartRange = "192.168.100.100",
    [string]$EndRange = "192.168.100.200",
    [string]$SubnetMask = "255.255.255.0",
    [string]$ExpectedDns = "192.168.100.10",
    [string]$Router = "192.168.100.1",
    [string]$DnsDomain = "corp.lab"
)

$ErrorActionPreference = "Stop"
Import-Module DhcpServer -ErrorAction Stop

$scope = Get-DhcpServerv4Scope -ScopeId $ScopeId -ErrorAction SilentlyContinue
if (-not $scope) {
    Add-DhcpServerv4Scope -Name "CorpLabScope" -StartRange $StartRange -EndRange $EndRange -SubnetMask $SubnetMask | Out-Null
}

Set-DhcpServerv4Scope -ScopeId $ScopeId -State Active
Set-DhcpServerv4OptionValue -ScopeId $ScopeId -DnsServer $ExpectedDns -Router $Router -DnsDomain $DnsDomain

$dnsOption = Get-DhcpServerv4OptionValue -ScopeId $ScopeId -OptionId 6 -ErrorAction SilentlyContinue
$dnsValues = @($dnsOption.Value | ForEach-Object { $_.ToString() })

$scopePost = Get-DhcpServerv4Scope -ScopeId $ScopeId -ErrorAction Stop

[ordered]@{
    baseline = "DHCP"
    scope_id = $ScopeId
    scope_active = ($scopePost.State -eq "Active")
    dns_servers = $dnsValues
    expected_dns = $ExpectedDns
    ready = (($scopePost.State -eq "Active") -and ($dnsValues.Count -eq 1) -and ($dnsValues[0] -eq $ExpectedDns))
} | ConvertTo-Json -Depth 6

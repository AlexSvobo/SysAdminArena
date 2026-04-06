param(
    [string]$ScopeId = "192.168.100.0",
    [string]$WrongDns = "127.0.0.1"
)

$ErrorActionPreference = "Stop"
Import-Module DhcpServer -ErrorAction Stop

$scope = Get-DhcpServerv4Scope -ScopeId $ScopeId -ErrorAction SilentlyContinue
if (-not $scope) {
    throw "DHCP scope '$ScopeId' not found. Run setup-dhcp-baseline.ps1 first."
}

try {
    Set-DhcpServerv4OptionValue -ScopeId $ScopeId -DnsServer $WrongDns -ErrorAction Stop
} catch {
    # Some environments enforce DNS server validation on -DnsServer.
    # Fallback to direct option write to ensure deterministic ticket generation.
    Set-DhcpServerv4OptionValue -ScopeId $ScopeId -OptionId 6 -Value $WrongDns -ErrorAction Stop
}

$dnsOption = Get-DhcpServerv4OptionValue -ScopeId $ScopeId -OptionId 6 -ErrorAction SilentlyContinue
$dnsValues = @($dnsOption.Value | ForEach-Object { $_.ToString() })
$generated = ($dnsValues.Count -eq 1 -and $dnsValues[0] -eq $WrongDns)

[ordered]@{
    ticket_id = "DHCP-02"
    title = "Wrong DNS option in DHCP scope"
    scope_id = $ScopeId
    configured_dns = $dnsValues
    generated = $generated
    generated_at = (Get-Date).ToString("s")
    details = if ($generated) { "DHCP option 006 now points to $WrongDns." } else { "Could not set DHCP option 006 to wrong DNS value." }
} | ConvertTo-Json -Depth 6

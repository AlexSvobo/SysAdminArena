param(
    [string]$WrongForwarder = "192.168.100.99"
)

$ErrorActionPreference = "Stop"
Import-Module DnsServer -ErrorAction Stop

Set-DnsServerForwarder -IPAddress $WrongForwarder | Out-Null

$current = @((Get-DnsServerForwarder -ErrorAction SilentlyContinue | Select-Object -ExpandProperty IPAddress) | ForEach-Object { $_.ToString() })
$generated = ($current.Count -eq 1 -and $current[0] -eq $WrongForwarder)

[ordered]@{
    ticket_id = "DNS-02"
    title = "DNS forwarder configuration broken"
    generated = $generated
    generated_at = (Get-Date).ToString("s")
    configured_forwarders = $current
    details = if ($generated) { "DNS forwarder now points to $WrongForwarder." } else { "Could not set broken forwarder state." }
} | ConvertTo-Json -Depth 6

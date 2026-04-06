param(
    [string]$ReverseZoneName = "100.168.192.in-addr.arpa"
)

$ErrorActionPreference = "Stop"
Import-Module DnsServer -ErrorAction Stop

$zone = Get-DnsServerZone -Name $ReverseZoneName -ErrorAction SilentlyContinue
if ($zone) {
    Remove-DnsServerZone -Name $ReverseZoneName -Force
}

$post = Get-DnsServerZone -Name $ReverseZoneName -ErrorAction SilentlyContinue
$generated = -not [bool]$post

[ordered]@{
    ticket_id = "DNS-03"
    title = "Reverse lookup zone missing"
    reverse_zone = $ReverseZoneName
    generated = $generated
    generated_at = (Get-Date).ToString("s")
    details = if ($generated) { "Reverse zone $ReverseZoneName is missing." } else { "Could not remove reverse zone $ReverseZoneName." }
} | ConvertTo-Json -Depth 6

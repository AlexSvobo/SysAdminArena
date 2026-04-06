param(
    [string]$ZoneName = "corp.lab",
    [string]$RecordName = "intranet"
)

$ErrorActionPreference = "Stop"
Import-Module DnsServer -ErrorAction Stop

$fqdn = "$RecordName.$ZoneName"
$existing = Get-DnsServerResourceRecord -ZoneName $ZoneName -Name $RecordName -RRType A -ErrorAction SilentlyContinue

if ($existing) {
    foreach ($r in $existing) {
        Remove-DnsServerResourceRecord -ZoneName $ZoneName -RRType A -Name $RecordName -RecordData $r.RecordData.IPv4Address -Force -ErrorAction SilentlyContinue
    }
}

$after = Get-DnsServerResourceRecord -ZoneName $ZoneName -Name $RecordName -RRType A -ErrorAction SilentlyContinue
$missing = -not [bool]$after

[ordered]@{
    ticket_id = "DNS-01"
    title = "Intranet DNS A record missing"
    zone = $ZoneName
    record = $fqdn
    generated = $missing
    generated_at = (Get-Date).ToString("s")
    details = if ($missing) { "A record for $fqdn is missing." } else { "Failed to remove A record for $fqdn." }
} | ConvertTo-Json -Depth 5

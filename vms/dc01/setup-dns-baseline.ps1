param(
    [string]$ZoneName = "corp.lab",
    [string]$RecordName = "intranet",
    [string]$TargetIPv4 = "192.168.100.20"
)

$ErrorActionPreference = "Stop"
Import-Module DnsServer -ErrorAction Stop

$zone = Get-DnsServerZone -Name $ZoneName -ErrorAction SilentlyContinue
if (-not $zone) {
    throw "DNS zone '$ZoneName' does not exist."
}

$existing = Get-DnsServerResourceRecord -ZoneName $ZoneName -Name $RecordName -RRType A -ErrorAction SilentlyContinue
if ($existing) {
    foreach ($r in $existing) {
        Remove-DnsServerResourceRecord -ZoneName $ZoneName -RRType A -Name $RecordName -RecordData $r.RecordData.IPv4Address -Force -ErrorAction SilentlyContinue
    }
}

Add-DnsServerResourceRecordA -ZoneName $ZoneName -Name $RecordName -IPv4Address $TargetIPv4 -TimeToLive (New-TimeSpan -Minutes 30) | Out-Null

$after = Get-DnsServerResourceRecord -ZoneName $ZoneName -Name $RecordName -RRType A -ErrorAction Stop
$ips = @($after | ForEach-Object { $_.RecordData.IPv4Address.ToString() })

[ordered]@{
    baseline = "DNS"
    zone = $ZoneName
    record = "$RecordName.$ZoneName"
    expected_ip = $TargetIPv4
    current_ips = $ips
    ready = ($ips -contains $TargetIPv4)
} | ConvertTo-Json -Depth 5

param(
    [string]$ReverseZoneName = "100.168.192.in-addr.arpa",
    [string]$DcIp = "192.168.100.10",
    [string]$MemberIp = "192.168.100.20",
    [string]$DcPtr = "dc01.corp.lab.",
    [string]$MemberPtr = "membersrv01.corp.lab."
)

$ErrorActionPreference = "Stop"
Import-Module DnsServer -ErrorAction Stop

function Normalize-Fqdn {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) {
        return ""
    }
    return $Value.Trim().TrimEnd('.').ToLowerInvariant()
}

$zone = Get-DnsServerZone -Name $ReverseZoneName -ErrorAction SilentlyContinue
if (-not $zone) {
    Add-DnsServerPrimaryZone -NetworkId "192.168.100.0/24" -ReplicationScope Domain | Out-Null
    $zone = Get-DnsServerZone -Name $ReverseZoneName -ErrorAction Stop
}

# Ensure PTR records for key hosts exist and point to expected FQDNs.
foreach ($entry in @(
    @{ Name = "10"; Ptr = $DcPtr },
    @{ Name = "20"; Ptr = $MemberPtr }
)) {
    $existing = Get-DnsServerResourceRecord -ZoneName $ReverseZoneName -Name $entry.Name -RRType PTR -ErrorAction SilentlyContinue
    if ($existing) {
        foreach ($r in $existing) {
            Remove-DnsServerResourceRecord -ZoneName $ReverseZoneName -RRType PTR -Name $entry.Name -RecordData $r.RecordData.PtrDomainName -Force -ErrorAction SilentlyContinue
        }
    }

    Add-DnsServerResourceRecordPtr -ZoneName $ReverseZoneName -Name $entry.Name -PtrDomainName $entry.Ptr | Out-Null
}

$ptr10 = Get-DnsServerResourceRecord -ZoneName $ReverseZoneName -Name "10" -RRType PTR -ErrorAction SilentlyContinue
$ptr20 = Get-DnsServerResourceRecord -ZoneName $ReverseZoneName -Name "20" -RRType PTR -ErrorAction SilentlyContinue

$ptr10Val = if ($ptr10) { [string]$ptr10[0].RecordData.PtrDomainName } else { "" }
$ptr20Val = if ($ptr20) { [string]$ptr20[0].RecordData.PtrDomainName } else { "" }

$ptr10Norm = Normalize-Fqdn -Value $ptr10Val
$ptr20Norm = Normalize-Fqdn -Value $ptr20Val
$dcPtrNorm = Normalize-Fqdn -Value $DcPtr
$memberPtrNorm = Normalize-Fqdn -Value $MemberPtr

$resolveOk = $false
try {
    $res = Resolve-DnsName -Name $DcIp -Type PTR -Server 127.0.0.1 -ErrorAction Stop
    $ptrNames = @($res | Where-Object { $_.Type -eq "PTR" } | Select-Object -ExpandProperty NameHost)
    $ptrNamesNorm = @($ptrNames | ForEach-Object { Normalize-Fqdn -Value $_ })
    $resolveOk = ($ptrNamesNorm -contains $dcPtrNorm)
} catch {
    $resolveOk = $false
}

[ordered]@{
    baseline = "DNS"
    ticket = "DNS-03"
    reverse_zone = $ReverseZoneName
    ptr_10 = $ptr10Val
    ptr_20 = $ptr20Val
    resolver_ok = $resolveOk
    ready = ($ptr10Norm -eq $dcPtrNorm -and $ptr20Norm -eq $memberPtrNorm -and $resolveOk)
} | ConvertTo-Json -Depth 6

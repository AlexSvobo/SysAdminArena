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

$checks = @()
$zone = Get-DnsServerZone -Name $ReverseZoneName -ErrorAction SilentlyContinue

if (-not $zone) {
    [ordered]@{
        passed = $false
        checks = @(
            @{ name = "ReverseZoneExists"; passed = $false; details = "Reverse zone '$ReverseZoneName' is missing." }
        )
        hint = "Recreate reverse zone and required PTR records."
    } | ConvertTo-Json -Depth 8
    exit 0
}

$checks += @{ name = "ReverseZoneExists"; passed = $true; details = "Reverse zone '$ReverseZoneName' exists." }

$ptr10 = Get-DnsServerResourceRecord -ZoneName $ReverseZoneName -Name "10" -RRType PTR -ErrorAction SilentlyContinue
$ptr20 = Get-DnsServerResourceRecord -ZoneName $ReverseZoneName -Name "20" -RRType PTR -ErrorAction SilentlyContinue

$ptr10Val = if ($ptr10) { [string]$ptr10[0].RecordData.PtrDomainName } else { "" }
$ptr20Val = if ($ptr20) { [string]$ptr20[0].RecordData.PtrDomainName } else { "" }

$ptr10Norm = Normalize-Fqdn -Value $ptr10Val
$ptr20Norm = Normalize-Fqdn -Value $ptr20Val
$dcPtrNorm = Normalize-Fqdn -Value $DcPtr
$memberPtrNorm = Normalize-Fqdn -Value $MemberPtr

$ptr10Ok = ($ptr10Norm -eq $dcPtrNorm)
$ptr20Ok = ($ptr20Norm -eq $memberPtrNorm)

$checks += @{ name = "Ptr10"; passed = $ptr10Ok; details = if ($ptr10Ok) { "10 PTR points to $DcPtr" } else { "10 PTR is '$ptr10Val'" } }
$checks += @{ name = "Ptr20"; passed = $ptr20Ok; details = if ($ptr20Ok) { "20 PTR points to $MemberPtr" } else { "20 PTR is '$ptr20Val'" } }

$resolveDcOk = $false
$resolvedDc = @()
try {
    $resDc = Resolve-DnsName -Name $DcIp -Type PTR -Server 127.0.0.1 -ErrorAction Stop
    $resolvedDc = @($resDc | Where-Object { $_.Type -eq "PTR" } | Select-Object -ExpandProperty NameHost)
    $resolvedDcNorm = @($resolvedDc | ForEach-Object { Normalize-Fqdn -Value $_ })
    $resolveDcOk = $resolvedDcNorm -contains $dcPtrNorm
} catch {
    $resolveDcOk = $false
}

$checks += @{ name = "ResolveDcPtr"; passed = $resolveDcOk; details = if ($resolveDcOk) { "$DcIp resolves to $DcPtr" } else { "$DcIp resolves to: $($resolvedDc -join ', ')" } }

$resolveMemberOk = $false
$resolvedMember = @()
try {
    $resMember = Resolve-DnsName -Name $MemberIp -Type PTR -Server 127.0.0.1 -ErrorAction Stop
    $resolvedMember = @($resMember | Where-Object { $_.Type -eq "PTR" } | Select-Object -ExpandProperty NameHost)
    $resolvedMemberNorm = @($resolvedMember | ForEach-Object { Normalize-Fqdn -Value $_ })
    $resolveMemberOk = $resolvedMemberNorm -contains $memberPtrNorm
} catch {
    $resolveMemberOk = $false
}

$checks += @{ name = "ResolveMemberPtr"; passed = $resolveMemberOk; details = if ($resolveMemberOk) { "$MemberIp resolves to $MemberPtr" } else { "$MemberIp resolves to: $($resolvedMember -join ', ')" } }

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Recreate reverse zone and PTR records for .10 and .20."
    }
} | ConvertTo-Json -Depth 8

param(
    [string]$ZoneName = "corp.lab",
    [string]$RecordName = "intranet",
    [string]$ExpectedIPv4 = "192.168.100.20"
)

$ErrorActionPreference = "Stop"
Import-Module DnsServer -ErrorAction Stop

$fqdn = "$RecordName.$ZoneName"
$checks = @()

$records = Get-DnsServerResourceRecord -ZoneName $ZoneName -Name $RecordName -RRType A -ErrorAction SilentlyContinue
$exists = [bool]$records

$checks += @{
    name = "RecordExists"
    passed = $exists
    details = if ($exists) { "A record exists for $fqdn." } else { "A record is missing for $fqdn." }
}

$ipMatch = $false
if ($records) {
    $ips = @($records | ForEach-Object { $_.RecordData.IPv4Address.ToString() })
    $ipMatch = $ips -contains $ExpectedIPv4
    $checks += @{
        name = "RecordTargetCorrect"
        passed = $ipMatch
        details = if ($ipMatch) { "$fqdn points to $ExpectedIPv4." } else { "$fqdn points to: $($ips -join ', ')." }
    }

    $resolveOk = $false
    try {
        $resolved = Resolve-DnsName -Name $fqdn -Server 127.0.0.1 -Type A -ErrorAction Stop
        $resolvedIps = @($resolved | Where-Object { $_.Type -eq "A" } | Select-Object -ExpandProperty IPAddress)
        $resolveOk = $resolvedIps -contains $ExpectedIPv4
        $checks += @{
            name = "ResolutionWorks"
            passed = $resolveOk
            details = if ($resolveOk) { "Resolver returns $ExpectedIPv4 for $fqdn." } else { "Resolver returned: $($resolvedIps -join ', ')." }
        }
    } catch {
        $checks += @{
            name = "ResolutionWorks"
            passed = $false
            details = "Resolver could not resolve $fqdn."
        }
    }
}

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Recreate intranet.$ZoneName as an A record pointing to $ExpectedIPv4 and validate resolution."
    }
} | ConvertTo-Json -Depth 8

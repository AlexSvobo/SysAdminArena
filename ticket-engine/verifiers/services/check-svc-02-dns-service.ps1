param(
    [string]$ServiceName = "DNS"
)

$ErrorActionPreference = "Stop"

$service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if (-not $service) {
    [ordered]@{
        passed = $false
        checks = @(
            @{ name = "ServiceExists"; passed = $false; details = "Service '$ServiceName' not found." }
        )
        hint = "Use this verifier on DC01 where DNS service exists."
    } | ConvertTo-Json -Depth 8
    exit 0
}

$cim = Get-CimInstance -ClassName Win32_Service -Filter "Name='$ServiceName'"
$checks = @()

$checks += @{ name = "ServiceRunning"; passed = ($service.Status -eq "Running"); details = if ($service.Status -eq "Running") { "DNS service is running." } else { "DNS service is $($service.Status)." } }
$checks += @{ name = "StartupAutomatic"; passed = ($cim.StartMode -eq "Auto"); details = if ($cim.StartMode -eq "Auto") { "DNS startup is Automatic." } else { "DNS startup mode is $($cim.StartMode)." } }

$resolveOk = $false
$resolvedIps = @()
try {
    $resolved = Resolve-DnsName -Name "dc01.corp.lab" -Server 127.0.0.1 -Type A -ErrorAction Stop
    $resolvedIps = @($resolved | Where-Object { $_.Type -eq "A" } | Select-Object -ExpandProperty IPAddress)
    $resolveOk = $resolvedIps -contains "192.168.100.10"
} catch {
    $resolveOk = $false
}

$checks += @{ name = "DnsResolution"; passed = $resolveOk; details = if ($resolveOk) { "Resolver returns 192.168.100.10 for dc01.corp.lab." } else { "Resolver returned: $($resolvedIps -join ', ')." } }

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Start DNS service, set startup to Automatic, and verify local DNS resolution."
    }
} | ConvertTo-Json -Depth 8

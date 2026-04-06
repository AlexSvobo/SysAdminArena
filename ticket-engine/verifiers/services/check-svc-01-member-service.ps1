param(
    [string]$ServiceName = "Spooler"
)

$ErrorActionPreference = "Stop"

$service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if (-not $service) {
    [ordered]@{
        passed = $false
        checks = @(
            @{ name = "ServiceExists"; passed = $false; details = "Service '$ServiceName' not found." }
        )
        hint = "Use a valid service name for this scenario."
    } | ConvertTo-Json -Depth 8
    exit 0
}

$cim = Get-CimInstance -ClassName Win32_Service -Filter "Name='$ServiceName'"
$startMode = $cim.StartMode

$checks = @(
    @{ name = "ServiceRunning"; passed = ($service.Status -eq "Running"); details = if ($service.Status -eq "Running") { "$ServiceName is running." } else { "$ServiceName is $($service.Status)." } },
    @{ name = "StartupAutomatic"; passed = ($startMode -eq "Auto"); details = if ($startMode -eq "Auto") { "$ServiceName startup is Automatic." } else { "$ServiceName startup mode is $startMode." } }
)

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Set service startup to Automatic and start the service."
    }
} | ConvertTo-Json -Depth 8

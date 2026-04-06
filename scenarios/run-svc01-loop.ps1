param(
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

$baselineScript = "C:\SysAdminArena\vms\membersrv01\setup-services-baseline.ps1"
$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\services\svc-01-member-service-stopped.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-01-member-service.ps1"

foreach ($script in @($baselineScript, $genScript, $verifyScript)) {
    if (-not (Test-Path $script)) {
        throw "Missing script: $script"
    }
}

Write-Host "=== SVC-01: Ensure baseline ===" -ForegroundColor Cyan
& $baselineScript

Write-Host "=== SVC-01: Generate break ===" -ForegroundColor Cyan
& $genScript

Write-Host "=== SVC-01: Verify after break ===" -ForegroundColor Cyan
& $verifyScript

if ($AutoFix) {
    Write-Host "=== SVC-01: Apply fix ===" -ForegroundColor Cyan
    & $baselineScript

    Write-Host "=== SVC-01: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript
}

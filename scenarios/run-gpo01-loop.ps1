param(
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

$baselineScript = "C:\SysAdminArena\vms\dc01\setup-gpo-baseline.ps1"
$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\gpo\gpo-01-hr-drive-map-link-disabled.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\gpo\check-gpo-01-hr-drive-map.ps1"

foreach ($script in @($baselineScript, $genScript, $verifyScript)) {
    if (-not (Test-Path $script)) {
        throw "Missing script: $script"
    }
}

Write-Host "=== GPO-01: Ensure baseline ===" -ForegroundColor Cyan
& $baselineScript

Write-Host "=== GPO-01: Generate break ===" -ForegroundColor Cyan
& $genScript

Write-Host "=== GPO-01: Verify after break ===" -ForegroundColor Cyan
& $verifyScript

if ($AutoFix) {
    Write-Host "=== GPO-01: Apply fix ===" -ForegroundColor Cyan
    & $baselineScript

    Write-Host "=== GPO-01: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript
}

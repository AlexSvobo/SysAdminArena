param(
    [string]$UserSam = "noah.king",
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

$baselineScript = "C:\SysAdminArena\vms\dc01\setup-acc04-baseline.ps1"
$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-04-wrong-group-membership.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-04-group-membership.ps1"

foreach ($script in @($baselineScript, $genScript, $verifyScript)) {
    if (-not (Test-Path $script)) {
        throw "Missing script: $script"
    }
}

Write-Host "=== ACC-04: Ensure baseline ===" -ForegroundColor Cyan
& $baselineScript -UserSam $UserSam

Write-Host "=== ACC-04: Generate break ===" -ForegroundColor Cyan
& $genScript -UserSam $UserSam

Write-Host "=== ACC-04: Verify after break ===" -ForegroundColor Cyan
& $verifyScript -UserSam $UserSam

if ($AutoFix) {
    Write-Host "=== ACC-04: Apply fix ===" -ForegroundColor Cyan
    & $baselineScript -UserSam $UserSam

    Write-Host "=== ACC-04: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript -UserSam $UserSam
}

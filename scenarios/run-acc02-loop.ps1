param(
    [string]$UserSam = "noah.king",
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

$baselineScript = "C:\SysAdminArena\vms\dc01\setup-accounts-baseline.ps1"
$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-02-account-disabled.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-02-account-enabled.ps1"

foreach ($script in @($baselineScript, $genScript, $verifyScript)) {
    if (-not (Test-Path $script)) {
        throw "Missing script: $script"
    }
}

Write-Host "=== ACC-02: Ensure baseline ===" -ForegroundColor Cyan
& $baselineScript -UserSam $UserSam

Write-Host "=== ACC-02: Generate break ===" -ForegroundColor Cyan
& $genScript -UserSam $UserSam

Write-Host "=== ACC-02: Verify after break ===" -ForegroundColor Cyan
& $verifyScript -UserSam $UserSam

if ($AutoFix) {
    Write-Host "=== ACC-02: Apply fix ===" -ForegroundColor Cyan
    Enable-ADAccount -Identity $UserSam

    Write-Host "=== ACC-02: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript -UserSam $UserSam
}

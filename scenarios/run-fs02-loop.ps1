param(
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

$baselineScript = "C:\SysAdminArena\vms\membersrv01\setup-fs02-baseline.ps1"
$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\fileservices\fs-02-finance-overprivileged.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-02-finance-overprivileged.ps1"

foreach ($script in @($baselineScript, $genScript, $verifyScript)) {
    if (-not (Test-Path $script)) {
        throw "Missing script: $script"
    }
}

Write-Host "=== FS-02: Ensure baseline ===" -ForegroundColor Cyan
& $baselineScript

Write-Host "=== FS-02: Generate break ===" -ForegroundColor Cyan
& $genScript

Write-Host "=== FS-02: Verify after break ===" -ForegroundColor Cyan
& $verifyScript

if ($AutoFix) {
    Write-Host "=== FS-02: Apply fix ===" -ForegroundColor Cyan
    & $baselineScript

    Write-Host "=== FS-02: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript
}

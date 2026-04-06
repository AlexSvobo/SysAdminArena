param(
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

$baselineScript = "C:\SysAdminArena\vms\dc01\setup-svc02-baseline.ps1"
$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\services\svc-02-dns-service-stopped.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-02-dns-service.ps1"

foreach ($script in @($baselineScript, $genScript, $verifyScript)) {
    if (-not (Test-Path $script)) {
        throw "Missing script: $script"
    }
}

Write-Host "=== SVC-02: Ensure baseline ===" -ForegroundColor Cyan
& $baselineScript

Write-Host "=== SVC-02: Generate break ===" -ForegroundColor Cyan
& $genScript

Write-Host "=== SVC-02: Verify after break ===" -ForegroundColor Cyan
& $verifyScript

if ($AutoFix) {
    Write-Host "=== SVC-02: Apply fix ===" -ForegroundColor Cyan
    & $baselineScript

    Write-Host "=== SVC-02: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript
}

param(
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

$baselineScript = "C:\SysAdminArena\vms\dc01\setup-dns03-baseline.ps1"
$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\dns\dns-03-reverse-zone-missing.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\dns\check-dns-03-reverse-zone.ps1"

foreach ($script in @($baselineScript, $genScript, $verifyScript)) {
    if (-not (Test-Path $script)) {
        throw "Missing script: $script"
    }
}

Write-Host "=== DNS-03: Ensure baseline ===" -ForegroundColor Cyan
& $baselineScript

Write-Host "=== DNS-03: Generate break ===" -ForegroundColor Cyan
& $genScript

Write-Host "=== DNS-03: Verify after break ===" -ForegroundColor Cyan
& $verifyScript

if ($AutoFix) {
    Write-Host "=== DNS-03: Apply fix ===" -ForegroundColor Cyan
    & $baselineScript

    Write-Host "=== DNS-03: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript
}

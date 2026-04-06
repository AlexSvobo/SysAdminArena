param(
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

$baselineScript = "C:\SysAdminArena\vms\dc01\setup-dhcp-baseline.ps1"
$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\dns\dhcp-02-wrong-dns-option.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\dns\check-dhcp-02-dns-option.ps1"

foreach ($script in @($baselineScript, $genScript, $verifyScript)) {
    if (-not (Test-Path $script)) {
        throw "Missing script: $script"
    }
}

Write-Host "=== DHCP-02: Ensure baseline ===" -ForegroundColor Cyan
& $baselineScript

Write-Host "=== DHCP-02: Generate break ===" -ForegroundColor Cyan
& $genScript

Write-Host "=== DHCP-02: Verify after break ===" -ForegroundColor Cyan
& $verifyScript

if ($AutoFix) {
    Write-Host "=== DHCP-02: Apply fix ===" -ForegroundColor Cyan
    & $baselineScript

    Write-Host "=== DHCP-02: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript
}

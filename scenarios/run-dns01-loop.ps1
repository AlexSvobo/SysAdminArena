param(
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command Get-DnsServerResourceRecord -ErrorAction SilentlyContinue)) {
    throw "DnsServer module is not available. Run this on DC01."
}

$baselineScript = "C:\SysAdminArena\vms\dc01\setup-dns-baseline.ps1"
$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\dns\dns-01-intranet-a-record-deleted.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\dns\check-dns-01-intranet-a-record.ps1"

foreach ($script in @($baselineScript, $genScript, $verifyScript)) {
    if (-not (Test-Path $script)) {
        throw "Missing script: $script"
    }
}

Write-Host "=== DNS-01: Ensure baseline ===" -ForegroundColor Cyan
& $baselineScript

Write-Host "=== DNS-01: Generate break ===" -ForegroundColor Cyan
& $genScript

Write-Host "=== DNS-01: Verify after break ===" -ForegroundColor Cyan
& $verifyScript

if ($AutoFix) {
    Write-Host "=== DNS-01: Apply fix ===" -ForegroundColor Cyan
    & $baselineScript

    Write-Host "=== DNS-01: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript
}

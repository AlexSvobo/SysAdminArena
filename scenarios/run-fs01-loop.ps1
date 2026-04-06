param(
    [switch]$AutoFix
)

$ErrorActionPreference = "Stop"

$genScript = "C:\SysAdminArena\ticket-engine\problem-generators\fileservices\fs-01-hr-share-access-broken.ps1"
$verifyScript = "C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-01-hr-share-access.ps1"

if (-not (Test-Path $genScript)) { throw "Missing generator script: $genScript" }
if (-not (Test-Path $verifyScript)) { throw "Missing verifier script: $verifyScript" }

Write-Host "=== FS-01: Generate break ===" -ForegroundColor Cyan
& $genScript

Write-Host "=== FS-01: Verify after break ===" -ForegroundColor Cyan
& $verifyScript

if ($AutoFix) {
    Write-Host "=== FS-01: Apply fix ===" -ForegroundColor Cyan
    Grant-SmbShareAccess -Name "HR" -AccountName "CORP\FS-HR-Read" -AccessRight Read -Force | Out-Null
    icacls C:\Shares\HR /grant "CORP\FS-HR-Read:(OI)(CI)RX" | Out-Null

    Write-Host "=== FS-01: Verify after fix ===" -ForegroundColor Cyan
    & $verifyScript
}

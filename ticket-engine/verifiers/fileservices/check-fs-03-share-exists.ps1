param(
    [string]$ShareName = "HR",
    [string]$ExpectedPath = "C:\Shares\HR"
)

$ErrorActionPreference = "Stop"

$checks = @()
$share = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue

$shareExists = [bool]$share
$checks += @{
    name = "ShareExists"
    passed = $shareExists
    details = if ($shareExists) { "Share '$ShareName' exists." } else { "Share '$ShareName' is missing." }
}

if ($shareExists) {
    $pathMatch = ([string]$share.Path -eq $ExpectedPath)
    $checks += @{
        name = "SharePathCorrect"
        passed = $pathMatch
        details = if ($pathMatch) { "Share path is $ExpectedPath." } else { "Share path is $($share.Path)." }
    }
}

$pathExists = Test-Path $ExpectedPath
$checks += @{
    name = "PathExists"
    passed = $pathExists
    details = if ($pathExists) { "Folder $ExpectedPath exists." } else { "Folder $ExpectedPath is missing." }
}

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Recreate the missing share and ensure it points to C:\\Shares\\HR."
    }
} | ConvertTo-Json -Depth 8

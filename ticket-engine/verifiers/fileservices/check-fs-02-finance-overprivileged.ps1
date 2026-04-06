param(
    [string]$ShareName = "HR",
    [string]$Path = "C:\Shares\HR",
    [string]$FinanceGroup = "CORP\Finance-Users"
)

$ErrorActionPreference = "Stop"

$checks = @()
$share = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
if (-not $share) {
    [ordered]@{
        passed = $false
        checks = @(
            @{ name = "ShareExists"; passed = $false; details = "Share '$ShareName' is missing." }
        )
        hint = "Recreate HR share by running C:\SysAdminArena\vms\membersrv01\setup-fileservices.ps1, then rerun setup-fs02-baseline.ps1."
    } | ConvertTo-Json -Depth 8
    exit 0
}

$checks += @{ name = "ShareExists"; passed = $true; details = "Share '$ShareName' exists." }

$shareAccess = Get-SmbShareAccess -Name $ShareName -ErrorAction SilentlyContinue
$financeShare = @($shareAccess | Where-Object {
    $_.AccountName -ieq $FinanceGroup -and $_.AccessControlType -eq "Allow"
})

$shareOverPriv = [bool]($financeShare | Where-Object { $_.AccessRight -in @("Full", "Change") })
$checks += @{
    name = "FinanceNotOverprivilegedShare"
    passed = -not $shareOverPriv
    details = if (-not $shareOverPriv) {
        "$FinanceGroup does not have Full/Change on share ACL."
    } else {
        "$FinanceGroup has over-privileged share right(s): $((@($financeShare | Select-Object -ExpandProperty AccessRight) -join ', '))."
    }
}

$acl = Get-Acl -Path $Path
$financeNtfs = @($acl.Access | Where-Object {
    $_.IdentityReference -like "*$FinanceGroup" -and
    $_.AccessControlType -eq "Allow"
})

$ntfsOverPriv = [bool]($financeNtfs | Where-Object {
    $_.FileSystemRights.ToString() -match "Modify|FullControl"
})

$checks += @{
    name = "FinanceNotOverprivilegedNtfs"
    passed = -not $ntfsOverPriv
    details = if (-not $ntfsOverPriv) {
        "$FinanceGroup does not have Modify/FullControl on NTFS."
    } else {
        "$FinanceGroup has over-privileged NTFS right(s): $((@($financeNtfs | Select-Object -ExpandProperty FileSystemRights) -join ', '))."
    }
}

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Remove excessive Finance-Users permissions from both share and NTFS ACLs on HR share."
    }
} | ConvertTo-Json -Depth 8

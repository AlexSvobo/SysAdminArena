param(
    [string]$ShareName = "HR",
    [string]$Path = "C:\Shares\HR",
    [string]$FinanceGroup = "CORP\Finance-Users"
)

$ErrorActionPreference = "Stop"

$share = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
if (-not $share) {
    $repairScript = "C:\SysAdminArena\vms\membersrv01\setup-fileservices.ps1"
    if (-not (Test-Path $repairScript)) {
        throw "Share '$ShareName' does not exist and repair script is missing: $repairScript"
    }

    & $repairScript | Out-Null
    $share = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
    if (-not $share) {
        throw "Share '$ShareName' does not exist after repair attempt."
    }
}

# Remove any explicit share ACEs for Finance-Users.
Revoke-SmbShareAccess -Name $ShareName -AccountName $FinanceGroup -Force -ErrorAction SilentlyContinue | Out-Null

# Remove explicit NTFS grants for Finance-Users if present.
icacls $Path /remove:g $FinanceGroup | Out-Null

$shareAccess = Get-SmbShareAccess -Name $ShareName -ErrorAction SilentlyContinue
$financeShare = @($shareAccess | Where-Object {
    $_.AccountName -ieq $FinanceGroup -and $_.AccessControlType -eq "Allow"
})

$acl = Get-Acl -Path $Path
$financeNtfs = @($acl.Access | Where-Object {
    $_.IdentityReference -like "*$FinanceGroup"
})

[ordered]@{
    baseline = "FileServices"
    ticket = "FS-02"
    share = $ShareName
    finance_share_entries = @($financeShare | ForEach-Object { $_.AccessRight.ToString() })
    finance_ntfs_entries = @($financeNtfs | ForEach-Object { $_.FileSystemRights.ToString() })
    ready = ($financeShare.Count -eq 0 -and $financeNtfs.Count -eq 0)
} | ConvertTo-Json -Depth 6

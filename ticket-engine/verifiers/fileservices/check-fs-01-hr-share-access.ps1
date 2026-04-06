param(
    [string]$ShareName = "HR",
    [string]$ExpectedReadAccount = "CORP\FS-HR-Read",
    [string]$ExpectedWriteAccount = "CORP\FS-HR-Write"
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
        hint = "Recreate the HR share on MEMBERSRV01 before retrying."
    } | ConvertTo-Json -Depth 8
    exit 0
}

$shareAccess = Get-SmbShareAccess -Name $ShareName -ErrorAction SilentlyContinue
$readShareOk = [bool]($shareAccess | Where-Object {
    $_.AccountName -ieq $ExpectedReadAccount -and $_.AccessControlType -eq "Allow" -and $_.AccessRight -in @("Read","Change","Full")
})
$writeShareOk = [bool]($shareAccess | Where-Object {
    $_.AccountName -ieq $ExpectedWriteAccount -and $_.AccessControlType -eq "Allow" -and $_.AccessRight -in @("Change","Full")
})

$checks += @{ name = "ShareReadGroupPresent"; passed = $readShareOk; details = if ($readShareOk) { "$ExpectedReadAccount has share access." } else { "$ExpectedReadAccount is missing from share ACL." } }
$checks += @{ name = "ShareWriteGroupPresent"; passed = $writeShareOk; details = if ($writeShareOk) { "$ExpectedWriteAccount has share access." } else { "$ExpectedWriteAccount is missing from share ACL." } }

$acl = Get-Acl -Path $share.Path
$readNtfsOk = [bool]($acl.Access | Where-Object {
    $_.IdentityReference -like "*$ExpectedReadAccount" -and
    $_.AccessControlType -eq "Allow" -and
    ($_.FileSystemRights.ToString() -match "Read|ReadAndExecute|Modify|FullControl")
})
$writeNtfsOk = [bool]($acl.Access | Where-Object {
    $_.IdentityReference -like "*$ExpectedWriteAccount" -and
    $_.AccessControlType -eq "Allow" -and
    ($_.FileSystemRights.ToString() -match "Modify|FullControl")
})

$checks += @{ name = "NtfsReadGroupPresent"; passed = $readNtfsOk; details = if ($readNtfsOk) { "$ExpectedReadAccount has NTFS rights." } else { "$ExpectedReadAccount is missing NTFS rights." } }
$checks += @{ name = "NtfsWriteGroupPresent"; passed = $writeNtfsOk; details = if ($writeNtfsOk) { "$ExpectedWriteAccount has NTFS rights." } else { "$ExpectedWriteAccount is missing NTFS rights." } }

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Restore HR share permissions for FS-HR-Read and FS-HR-Write at both share and NTFS layers."
    }
} | ConvertTo-Json -Depth 8

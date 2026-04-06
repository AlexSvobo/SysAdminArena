param(
    [string]$ShareName = "HR",
    [string]$TargetAccount = "CORP\FS-HR-Read"
)

$ErrorActionPreference = "Stop"

$share = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
if (-not $share) {
    throw "Share '$ShareName' does not exist. Run setup-fileservices.ps1 first."
}

$before = Get-SmbShareAccess -Name $ShareName -ErrorAction SilentlyContinue
$hadAccount = [bool]($before | Where-Object {
    $_.AccountName -ieq $TargetAccount -and $_.AccessControlType -eq "Allow"
})

if ($hadAccount) {
    Revoke-SmbShareAccess -Name $ShareName -AccountName $TargetAccount -Force -ErrorAction SilentlyContinue | Out-Null
}

$after = Get-SmbShareAccess -Name $ShareName -ErrorAction SilentlyContinue
$stillPresent = [bool]($after | Where-Object {
    $_.AccountName -ieq $TargetAccount -and $_.AccessControlType -eq "Allow"
})

[ordered]@{
    ticket_id = "FS-01"
    title = "HR share access broken"
    share = $ShareName
    removed_account = $TargetAccount
    generated = -not $stillPresent
    generated_at = (Get-Date).ToString("s")
    details = if (-not $stillPresent) {
        "Read access for $TargetAccount was removed from share '$ShareName'."
    } else {
        "Could not remove share access for $TargetAccount."
    }
} | ConvertTo-Json -Depth 6

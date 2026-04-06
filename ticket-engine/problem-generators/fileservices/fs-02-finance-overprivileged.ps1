param(
    [string]$ShareName = "HR",
    [string]$Path = "C:\Shares\HR",
    [string]$FinanceGroup = "CORP\Finance-Users"
)

$ErrorActionPreference = "Stop"

$share = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
if (-not $share) {
    throw "Share '$ShareName' does not exist. Run setup-fileservices.ps1 first."
}

Grant-SmbShareAccess -Name $ShareName -AccountName $FinanceGroup -AccessRight Full -Force | Out-Null
icacls $Path /grant "${FinanceGroup}:(OI)(CI)F" | Out-Null

$shareAccess = Get-SmbShareAccess -Name $ShareName -ErrorAction SilentlyContinue
$financeShare = @($shareAccess | Where-Object {
    $_.AccountName -ieq $FinanceGroup -and $_.AccessControlType -eq "Allow"
})

$generated = [bool]($financeShare | Where-Object { $_.AccessRight -in @("Full", "Change") })

[ordered]@{
    ticket_id = "FS-02"
    title = "Finance has excessive access to HR share"
    share = $ShareName
    account = $FinanceGroup
    generated = $generated
    generated_at = (Get-Date).ToString("s")
    details = if ($generated) {
        "$FinanceGroup now has over-privileged access on $ShareName."
    } else {
        "Could not apply over-privileged share access for $FinanceGroup."
    }
} | ConvertTo-Json -Depth 6

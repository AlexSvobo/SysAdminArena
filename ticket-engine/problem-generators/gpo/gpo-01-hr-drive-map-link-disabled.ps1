param(
    [string]$GpoName = "GPO-HR-DriveMap",
    [string]$HrOuDn = ""
)

$ErrorActionPreference = "Stop"
Import-Module ActiveDirectory -ErrorAction Stop
Import-Module GroupPolicy -ErrorAction Stop

$domainDn = (Get-ADDomain).DistinguishedName
if ([string]::IsNullOrWhiteSpace($HrOuDn)) {
    $HrOuDn = "OU=HR,OU=Users-Org,$domainDn"
}

$gpo = Get-GPO -Name $GpoName -ErrorAction SilentlyContinue
if (-not $gpo) {
    throw "GPO '$GpoName' not found. Run setup-gpo-baseline.ps1 first."
}

$link = (Get-GPInheritance -Target $HrOuDn).GpoLinks | Where-Object { $_.DisplayName -eq $GpoName }
if (-not $link) {
    throw "GPO '$GpoName' is not linked to '$HrOuDn'. Run setup-gpo-baseline.ps1 first."
}

Set-GPLink -Name $GpoName -Target $HrOuDn -LinkEnabled No | Out-Null

$postLink = (Get-GPInheritance -Target $HrOuDn).GpoLinks | Where-Object { $_.DisplayName -eq $GpoName }
$disabled = -not ([string]$postLink.Enabled -match "Yes|True")

[ordered]@{
    ticket_id = "GPO-01"
    title = "HR drive map GPO not applying"
    gpo = $GpoName
    target_ou = $HrOuDn
    generated = $disabled
    generated_at = (Get-Date).ToString("s")
    details = if ($disabled) { "GPO link is now disabled for HR OU." } else { "Could not disable GPO link." }
} | ConvertTo-Json -Depth 6

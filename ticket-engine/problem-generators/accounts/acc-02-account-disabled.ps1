param(
    [string]$UserSam = "noah.king"
)

$ErrorActionPreference = "Stop"
Import-Module ActiveDirectory -ErrorAction Stop

$user = Get-ADUser -Identity $UserSam -Properties Enabled,UserPrincipalName -ErrorAction SilentlyContinue
if (-not $user -and $UserSam -notlike "*@*") {
    $user = Get-ADUser -Filter "UserPrincipalName -eq '$UserSam@corp.lab'" -Properties Enabled,UserPrincipalName -ErrorAction SilentlyContinue
}
if (-not $user) {
    throw "User '$UserSam' not found."
}

$resolvedSam = $user.SamAccountName

if ($user.Enabled) {
    Disable-ADAccount -Identity $resolvedSam
}

$post = Get-ADUser -Identity $resolvedSam -Properties Enabled
$generated = -not [bool]$post.Enabled

[ordered]@{
    ticket_id = "ACC-02"
    title = "User account disabled"
    target_user = $resolvedSam
    generated = $generated
    generated_at = (Get-Date).ToString("s")
    details = if ($generated) { "User '$resolvedSam' is disabled." } else { "Could not disable user '$resolvedSam'." }
} | ConvertTo-Json -Depth 5

param(
    [string]$UserSam = "noah.king"
)

$ErrorActionPreference = "Stop"
Import-Module ActiveDirectory -ErrorAction Stop

$user = Get-ADUser -Identity $UserSam -Properties Enabled,LockedOut,UserPrincipalName -ErrorAction SilentlyContinue
if (-not $user -and $UserSam -notlike "*@*") {
    $user = Get-ADUser -Filter "UserPrincipalName -eq '$UserSam@corp.lab'" -Properties Enabled,LockedOut,UserPrincipalName -ErrorAction SilentlyContinue
}
if (-not $user) {
    throw "User '$UserSam' not found. Run AD seed script first."
}

$resolvedSam = $user.SamAccountName

if (-not $user.Enabled) {
    Enable-ADAccount -Identity $resolvedSam
}

if ($user.LockedOut) {
    Unlock-ADAccount -Identity $resolvedSam
}

$post = Get-ADUser -Identity $resolvedSam -Properties Enabled,LockedOut

[ordered]@{
    baseline = "Accounts"
    user = $resolvedSam
    enabled = [bool]$post.Enabled
    locked_out = [bool]$post.LockedOut
    ready = ([bool]$post.Enabled -and -not [bool]$post.LockedOut)
} | ConvertTo-Json -Depth 5

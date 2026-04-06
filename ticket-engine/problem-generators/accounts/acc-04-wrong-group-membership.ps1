param(
    [string]$UserSam = "noah.king",
    [string]$ExpectedGroup = "HR-Users",
    [string]$WrongGroup = "Finance-Users"
)

$ErrorActionPreference = "Stop"
Import-Module ActiveDirectory -ErrorAction Stop

$user = Get-ADUser -Identity $UserSam -Properties UserPrincipalName -ErrorAction SilentlyContinue
if (-not $user -and $UserSam -notlike "*@*") {
    $user = Get-ADUser -Filter "UserPrincipalName -eq '$UserSam@corp.lab'" -Properties UserPrincipalName -ErrorAction SilentlyContinue
}
if (-not $user) {
    throw "User '$UserSam' not found."
}

$resolvedSam = $user.SamAccountName

# Break access model: remove from expected group and add to wrong group.
Remove-ADGroupMember -Identity $ExpectedGroup -Members $resolvedSam -Confirm:$false -ErrorAction SilentlyContinue
Add-ADGroupMember -Identity $WrongGroup -Members $resolvedSam -ErrorAction SilentlyContinue

$memberOf = @((Get-ADPrincipalGroupMembership -Identity $resolvedSam | Select-Object -ExpandProperty Name))
$generated = (-not ($memberOf -contains $ExpectedGroup)) -and ($memberOf -contains $WrongGroup)

[ordered]@{
    ticket_id = "ACC-04"
    title = "User in wrong security group"
    target_user = $resolvedSam
    expected_group = $ExpectedGroup
    wrong_group = $WrongGroup
    generated = $generated
    generated_at = (Get-Date).ToString("s")
    details = if ($generated) {
        "$resolvedSam was removed from $ExpectedGroup and added to $WrongGroup."
    } else {
        "Group membership change did not reach expected broken state."
    }
} | ConvertTo-Json -Depth 6

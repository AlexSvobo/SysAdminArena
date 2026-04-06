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
    throw "User '$UserSam' not found. Run AD seed first."
}

$resolvedSam = $user.SamAccountName

$expected = Get-ADGroup -Identity $ExpectedGroup -ErrorAction SilentlyContinue
$wrong = Get-ADGroup -Identity $WrongGroup -ErrorAction SilentlyContinue
if (-not $expected) {
    throw "Expected group '$ExpectedGroup' was not found."
}
if (-not $wrong) {
    throw "Wrong group '$WrongGroup' was not found."
}

# Ensure expected membership exists.
Add-ADGroupMember -Identity $ExpectedGroup -Members $resolvedSam -ErrorAction SilentlyContinue

# Ensure wrong membership does not exist.
Remove-ADGroupMember -Identity $WrongGroup -Members $resolvedSam -Confirm:$false -ErrorAction SilentlyContinue

$memberOf = @((Get-ADPrincipalGroupMembership -Identity $resolvedSam | Select-Object -ExpandProperty Name))
$inExpected = $memberOf -contains $ExpectedGroup
$inWrong = $memberOf -contains $WrongGroup

[ordered]@{
    baseline = "Accounts"
    ticket = "ACC-04"
    user = $resolvedSam
    expected_group = $ExpectedGroup
    wrong_group = $WrongGroup
    in_expected = $inExpected
    in_wrong = $inWrong
    ready = ($inExpected -and -not $inWrong)
} | ConvertTo-Json -Depth 6

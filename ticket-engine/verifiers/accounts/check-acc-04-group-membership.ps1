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
    [ordered]@{
        passed = $false
        checks = @(
            @{ name = "UserExists"; passed = $false; details = "User '$UserSam' not found." }
        )
        hint = "Use a valid user account for this ticket."
    } | ConvertTo-Json -Depth 8
    exit 0
}

$resolvedSam = $user.SamAccountName

$memberOf = @((Get-ADPrincipalGroupMembership -Identity $resolvedSam | Select-Object -ExpandProperty Name))
$inExpected = $memberOf -contains $ExpectedGroup
$inWrong = $memberOf -contains $WrongGroup

$checks = @(
    @{ name = "InExpectedGroup"; passed = $inExpected; details = if ($inExpected) { "$resolvedSam is a member of $ExpectedGroup." } else { "$resolvedSam is missing from $ExpectedGroup." } },
    @{ name = "NotInWrongGroup"; passed = (-not $inWrong); details = if (-not $inWrong) { "$resolvedSam is not a member of $WrongGroup." } else { "$resolvedSam is incorrectly a member of $WrongGroup." } }
)

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Add user back to expected group and remove from wrong group."
    }
} | ConvertTo-Json -Depth 8

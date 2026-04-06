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
    [ordered]@{
        passed = $false
        checks = @(
            @{ name = "UserExists"; passed = $false; details = "User '$UserSam' not found." }
        )
        hint = "Create or select a valid user account for this ticket."
    } | ConvertTo-Json -Depth 8
    exit 0
}

$checks = @(
    @{ name = "UserExists"; passed = $true; details = "User '$($user.SamAccountName)' exists." },
    @{ name = "AccountEnabled"; passed = [bool]$user.Enabled; details = if ($user.Enabled) { "User account is enabled." } else { "User account is disabled." } }
)

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Enable the user account in Active Directory."
    }
} | ConvertTo-Json -Depth 8

param(
    [string]$UserSam = "noah.king"
)

Import-Module ActiveDirectory -ErrorAction Stop

$user = Get-ADUser -Identity $UserSam -Properties LockedOut,Enabled,LastLogonDate,UserPrincipalName -ErrorAction SilentlyContinue
if (-not $user -and $UserSam -notlike "*@*") {
    $user = Get-ADUser -Filter "UserPrincipalName -eq '$UserSam@corp.lab'" -Properties LockedOut,Enabled,LastLogonDate,UserPrincipalName -ErrorAction SilentlyContinue
}

if (-not $user) {
    [ordered]@{
        passed = $false
        checks = @(
            @{ name = "UserExists"; passed = $false; details = "User '$UserSam' not found." }
        )
        hint = "Create the user account or verify the username used in the ticket."
    } | ConvertTo-Json -Depth 6
    exit 0
}

$checks = @(
    @{ name = "AccountEnabled"; passed = [bool]$user.Enabled; details = if ($user.Enabled) { "Account is enabled." } else { "Account is disabled." } },
    @{ name = "NotLockedOut"; passed = -not [bool]$user.LockedOut; details = if (-not $user.LockedOut) { "Account is unlocked." } else { "Account is still locked out." } }
)

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) { "Ticket can be closed." } else { "Use Unlock-ADAccount and ensure the account remains enabled." }
} | ConvertTo-Json -Depth 6

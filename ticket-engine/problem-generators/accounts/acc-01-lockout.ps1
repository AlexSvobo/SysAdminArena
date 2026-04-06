param(
    [string]$UserSam = "noah.king"
)

Import-Module ActiveDirectory -ErrorAction Stop
Add-Type -AssemblyName System.DirectoryServices.AccountManagement

$user = Get-ADUser -Identity $UserSam -Properties Enabled,LockedOut,UserPrincipalName -ErrorAction SilentlyContinue
if (-not $user -and $UserSam -notlike "*@*") {
    $user = Get-ADUser -Filter "UserPrincipalName -eq '$UserSam@corp.lab'" -Properties Enabled,LockedOut,UserPrincipalName -ErrorAction SilentlyContinue
}
if (-not $user) {
    throw "User '$UserSam' was not found."
}

$resolvedSam = $user.SamAccountName

if (-not $user.Enabled) {
    throw "User '$UserSam' is disabled. Enable it before generating lockout tickets."
}

$policy = Get-ADDefaultDomainPasswordPolicy
if ($policy.LockoutThreshold -eq 0) {
    Set-ADDefaultDomainPasswordPolicy -Identity (Get-ADDomain).DistinguishedName -LockoutThreshold 5 -LockoutDuration (New-TimeSpan -Minutes 30) -LockoutObservationWindow (New-TimeSpan -Minutes 30)
    $policy = Get-ADDefaultDomainPasswordPolicy
}

$domainDns = (Get-ADDomain).DNSRoot
$attempts = [Math]::Max([int]$policy.LockoutThreshold + 1, 6)

for ($i = 1; $i -le $attempts; $i++) {
    try {
        $ctx = New-Object System.DirectoryServices.AccountManagement.PrincipalContext([System.DirectoryServices.AccountManagement.ContextType]::Domain, $domainDns)
        $null = $ctx.ValidateCredentials($resolvedSam, "WrongPassword!$i")
    } catch {
        # Intentionally ignored: bad logon attempts are expected.
    }
    Start-Sleep -Milliseconds 250
}

$locked = Search-ADAccount -LockedOut | Where-Object SamAccountName -eq $resolvedSam

$result = [ordered]@{
    ticket_id = "ACC-01"
    title = "User account locked out"
    target_user = $resolvedSam
    generated = [bool]$locked
    generated_at = (Get-Date).ToString("s")
    details = if ($locked) { "User account is now locked out." } else { "Lockout generation did not trigger. Verify lockout policy and retry." }
}

$result | ConvertTo-Json -Depth 5

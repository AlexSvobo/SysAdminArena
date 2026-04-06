param(
    [string]$UsersCsvPath = "C:\SysAdminArena\ad-config\users.csv"
)

Import-Module ActiveDirectory -ErrorAction Stop

$domain = Get-ADDomain
$domainDN = $domain.DistinguishedName
$usersRootOU = "OU=Users-Org,$domainDN"
$groupsOuDn = "OU=Groups,$domainDN"

function Ensure-OU {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $dn = "OU=$Name,$Path"
    if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'" -ErrorAction SilentlyContinue)) {
        New-ADOrganizationalUnit -Name $Name -Path $Path -ProtectedFromAccidentalDeletion $false | Out-Null
        Write-Host "Created OU: $dn" -ForegroundColor Green
    }
}

function Ensure-Group {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Description = ""
    )

    if (-not (Get-ADGroup -Filter "Name -eq '$Name'" -SearchBase $Path -ErrorAction SilentlyContinue)) {
        New-ADGroup -Name $Name -SamAccountName $Name -GroupScope Global -GroupCategory Security -Path $Path -Description $Description | Out-Null
        Write-Host "Created group: $Name" -ForegroundColor Green
    }
}

Ensure-OU -Name "Users-Org" -Path $domainDN
Ensure-OU -Name "Workstations" -Path $domainDN
Ensure-OU -Name "Servers" -Path $domainDN
Ensure-OU -Name "Groups" -Path $domainDN
Ensure-OU -Name "IT" -Path $usersRootOU
Ensure-OU -Name "HR" -Path $usersRootOU
Ensure-OU -Name "Finance" -Path $usersRootOU
Ensure-OU -Name "Marketing" -Path $usersRootOU
Ensure-OU -Name "Disabled Users" -Path $usersRootOU

Ensure-Group -Name "IT-Admins" -Path $groupsOuDn -Description "IT admins and helpdesk"
Ensure-Group -Name "HR-Users" -Path $groupsOuDn -Description "HR department users"
Ensure-Group -Name "Finance-Users" -Path $groupsOuDn -Description "Finance department users"
Ensure-Group -Name "Marketing-Users" -Path $groupsOuDn -Description "Marketing department users"
Ensure-Group -Name "FS-HR-Read" -Path $groupsOuDn -Description "Read access to HR shares"
Ensure-Group -Name "FS-HR-Write" -Path $groupsOuDn -Description "Write access to HR shares"

if (-not (Test-Path $UsersCsvPath)) {
    throw "Users CSV not found at $UsersCsvPath"
}

$users = Import-Csv -Path $UsersCsvPath
$created = 0
$existing = 0

foreach ($u in $users) {
    $targetOu = "OU=$($u.OU),$usersRootOU"
    $upn = if ([string]::IsNullOrWhiteSpace($u.UPN)) { "$($u.SamAccountName)@$($domain.DNSRoot)" } else { $u.UPN }

    $existingUser = Get-ADUser -Filter "SamAccountName -eq '$($u.SamAccountName)'" -ErrorAction SilentlyContinue
    if ($existingUser) {
        $existing++
        continue
    }

    $securePass = ConvertTo-SecureString $u.Password -AsPlainText -Force
    New-ADUser `
        -Name "$($u.GivenName) $($u.Surname)" `
        -GivenName $u.GivenName `
        -Surname $u.Surname `
        -DisplayName "$($u.GivenName) $($u.Surname)" `
        -SamAccountName $u.SamAccountName `
        -UserPrincipalName $upn `
        -Department $u.Department `
        -Title $u.Title `
        -EmailAddress $upn `
        -Path $targetOu `
        -AccountPassword $securePass `
        -Enabled $true `
        -ChangePasswordAtLogon $false

    foreach ($groupName in ($u.Groups -split ';')) {
        $g = $groupName.Trim()
        if (-not [string]::IsNullOrWhiteSpace($g)) {
            Add-ADGroupMember -Identity $g -Members $u.SamAccountName -ErrorAction SilentlyContinue
        }
    }

    $created++
}

foreach ($u in $users) {
    if (-not [string]::IsNullOrWhiteSpace($u.ManagerSam)) {
        $userObj = Get-ADUser -Identity $u.SamAccountName -ErrorAction SilentlyContinue
        $mgrObj = Get-ADUser -Identity $u.ManagerSam -ErrorAction SilentlyContinue
        if ($userObj -and $mgrObj) {
            Set-ADUser -Identity $userObj -Manager $mgrObj.DistinguishedName
        }
    }
}

if (-not (Get-DnsServerResourceRecord -ZoneName "corp.lab" -Name "dc01" -ErrorAction SilentlyContinue)) {
    Add-DnsServerResourceRecordA -ZoneName "corp.lab" -Name "dc01" -IPv4Address "192.168.100.10" -ErrorAction SilentlyContinue | Out-Null
}

Write-Host "AD setup complete." -ForegroundColor Cyan
Write-Host "Users created: $created" -ForegroundColor Green
Write-Host "Users already existing: $existing" -ForegroundColor Yellow

param(
    [string]$GpoName = "GPO-HR-DriveMap",
    [string]$HrOuDn = ""
)

$ErrorActionPreference = "Stop"
Import-Module ActiveDirectory -ErrorAction Stop
Import-Module GroupPolicy -ErrorAction Stop

function Normalize-RegString {
    param([object]$Value)
    if ($null -eq $Value) {
        return $null
    }
    return ([string]$Value).TrimEnd([char]0)
}

$domainDn = (Get-ADDomain).DistinguishedName
if ([string]::IsNullOrWhiteSpace($HrOuDn)) {
    $HrOuDn = "OU=HR,OU=Users-Org,$domainDn"
}

$hrOu = Get-ADOrganizationalUnit -Identity $HrOuDn -ErrorAction SilentlyContinue
if (-not $hrOu) {
    throw "HR OU not found at '$HrOuDn'. Run AD baseline first."
}

$gpo = Get-GPO -Name $GpoName -ErrorAction SilentlyContinue
if (-not $gpo) {
    $gpo = New-GPO -Name $GpoName -Comment "SysAdmin Arena GPO-01 baseline"
}

# Simulated drive-map policy values for verifier-driven ticketing.
Set-GPRegistryValue -Name $GpoName -Key "HKCU\Software\SysAdminArena" -ValueName "HRDriveLetter" -Type String -Value "H:" | Out-Null
Set-GPRegistryValue -Name $GpoName -Key "HKCU\Software\SysAdminArena" -ValueName "HRDriveUNC" -Type String -Value "\\MEMBERSRV01\HR" | Out-Null

$inheritance = Get-GPInheritance -Target $HrOuDn
$link = $inheritance.GpoLinks | Where-Object { $_.DisplayName -eq $GpoName }

if (-not $link) {
    New-GPLink -Name $GpoName -Target $HrOuDn -LinkEnabled Yes | Out-Null
} else {
    Set-GPLink -Name $GpoName -Target $HrOuDn -LinkEnabled Yes | Out-Null
}

$post = Get-GPInheritance -Target $HrOuDn
$postLink = $post.GpoLinks | Where-Object { $_.DisplayName -eq $GpoName }
$linkEnabled = [string]$postLink.Enabled -match "Yes|True"

$driveLetter = Get-GPRegistryValue -Name $GpoName -Key "HKCU\Software\SysAdminArena" -ValueName "HRDriveLetter" -ErrorAction SilentlyContinue
$driveUNC = Get-GPRegistryValue -Name $GpoName -Key "HKCU\Software\SysAdminArena" -ValueName "HRDriveUNC" -ErrorAction SilentlyContinue

$driveLetterValue = if ($driveLetter) { Normalize-RegString -Value $driveLetter.Value } else { $null }
$driveUNCValue = if ($driveUNC) { Normalize-RegString -Value $driveUNC.Value } else { $null }

[ordered]@{
    baseline = "GPO"
    gpo = $GpoName
    target_ou = $HrOuDn
    link_enabled = $linkEnabled
    drive_letter = $driveLetterValue
    drive_unc = $driveUNCValue
    ready = ($linkEnabled -and $driveLetterValue -eq "H:" -and $driveUNCValue -eq "\\MEMBERSRV01\HR")
} | ConvertTo-Json -Depth 6

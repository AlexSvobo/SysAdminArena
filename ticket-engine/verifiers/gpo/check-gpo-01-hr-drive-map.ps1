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

$checks = @()
$gpo = Get-GPO -Name $GpoName -ErrorAction SilentlyContinue

if (-not $gpo) {
    [ordered]@{
        passed = $false
        checks = @(
            @{ name = "GpoExists"; passed = $false; details = "GPO '$GpoName' does not exist." }
        )
        hint = "Run setup-gpo-baseline.ps1 to create baseline GPO."
    } | ConvertTo-Json -Depth 8
    exit 0
}

$checks += @{ name = "GpoExists"; passed = $true; details = "GPO '$GpoName' exists." }

$link = (Get-GPInheritance -Target $HrOuDn).GpoLinks | Where-Object { $_.DisplayName -eq $GpoName }
$linkExists = [bool]$link
$linkEnabled = $false
if ($linkExists) {
    $linkEnabled = [string]$link.Enabled -match "Yes|True"
}

$checks += @{ name = "LinkExists"; passed = $linkExists; details = if ($linkExists) { "GPO is linked to HR OU." } else { "GPO is not linked to HR OU." } }
$checks += @{ name = "LinkEnabled"; passed = $linkEnabled; details = if ($linkEnabled) { "GPO link is enabled." } else { "GPO link is disabled." } }

$driveLetter = Get-GPRegistryValue -Name $GpoName -Key "HKCU\Software\SysAdminArena" -ValueName "HRDriveLetter" -ErrorAction SilentlyContinue
$driveUNC = Get-GPRegistryValue -Name $GpoName -Key "HKCU\Software\SysAdminArena" -ValueName "HRDriveUNC" -ErrorAction SilentlyContinue

$driveLetterValue = if ($driveLetter) { Normalize-RegString -Value $driveLetter.Value } else { $null }
$driveUNCValue = if ($driveUNC) { Normalize-RegString -Value $driveUNC.Value } else { $null }

$letterOk = [bool]$driveLetter -and $driveLetterValue -eq "H:"
$uncOk = [bool]$driveUNC -and $driveUNCValue -eq "\\MEMBERSRV01\HR"

$checks += @{ name = "DriveLetterPolicy"; passed = $letterOk; details = if ($letterOk) { "Drive letter policy is H:." } else { "Drive letter policy is missing or incorrect." } }
$checks += @{ name = "DriveUncPolicy"; passed = $uncOk; details = if ($uncOk) { "Drive UNC policy points to \\MEMBERSRV01\HR." } else { "Drive UNC policy is missing or incorrect." } }

$allPassed = ($checks | Where-Object { -not $_.passed }).Count -eq 0

[ordered]@{
    passed = $allPassed
    checks = $checks
    hint = if ($allPassed) {
        "Ticket can be closed."
    } else {
        "Enable and link GPO-HR-DriveMap to HR OU, and set policy values for H: -> \\MEMBERSRV01\HR."
    }
} | ConvertTo-Json -Depth 8

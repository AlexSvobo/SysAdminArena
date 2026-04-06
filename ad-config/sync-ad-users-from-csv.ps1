param(
    [string]$UsersCsvPath = "C:\SysAdminArena\ad-config\users.csv",
    [switch]$Apply,
    [switch]$SkipSamRename,
    [switch]$SkipManagerSync
)

$ErrorActionPreference = "Stop"
Import-Module ActiveDirectory -ErrorAction Stop

if (-not (Test-Path $UsersCsvPath)) {
    throw "Users CSV not found at $UsersCsvPath"
}

$rows = Import-Csv -Path $UsersCsvPath

function Get-UserByCsvRow {
    param($Row)

    $upn = [string]$Row.UPN
    if (-not [string]::IsNullOrWhiteSpace($upn)) {
        $u = Get-ADUser -Filter "UserPrincipalName -eq '$upn'" -Properties SamAccountName,GivenName,Surname,DisplayName,EmailAddress,UserPrincipalName,DistinguishedName -ErrorAction SilentlyContinue
        if ($u) {
            return $u
        }
    }

    $sam = [string]$Row.SamAccountName
    if (-not [string]::IsNullOrWhiteSpace($sam)) {
        return Get-ADUser -Identity $sam -Properties SamAccountName,GivenName,Surname,DisplayName,EmailAddress,UserPrincipalName,DistinguishedName -ErrorAction SilentlyContinue
    }

    return $null
}

$actions = @()
$updates = @()
$errors = @()

foreach ($row in $rows) {
    $target = Get-UserByCsvRow -Row $row
    if (-not $target) {
        $errors += "User not found for CSV row SamAccountName='$($row.SamAccountName)' UPN='$($row.UPN)'"
        continue
    }

    $desiredSam = [string]$row.SamAccountName
    $desiredUpn = [string]$row.UPN
    $desiredDisplayName = ("{0} {1}" -f $row.GivenName, $row.Surname).Trim()

    $setParams = @{
        Identity = $target.DistinguishedName
    }

    $changeList = @()

    if ($target.GivenName -ne $row.GivenName) {
        $setParams.GivenName = $row.GivenName
        $changeList += "GivenName"
    }

    if ($target.Surname -ne $row.Surname) {
        $setParams.Surname = $row.Surname
        $changeList += "Surname"
    }

    if ($target.DisplayName -ne $desiredDisplayName) {
        $setParams.DisplayName = $desiredDisplayName
        $changeList += "DisplayName"
    }

    if (-not [string]::IsNullOrWhiteSpace($desiredUpn) -and $target.UserPrincipalName -ne $desiredUpn) {
        $setParams.UserPrincipalName = $desiredUpn
        $changeList += "UserPrincipalName"
    }

    if (-not [string]::IsNullOrWhiteSpace($desiredUpn) -and $target.EmailAddress -ne $desiredUpn) {
        $setParams.EmailAddress = $desiredUpn
        $changeList += "EmailAddress"
    }

    if (-not $SkipSamRename -and -not [string]::IsNullOrWhiteSpace($desiredSam) -and $target.SamAccountName -ne $desiredSam) {
        $samConflict = Get-ADUser -Filter "SamAccountName -eq '$desiredSam'" -ErrorAction SilentlyContinue
        if ($samConflict -and $samConflict.DistinguishedName -ne $target.DistinguishedName) {
            $errors += "Cannot rename $($target.SamAccountName) to $desiredSam because it already exists."
        } else {
            $setParams.SamAccountName = $desiredSam
            $changeList += "SamAccountName"
        }
    }

    if ($changeList.Count -gt 0) {
        $updates += [pscustomobject]@{
            currentSam = $target.SamAccountName
            desiredSam = $desiredSam
            upn = $desiredUpn
            changes = $changeList
        }

        if ($Apply) {
            try {
                Set-ADUser @setParams
                $actions += "Updated $($target.SamAccountName): $($changeList -join ', ')"
            } catch {
                $errors += "Failed updating $($target.SamAccountName): $($_.Exception.Message)"
            }
        }
    }
}

if ($Apply -and -not $SkipManagerSync) {
    foreach ($row in $rows) {
        if ([string]::IsNullOrWhiteSpace($row.ManagerSam)) {
            continue
        }

        $target = Get-UserByCsvRow -Row $row
        $manager = Get-ADUser -Identity $row.ManagerSam -ErrorAction SilentlyContinue

        if ($target -and $manager) {
            try {
                Set-ADUser -Identity $target.DistinguishedName -Manager $manager.DistinguishedName
            } catch {
                $errors += "Failed manager sync for $($target.SamAccountName): $($_.Exception.Message)"
            }
        } else {
            $errors += "Manager sync skipped for SamAccountName='$($row.SamAccountName)' ManagerSam='$($row.ManagerSam)'"
        }
    }
}

[pscustomobject]@{
    mode = if ($Apply) { "apply" } else { "preview" }
    proposedUpdates = $updates.Count
    updates = $updates
    actions = $actions
    errors = $errors
} | ConvertTo-Json -Depth 10

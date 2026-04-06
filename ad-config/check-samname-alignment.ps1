[CmdletBinding()]
param(
    [string]$UsersCsvPath = "C:\SysAdminArena\ad-config\users.csv"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $UsersCsvPath)) {
    throw "Users CSV not found: $UsersCsvPath"
}

$rows = Import-Csv -Path $UsersCsvPath
$results = @()

foreach ($row in $rows) {
    $given = ([string]$row.GivenName).Trim()
    $surname = ([string]$row.Surname).Trim()
    $sam = ([string]$row.SamAccountName).Trim().ToLowerInvariant()

    $expectedDot = ""
    $expectedInitial = ""

    if ($given.Length -gt 0 -and $surname.Length -gt 0) {
        $expectedDot = ("$given.$surname").ToLowerInvariant()
        $expectedInitial = (("{0}.{1}" -f $given.Substring(0,1), $surname)).ToLowerInvariant()
    }

    $aligned = ($sam -eq $expectedDot) -or ($sam -eq $expectedInitial)

    $results += [pscustomobject]@{
        SamAccountName = $row.SamAccountName
        GivenName = $row.GivenName
        Surname = $row.Surname
        ExpectedGivenSurname = $expectedDot
        ExpectedInitialSurname = $expectedInitial
        Aligned = [bool]$aligned
    }
}

$summary = [pscustomobject]@{
    total = $results.Count
    aligned = @($results | Where-Object { $_.Aligned }).Count
    notAligned = @($results | Where-Object { -not $_.Aligned }).Count
    mismatches = @($results | Where-Object { -not $_.Aligned })
}

$summary | ConvertTo-Json -Depth 6

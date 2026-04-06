param(
    [string]$ShareName = "HR",
    [string]$SharePath = "C:\Shares\HR",
    [string]$DomainNetBIOS = "CORP"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $SharePath)) {
    New-Item -Path $SharePath -ItemType Directory -Force | Out-Null
}

$share = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
if (-not $share) {
    New-SmbShare -Name $ShareName -Path $SharePath -Description "HR department share" -FullAccess "$DomainNetBIOS\IT-Admins" -ChangeAccess "$DomainNetBIOS\FS-HR-Write" -ReadAccess "$DomainNetBIOS\FS-HR-Read" | Out-Null
} else {
    Grant-SmbShareAccess -Name $ShareName -AccountName "$DomainNetBIOS\IT-Admins" -AccessRight Full -Force -ErrorAction SilentlyContinue | Out-Null
    Grant-SmbShareAccess -Name $ShareName -AccountName "$DomainNetBIOS\FS-HR-Write" -AccessRight Change -Force -ErrorAction SilentlyContinue | Out-Null
    Grant-SmbShareAccess -Name $ShareName -AccountName "$DomainNetBIOS\FS-HR-Read" -AccessRight Read -Force -ErrorAction SilentlyContinue | Out-Null
}

# Keep baseline NTFS permissions for HR groups.
icacls $SharePath /grant "${DomainNetBIOS}\IT-Admins:(OI)(CI)F" | Out-Null
icacls $SharePath /grant "${DomainNetBIOS}\FS-HR-Write:(OI)(CI)M" | Out-Null
icacls $SharePath /grant "${DomainNetBIOS}\FS-HR-Read:(OI)(CI)RX" | Out-Null

$post = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue

[ordered]@{
    baseline = "FileServices"
    ticket = "FS-03"
    share = $ShareName
    path = $SharePath
    share_exists = [bool]$post
    path_exists = (Test-Path $SharePath)
    ready = ([bool]$post -and (Test-Path $SharePath))
} | ConvertTo-Json -Depth 6

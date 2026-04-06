[CmdletBinding()]
param(
    [string]$DomainNetBIOS = "CORP",
    [string]$ShareRoot = "C:\Shares"
)

$ErrorActionPreference = "Stop"

function Ensure-Folder {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -Path $Path)) {
        New-Item -Path $Path -ItemType Directory -Force | Out-Null
    }
}

$hrPath = Join-Path $ShareRoot "HR"
$usersHomePath = Join-Path $ShareRoot "UsersHome"

Ensure-Folder -Path $ShareRoot
Ensure-Folder -Path $hrPath
Ensure-Folder -Path $usersHomePath

$hrShare = Get-SmbShare -Name "HR" -ErrorAction SilentlyContinue
if (-not $hrShare) {
    New-SmbShare -Name "HR" -Path $hrPath -Description "HR department share" -FullAccess "$DomainNetBIOS\IT-Admins" -ChangeAccess "$DomainNetBIOS\FS-HR-Write" -ReadAccess "$DomainNetBIOS\FS-HR-Read" | Out-Null
} else {
    Grant-SmbShareAccess -Name "HR" -AccountName "$DomainNetBIOS\IT-Admins" -AccessRight Full -Force -ErrorAction SilentlyContinue | Out-Null
    Grant-SmbShareAccess -Name "HR" -AccountName "$DomainNetBIOS\FS-HR-Write" -AccessRight Change -Force -ErrorAction SilentlyContinue | Out-Null
    Grant-SmbShareAccess -Name "HR" -AccountName "$DomainNetBIOS\FS-HR-Read" -AccessRight Read -Force -ErrorAction SilentlyContinue | Out-Null
}

$usersHomeShare = Get-SmbShare -Name "UsersHome" -ErrorAction SilentlyContinue
if (-not $usersHomeShare) {
    New-SmbShare -Name "UsersHome" -Path $usersHomePath -Description "Per-user home folders" -FullAccess "$DomainNetBIOS\IT-Admins" | Out-Null
} else {
    Grant-SmbShareAccess -Name "UsersHome" -AccountName "$DomainNetBIOS\IT-Admins" -AccessRight Full -Force -ErrorAction SilentlyContinue | Out-Null
}

# Keep inherited admin/system ACLs and add explicit business ACLs needed for tickets.
icacls $hrPath /grant "$DomainNetBIOS\IT-Admins:(OI)(CI)F" | Out-Null
icacls $hrPath /grant "$DomainNetBIOS\FS-HR-Write:(OI)(CI)M" | Out-Null
icacls $hrPath /grant "$DomainNetBIOS\FS-HR-Read:(OI)(CI)RX" | Out-Null

Write-Host "File services baseline configured." -ForegroundColor Green
Get-SmbShare -Name "HR","UsersHome" | Select-Object Name,Path,Description
Get-SmbShareAccess -Name "HR" | Select-Object Name,AccountName,AccessControlType,AccessRight

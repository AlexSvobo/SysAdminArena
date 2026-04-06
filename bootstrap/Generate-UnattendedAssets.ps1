[CmdletBinding()]
param(
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [string]$OutputPath = "C:\SysAdminArena\unattended",
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $ConfigPath)) {
    throw "Config file not found: $ConfigPath"
}

. $ConfigPath

$localAdminUser = if ($LinuxAdminUser) { [string]$LinuxAdminUser } else { "arenaadmin" }
$localAdminPass = if ($LocalAdminPass) { [string]$LocalAdminPass } else { "Arena@dm1n!" }

$tz = "UTC"

function Ensure-Dir {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path $Path)) {
        New-Item -Path $Path -ItemType Directory -Force | Out-Null
    }
}

function New-WindowsAutounattend {
    param(
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][string]$AdminUser,
        [Parameter(Mandatory = $true)][string]$AdminPass,
        [Parameter(Mandatory = $true)][string]$TimeZone,
        [Parameter(Mandatory = $true)][string]$FilePath
    )

    $xml = @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="windowsPE">
    <component name="Microsoft-Windows-International-Core-WinPE" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <SetupUILanguage>
        <UILanguage>en-US</UILanguage>
      </SetupUILanguage>
      <InputLocale>en-US</InputLocale>
      <SystemLocale>en-US</SystemLocale>
      <UILanguage>en-US</UILanguage>
      <UILanguageFallback>en-US</UILanguageFallback>
      <UserLocale>en-US</UserLocale>
    </component>
    <component name="Microsoft-Windows-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <DiskConfiguration>
        <Disk wcm:action="add">
          <DiskID>0</DiskID>
          <WillWipeDisk>true</WillWipeDisk>
          <CreatePartitions>
            <CreatePartition wcm:action="add">
              <Order>1</Order>
              <Type>Primary</Type>
              <Size>512</Size>
            </CreatePartition>
            <CreatePartition wcm:action="add">
              <Order>2</Order>
              <Type>Primary</Type>
              <Extend>true</Extend>
            </CreatePartition>
          </CreatePartitions>
          <ModifyPartitions>
            <ModifyPartition wcm:action="add">
              <Order>1</Order>
              <PartitionID>1</PartitionID>
              <Format>NTFS</Format>
              <Label>System</Label>
              <Letter>S</Letter>
            </ModifyPartition>
            <ModifyPartition wcm:action="add">
              <Order>2</Order>
              <PartitionID>2</PartitionID>
              <Format>NTFS</Format>
              <Label>Windows</Label>
              <Letter>C</Letter>
            </ModifyPartition>
          </ModifyPartitions>
        </Disk>
      </DiskConfiguration>
      <ImageInstall>
        <OSImage>
          <InstallTo>
            <DiskID>0</DiskID>
            <PartitionID>2</PartitionID>
          </InstallTo>
          <InstallToAvailablePartition>false</InstallToAvailablePartition>
        </OSImage>
      </ImageInstall>
      <UserData>
        <AcceptEula>true</AcceptEula>
      </UserData>
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Path>reg add HKLM\SYSTEM\Setup\LabConfig /f</Path>
        </RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add">
          <Order>2</Order>
          <Path>reg add HKLM\SYSTEM\Setup\LabConfig /v BypassTPMCheck /t REG_DWORD /d 1 /f</Path>
        </RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add">
          <Order>3</Order>
          <Path>reg add HKLM\SYSTEM\Setup\LabConfig /v BypassSecureBootCheck /t REG_DWORD /d 1 /f</Path>
        </RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add">
          <Order>4</Order>
          <Path>reg add HKLM\SYSTEM\Setup\LabConfig /v BypassRAMCheck /t REG_DWORD /d 1 /f</Path>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>
  <settings pass="specialize">
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <ComputerName>__COMPUTER_NAME__</ComputerName>
      <TimeZone>__TIMEZONE__</TimeZone>
    </component>
  </settings>
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-International-Core" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <InputLocale>en-US</InputLocale>
      <SystemLocale>en-US</SystemLocale>
      <UILanguage>en-US</UILanguage>
      <UserLocale>en-US</UserLocale>
    </component>
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <OOBE>
        <HideEULAPage>true</HideEULAPage>
        <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
        <NetworkLocation>Work</NetworkLocation>
        <ProtectYourPC>1</ProtectYourPC>
      </OOBE>
      <UserAccounts>
        <LocalAccounts>
          <LocalAccount wcm:action="add">
            <Name>__ADMIN_USER__</Name>
            <Group>Administrators</Group>
            <Password>
              <Value>__ADMIN_PASS__</Value>
              <PlainText>true</PlainText>
            </Password>
          </LocalAccount>
        </LocalAccounts>
      </UserAccounts>
      <AutoLogon>
        <Username>__ADMIN_USER__</Username>
        <Enabled>true</Enabled>
        <LogonCount>5</LogonCount>
        <Password>
          <Value>__ADMIN_PASS__</Value>
          <PlainText>true</PlainText>
        </Password>
      </AutoLogon>
      <FirstLogonCommands>
        <SynchronousCommand wcm:action="add">
          <Order>1</Order>
          <CommandLine>powershell -ExecutionPolicy Bypass -Command "Enable-PSRemoting -Force; Set-Item -Path WSMan:\localhost\Service\AllowUnencrypted -Value $true -Force; Set-NetFirewallRule -Name WINRM-HTTP-In-TCP -Enabled True"</CommandLine>
          <Description>Enable WinRM</Description>
        </SynchronousCommand>
      </FirstLogonCommands>
    </component>
  </settings>
</unattend>
"@

    $xml = $xml.Replace("__COMPUTER_NAME__", $ComputerName)
    $xml = $xml.Replace("__ADMIN_USER__", $AdminUser)
    $xml = $xml.Replace("__ADMIN_PASS__", $AdminPass)
    $xml = $xml.Replace("__TIMEZONE__", $TimeZone)

    Set-Content -Path $FilePath -Value $xml -NoNewline
}

$winDir = Join-Path $OutputPath "windows"
$ubuntuDir = Join-Path $OutputPath "ubuntu"

Ensure-Dir -Path $OutputPath
Ensure-Dir -Path $winDir
Ensure-Dir -Path $ubuntuDir

$dcUnattend = Join-Path $winDir "dc01-autounattend.xml"
$memberUnattend = Join-Path $winDir "membersrv01-autounattend.xml"
$clientUnattend = Join-Path $winDir "client01-autounattend.xml"

New-WindowsAutounattend -ComputerName "DC01" -AdminUser $localAdminUser -AdminPass $localAdminPass -TimeZone $tz -FilePath $dcUnattend
New-WindowsAutounattend -ComputerName "MEMBERSRV01" -AdminUser $localAdminUser -AdminPass $localAdminPass -TimeZone $tz -FilePath $memberUnattend
New-WindowsAutounattend -ComputerName "CLIENT01" -AdminUser $localAdminUser -AdminPass $localAdminPass -TimeZone $tz -FilePath $clientUnattend

$ubuntuUserData = Join-Path $ubuntuDir "user-data"
$ubuntuMetaData = Join-Path $ubuntuDir "meta-data"

$userData = @"
#cloud-config
hostname: SERVICES01
manage_etc_hosts: true
users:
  - default
  - name: $localAdminUser
    groups: [adm, sudo]
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: false
chpasswd:
  list: |
    ${localAdminUser}:$localAdminPass
  expire: false
ssh_pwauth: true
package_update: true
packages:
  - openssh-server
  - qemu-guest-agent
  - curl
runcmd:
  - systemctl enable ssh
  - systemctl restart ssh
"@

$metaData = @"
instance-id: services01
local-hostname: SERVICES01
"@

Set-Content -Path $ubuntuUserData -Value $userData -NoNewline
Set-Content -Path $ubuntuMetaData -Value $metaData -NoNewline

$result = [pscustomobject]@{
    outputPath = $OutputPath
    windows = @(
        $dcUnattend,
        $memberUnattend,
        $clientUnattend
    )
    ubuntu = @(
        $ubuntuUserData,
        $ubuntuMetaData
    )
    note = "Assets generated. Attach/use these as unattended media inputs as needed for your virtualization workflow."
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 8
} else {
    $result
}
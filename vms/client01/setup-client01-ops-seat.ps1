[CmdletBinding()]
param(
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [switch]$JoinDomain,
    [PSCredential]$DomainCredential,
    [switch]$SkipRSAT,
    [switch]$SkipTrustedHosts
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $ConfigPath)) {
    throw "Config not found: $ConfigPath"
}

. $ConfigPath

$domain = if ($LabDomain) { $LabDomain } else { "corp.lab" }
$dcIp = if ($IP_DC01) { $IP_DC01 } else { "192.168.100.10" }

$adapter = Get-NetAdapter | Where-Object { $_.Status -eq "Up" -and $_.HardwareInterface } | Sort-Object ifIndex | Select-Object -First 1
if ($null -eq $adapter) {
    throw "No active hardware network adapter found."
}

Set-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -ServerAddresses $dcIp

$computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem
$partOfDomain = [bool]$computerSystem.PartOfDomain
$restartRequired = $false

if (-not $partOfDomain -and $JoinDomain) {
    if ($null -eq $DomainCredential) {
        throw "-JoinDomain was set but -DomainCredential was not provided."
    }

    Add-Computer -DomainName $domain -Credential $DomainCredential -ErrorAction Stop
    $restartRequired = $true
}

$rsatInstalled = @()
$rsatAlreadyInstalled = @()
$rsatUnavailable = @()

if (-not $SkipRSAT) {
    $rsatCapabilities = @(
        "Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0",
        "Rsat.Dns.Tools~~~~0.0.1.0",
        "Rsat.GroupPolicy.Management.Tools~~~~0.0.1.0",
        "Rsat.FileServices.Tools~~~~0.0.1.0",
        "Rsat.DHCP.Tools~~~~0.0.1.0"
    )

    foreach ($cap in $rsatCapabilities) {
        $capObj = Get-WindowsCapability -Online -Name $cap -ErrorAction SilentlyContinue
        if ($null -eq $capObj) {
            $rsatUnavailable += $cap
            continue
        }

        if ($capObj.State -eq "Installed") {
            $rsatAlreadyInstalled += $cap
            continue
        }

        Add-WindowsCapability -Online -Name $cap -ErrorAction Stop | Out-Null
        $rsatInstalled += $cap
    }
}

Enable-PSRemoting -Force -SkipNetworkProfileCheck

$trustedHostsValue = ""
if (-not $SkipTrustedHosts) {
    $trustedHostsValue = "DC01,DC01.corp.lab,MEMBERSRV01,MEMBERSRV01.corp.lab,SERVICES01,SERVICES01.corp.lab"
    Set-Item -Path WSMan:\localhost\Client\TrustedHosts -Value $trustedHostsValue -Force
}

$testResults = @()
foreach ($target in @("DC01", "MEMBERSRV01", "SERVICES01")) {
    $ok = Test-Connection -ComputerName $target -Count 1 -Quiet -ErrorAction SilentlyContinue
    $testResults += [pscustomobject]@{
        target = $target
        ping = [bool]$ok
    }
}

$result = [pscustomobject]@{
    host = $env:COMPUTERNAME
    domain = $domain
    partOfDomain = [bool](Get-CimInstance -ClassName Win32_ComputerSystem).PartOfDomain
    joinDomainRequested = [bool]$JoinDomain
    restartRequired = $restartRequired
    dnsServer = $dcIp
    adapter = $adapter.Name
    rsatInstalled = $rsatInstalled
    rsatAlreadyInstalled = $rsatAlreadyInstalled
    rsatUnavailable = $rsatUnavailable
    trustedHosts = $trustedHostsValue
    connectivity = $testResults
}

$result | ConvertTo-Json -Depth 10

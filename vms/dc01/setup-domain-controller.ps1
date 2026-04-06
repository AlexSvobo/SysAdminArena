[CmdletBinding()]
param(
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [string]$DomainName = "",
    [string]$DomainNetBIOS = "",
    [string]$SafeModePassword = "",
    [string]$DcIp = "",
    [string]$GatewayIp = "192.168.100.1",
    [string]$DhcpStart = "",
    [string]$DhcpEnd = "",
    [switch]$SkipDhcpScope,
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

if (Test-Path $ConfigPath) {
    . $ConfigPath
}

if ([string]::IsNullOrWhiteSpace($DomainName)) {
    $DomainName = if ($LabDomain) { [string]$LabDomain } else { "corp.lab" }
}

if ([string]::IsNullOrWhiteSpace($DomainNetBIOS)) {
    $DomainNetBIOS = if ($LabNetBIOS) { [string]$LabNetBIOS } else { "CORP" }
}

if ([string]::IsNullOrWhiteSpace($DcIp)) {
    $DcIp = if ($IP_DC01) { [string]$IP_DC01 } else { "192.168.100.10" }
}

if ([string]::IsNullOrWhiteSpace($DhcpStart)) {
    $DhcpStart = if ($DHCP_Start) { [string]$DHCP_Start } else { "192.168.100.100" }
}

if ([string]::IsNullOrWhiteSpace($DhcpEnd)) {
    $DhcpEnd = if ($DHCP_End) { [string]$DHCP_End } else { "192.168.100.200" }
}

if ([string]::IsNullOrWhiteSpace($SafeModePassword)) {
    if ($SafeModePass) {
        $SafeModePassword = [string]$SafeModePass
    } else {
        throw "SafeModePassword is required. Set SafeModePass in config.ps1 or pass -SafeModePassword."
    }
}

function Add-Step {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][bool]$Success,
        [Parameter(Mandatory = $true)][string]$Details
    )

    $script:steps += [pscustomobject]@{
        name = $Name
        success = $Success
        details = $Details
    }
}

$steps = @()
$restartRequired = $false

# Network baseline for lab consistency.
$adapter = Get-NetAdapter -ErrorAction SilentlyContinue |
    Where-Object { $_.Status -eq "Up" -and $_.HardwareInterface } |
    Sort-Object ifIndex |
    Select-Object -First 1

if ($adapter) {
    Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -Dhcp Disabled -ErrorAction SilentlyContinue | Out-Null
    & netsh interface ipv4 set address name="$($adapter.Name)" source=static address=$DcIp mask=255.255.255.0 gateway=$GatewayIp gwmetric=25 | Out-Null
    & netsh interface ipv4 set dnsservers name="$($adapter.Name)" source=static address=127.0.0.1 register=primary | Out-Null

    Add-Step -Name "NetworkBaseline" -Success $true -Details "Adapter $($adapter.Name) set to $DcIp with loopback DNS."
} else {
    Add-Step -Name "NetworkBaseline" -Success $false -Details "No active hardware adapter found."
}

$features = @(
    "AD-Domain-Services",
    "DNS",
    "DHCP"
)

$featureResult = Install-WindowsFeature -Name $features -IncludeManagementTools
$installedNames = @($featureResult.FeatureResult | ForEach-Object { $_.Name })
Add-Step -Name "InstallRoles" -Success $true -Details "Roles ensured: $($installedNames -join ', ')."

$system = Get-CimInstance -ClassName Win32_ComputerSystem
$isDomainJoined = [bool]$system.PartOfDomain

if (-not $isDomainJoined) {
    $secureSafeMode = ConvertTo-SecureString $SafeModePassword -AsPlainText -Force

    Install-ADDSForest `
        -DomainName $DomainName `
        -DomainNetbiosName $DomainNetBIOS `
        -InstallDns `
        -SafeModeAdministratorPassword $secureSafeMode `
        -NoRebootOnCompletion `
        -Force

    $restartRequired = $true
    Add-Step -Name "DomainPromotion" -Success $true -Details "Forest installation invoked for $DomainName. Reboot required."
} else {
    Add-Step -Name "DomainPromotion" -Success $true -Details "Host is already domain joined. Promotion skipped."
}

if (-not $restartRequired) {
    try {
        Import-Module DhcpServer -ErrorAction Stop

        if (-not $SkipDhcpScope) {
            $scopeId = "192.168.100.0"
            $scope = Get-DhcpServerv4Scope -ScopeId $scopeId -ErrorAction SilentlyContinue
            if (-not $scope) {
                Add-DhcpServerv4Scope -Name "CorpLabScope" -StartRange $DhcpStart -EndRange $DhcpEnd -SubnetMask "255.255.255.0" | Out-Null
            }

            Set-DhcpServerv4Scope -ScopeId $scopeId -State Active
            Set-DhcpServerv4OptionValue -ScopeId $scopeId -DnsServer $DcIp -Router $GatewayIp -DnsDomain $DomainName
        }

        $fqdn = "$($env:COMPUTERNAME).$DomainName"
        Add-DhcpServerInDC -DnsName $fqdn -IPAddress $DcIp -ErrorAction SilentlyContinue | Out-Null

        Add-Step -Name "DhcpBaseline" -Success $true -Details "DHCP scope and options ensured."
    } catch {
        Add-Step -Name "DhcpBaseline" -Success $false -Details $_.Exception.Message
    }

    try {
        Restart-Service DNS -ErrorAction SilentlyContinue
        Restart-Service Netlogon -ErrorAction SilentlyContinue
        Restart-Service DHCPServer -ErrorAction SilentlyContinue
        Add-Step -Name "ServiceRestart" -Success $true -Details "DNS, Netlogon, DHCPServer restart attempted."
    } catch {
        Add-Step -Name "ServiceRestart" -Success $false -Details $_.Exception.Message
    }
}

$result = [pscustomobject]@{
    host = $env:COMPUTERNAME
    domainName = $DomainName
    domainNetBIOS = $DomainNetBIOS
    restartRequired = $restartRequired
    steps = $steps
    next = if ($restartRequired) {
        @(
            "Restart this VM.",
            "Rerun setup-domain-controller.ps1 once after reboot to complete DHCP baseline.",
            "Run ad-config/setup-ad.ps1 to seed users and groups."
        )
    } else {
        @(
            "Run ad-config/setup-ad.ps1 to seed users and groups if not already done.",
            "From CLIENT01 run Finalize-TicketReady.ps1 for bridge readiness checks."
        )
    }
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 12
} else {
    $result
}
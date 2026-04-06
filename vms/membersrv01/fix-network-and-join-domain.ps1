param(
    [string]$DomainName = "corp.lab",
    [string]$DomainControllerFqdn = "dc01.corp.lab",
    [string]$DcIp = "192.168.100.10",
    [string]$MemberIp = "192.168.100.20",
    [string]$GatewayIp = "192.168.100.1",
    [string]$OuPath = "OU=Servers,DC=corp,DC=lab",
    [switch]$JoinDomain
)

$ErrorActionPreference = "Stop"

function Write-Step {
    param([string]$Message)
    Write-Host "`n=== $Message ===" -ForegroundColor Cyan
}

function Test-DcConnectivity {
    param(
        [string]$ServerFqdn,
        [string]$ServerIp
    )

    $pingOk = $false
    $dnsOk = $false

    try {
        $pingOk = Test-Connection -ComputerName $ServerIp -Count 2 -Quiet
    } catch {
        $pingOk = $false
    }

    try {
        $null = Resolve-DnsName -Name $ServerFqdn -Server $ServerIp -ErrorAction Stop
        $dnsOk = $true
    } catch {
        $dnsOk = $false
    }

    [pscustomobject]@{
        PingOk = $pingOk
        DnsOk  = $dnsOk
    }
}

function Configure-Adapter {
    param(
        [Parameter(Mandatory = $true)][string]$Primary,
        [string]$Secondary
    )

    $primaryAdapter = Get-NetAdapter -Name $Primary -ErrorAction SilentlyContinue
    if (-not $primaryAdapter) {
        Write-Host "Adapter '$Primary' not found. Skipping." -ForegroundColor Yellow
        return $false
    }

    Write-Host "Testing adapter path with '$Primary' as host-only." -ForegroundColor Gray

    Enable-NetAdapter -Name $Primary -Confirm:$false -ErrorAction SilentlyContinue
    if ($Secondary) {
        Disable-NetAdapter -Name $Secondary -Confirm:$false -ErrorAction SilentlyContinue
    }

    Start-Sleep -Seconds 2

    $null = Set-NetIPInterface -InterfaceAlias $Primary -Dhcp Disabled -ErrorAction SilentlyContinue

    # Use netsh for idempotent static assignment across reruns.
    $null = & netsh interface ipv4 set address name="$Primary" source=static address=$MemberIp mask=255.255.255.0 gateway=$GatewayIp gwmetric=25
    $null = & netsh interface ipv4 set dnsservers name="$Primary" source=static address=$DcIp register=primary

    Start-Sleep -Seconds 2

    $result = Test-DcConnectivity -ServerFqdn $DomainControllerFqdn -ServerIp $DcIp
    Write-Host "Ping to ${DcIp}: $($result.PingOk)" -ForegroundColor Gray
    Write-Host "DNS lookup via ${DcIp}: $($result.DnsOk)" -ForegroundColor Gray

    return ($result.PingOk -and $result.DnsOk)
}

Write-Step "Enable both adapters to recover from disabled state"
Enable-NetAdapter -Name "Ethernet" -Confirm:$false -ErrorAction SilentlyContinue
Enable-NetAdapter -Name "Ethernet 2" -Confirm:$false -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3

Write-Step "Current adapter status"
Get-NetAdapter | Select-Object Name, Status, InterfaceDescription | Format-Table -AutoSize
Get-NetIPAddress -AddressFamily IPv4 | Select-Object InterfaceAlias, IPAddress, PrefixLength | Format-Table -AutoSize

# If target IP is already configured, test that adapter first.
$adapterWithTargetIp = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -eq $MemberIp } |
    Select-Object -First 1 -ExpandProperty InterfaceAlias

$ok = $false
if ($adapterWithTargetIp) {
    Write-Step "Target IP already present on $adapterWithTargetIp, testing this adapter first"
    $other = if ($adapterWithTargetIp -eq "Ethernet") { "Ethernet 2" } else { "Ethernet" }
    $ok = Configure-Adapter -Primary $adapterWithTargetIp -Secondary $other
}

Write-Step "Try Ethernet as host-only"
if (-not $ok) {
    $ok = Configure-Adapter -Primary "Ethernet" -Secondary "Ethernet 2"
}

if (-not $ok) {
    Write-Step "Ethernet path failed, trying Ethernet 2 as host-only"
    $ok = Configure-Adapter -Primary "Ethernet 2" -Secondary "Ethernet"
}

if (-not $ok) {
    Write-Step "Unable to reach domain controller from this VM"
    Write-Host "Run this on the host and share output:" -ForegroundColor Yellow
    Write-Host '& "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" showvminfo "MEMBERSRV01" ^| Select-String "NIC 1^|NIC 2^|Host-only"' -ForegroundColor Yellow
    exit 1
}

Write-Step "Final network validation"
Get-NetIPAddress -AddressFamily IPv4 | Select-Object InterfaceAlias,IPAddress,PrefixLength | Format-Table -AutoSize
Test-Connection $DcIp -Count 2
Resolve-DnsName $DomainControllerFqdn -Server $DcIp

if ($JoinDomain) {
    Write-Step "Join domain"
    Write-Host "You will be prompted for CORP\Administrator credentials." -ForegroundColor Gray
    Add-Computer -DomainName $DomainName -Credential "CORP\Administrator" -OUPath $OuPath -Restart
} else {
    Write-Step "Network fixed"
    Write-Host "To join domain, run:" -ForegroundColor Green
    Write-Host ".\fix-network-and-join-domain.ps1 -JoinDomain" -ForegroundColor Green
}

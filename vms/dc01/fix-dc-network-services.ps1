param(
    [string]$DcIp = "192.168.100.10",
    [string]$HostOnlyAdapter = ""
)

$ErrorActionPreference = "Stop"

Write-Host "=== DC network profile and service repair ===" -ForegroundColor Cyan

# Auto-detect adapter if not provided.
if ([string]::IsNullOrWhiteSpace($HostOnlyAdapter)) {
    $candidate = Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue |
        Where-Object {
            $_.InterfaceDescription -like "Intel(R) PRO/1000 MT Desktop Adapter*" -and
            $_.Status -ne "Not Present"
        } |
        Select-Object -First 1

    if (-not $candidate) {
        $candidate = Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue |
            Where-Object {
                $_.Status -ne "Not Present" -and
                $_.Name -notlike "*Loopback*"
            } |
            Select-Object -First 1
    }

    if (-not $candidate) {
        throw "No usable Intel PRO/1000 adapter found in guest. Run host script C:\SysAdminArena\vms\reset-vbox-nics.ps1 and rerun this script."
    }

    $HostOnlyAdapter = $candidate.Name
}

# Ensure adapter is up.
Enable-NetAdapter -Name $HostOnlyAdapter -Confirm:$false -ErrorAction SilentlyContinue

# Ensure static IP and DNS loopback (idempotent via netsh).
Set-NetIPInterface -InterfaceAlias $HostOnlyAdapter -Dhcp Disabled -ErrorAction SilentlyContinue | Out-Null
$null = & netsh interface ipv4 set address name="$HostOnlyAdapter" source=static address=$DcIp mask=255.255.255.0 gateway=192.168.100.1 gwmetric=25
$null = & netsh interface ipv4 set dnsservers name="$HostOnlyAdapter" source=static address=127.0.0.1 register=primary

# Force profile to Private for lab traffic if it is Public.
$profile = Get-NetConnectionProfile -InterfaceAlias $HostOnlyAdapter -ErrorAction SilentlyContinue
if ($profile -and $profile.NetworkCategory -eq "Public") {
    Set-NetConnectionProfile -InterfaceAlias $HostOnlyAdapter -NetworkCategory Private
}

# Open required ports for AD/DNS/DHCP in case profile/rules are restrictive.
$rules = @(
    @{Name="LAB-ICMPv4-In"; Proto="ICMPv4"; Port=""},
    @{Name="LAB-DNS-UDP-In"; Proto="UDP"; Port="53"},
    @{Name="LAB-DNS-TCP-In"; Proto="TCP"; Port="53"},
    @{Name="LAB-KERB-TCP-In"; Proto="TCP"; Port="88"},
    @{Name="LAB-KERB-UDP-In"; Proto="UDP"; Port="88"},
    @{Name="LAB-LDAP-TCP-In"; Proto="TCP"; Port="389"}
)

foreach ($r in $rules) {
    if (-not (Get-NetFirewallRule -DisplayName $r.Name -ErrorAction SilentlyContinue)) {
        if ($r.Proto -eq "ICMPv4") {
            New-NetFirewallRule -DisplayName $r.Name -Direction Inbound -Action Allow -Protocol ICMPv4 | Out-Null
        } else {
            New-NetFirewallRule -DisplayName $r.Name -Direction Inbound -Action Allow -Protocol $r.Proto -LocalPort $r.Port | Out-Null
        }
    }
}

Restart-Service DNS -ErrorAction SilentlyContinue
Restart-Service Netlogon -ErrorAction SilentlyContinue
Restart-Service DHCPServer -ErrorAction SilentlyContinue

Write-Host "=== Validation (on DC) ===" -ForegroundColor Cyan
Get-NetAdapter -IncludeHidden | Select-Object Name,Status,InterfaceDescription | Format-Table -AutoSize
Get-NetIPAddress -AddressFamily IPv4 | Select-Object InterfaceAlias,IPAddress,PrefixLength,AddressState | Format-Table -AutoSize
Get-NetConnectionProfile | Select-Object InterfaceAlias,NetworkCategory,IPv4Connectivity | Format-Table -AutoSize
Get-Service DNS,Netlogon,DHCPServer | Select-Object Name,Status,StartType | Format-Table -AutoSize

Write-Host "DC repair complete." -ForegroundColor Green

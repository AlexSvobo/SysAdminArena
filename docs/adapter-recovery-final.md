# Final Adapter Recovery (No Guesswork)

Run these exact commands in each VM.

## A) DC01 (inside DC, elevated PowerShell)

```powershell
pnputil /scan-devices
Get-NetAdapter -IncludeHidden | Select Name,Status,InterfaceDescription

$if = (Get-NetAdapter -IncludeHidden |
	Where-Object { $_.Status -eq "Up" -and $_.InterfaceDescription -notlike "*Kernel Debug*" } |
	Select-Object -First 1 -ExpandProperty Name)

if (-not $if) {
	Write-Host "No usable adapter found. Run the diagnostics block at the end of this file." -ForegroundColor Red
	break
}

netsh interface ipv4 set address name="$if" static 192.168.100.10 255.255.255.0 192.168.100.1 25
netsh interface ipv4 set dnsservers name="$if" static 127.0.0.1 primary

Restart-Service DNS
Restart-Service Netlogon
Restart-Service DHCPServer

ipconfig /all
```

## B) MEMBERSRV01 (inside MEMBERSRV01, elevated PowerShell)

```powershell
pnputil /scan-devices
Get-NetAdapter -IncludeHidden | Select Name,Status,InterfaceDescription

$if = (Get-NetAdapter -IncludeHidden |
	Where-Object { $_.Status -eq "Up" -and $_.InterfaceDescription -notlike "*Kernel Debug*" } |
	Select-Object -First 1 -ExpandProperty Name)

if (-not $if) {
	Write-Host "No usable adapter found. Run the diagnostics block at the end of this file." -ForegroundColor Red
	break
}

netsh interface ipv4 set address name="$if" static 192.168.100.20 255.255.255.0 192.168.100.1 25
netsh interface ipv4 set dnsservers name="$if" static 192.168.100.10 primary

ping 192.168.100.10
Resolve-DnsName dc01.corp.lab -Server 192.168.100.10
```

## C) Join domain (run on MEMBERSRV01 after B succeeds)

```powershell
Add-Computer -DomainName corp.lab -Credential CORP\Administrator -OUPath "OU=Servers,DC=corp,DC=lab" -Restart
```

## D) If still no Intel adapter after reboot

In Device Manager:
1. Action > Scan for hardware changes
2. Network adapters > uninstall any ghost VirtualBox/Intel adapter (check "Delete driver" only if offered and known duplicate)
3. Action > Scan for hardware changes again

Then rerun section A or B.

## E) Diagnostics block (if section A or B says no usable adapter)

Run this and share output from each VM:

```powershell
Get-NetAdapter -IncludeHidden | Select Name,Status,InterfaceDescription
Get-PnpDevice -Class Net | Select Status,FriendlyName,InstanceId
ipconfig /all
```

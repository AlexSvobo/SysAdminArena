# Network Recovery Runbook (DC01 + MEMBERSRV01)

Use this file directly in the editor while you run commands inside each VM.

## 1) DC01 commands (run in elevated PowerShell inside DC01)

```powershell
Get-NetAdapter -IncludeHidden | Select-Object Name,Status,InterfaceDescription
$if = (Get-NetAdapter | Where-Object Status -eq "Up" | Select-Object -First 1 -ExpandProperty Name)
if (-not $if) { pnputil /scan-devices; Restart-Computer }

netsh interface ipv4 set address name="$if" source=static address=192.168.100.10 mask=255.255.255.0 gateway=192.168.100.1
netsh interface ipv4 set dnsservers name="$if" source=static address=127.0.0.1 register=primary

Restart-Service DNS
Restart-Service Netlogon
Restart-Service DHCPServer

ipconfig /all
```

## 2) MEMBERSRV01 commands (run in elevated PowerShell inside MEMBERSRV01)

```powershell
Get-NetAdapter -IncludeHidden | Select-Object Name,Status,InterfaceDescription
$if = (Get-NetAdapter | Where-Object Status -eq "Up" | Select-Object -First 1 -ExpandProperty Name)
if (-not $if) { pnputil /scan-devices; Restart-Computer }

netsh interface ipv4 set address name="$if" source=static address=192.168.100.20 mask=255.255.255.0 gateway=192.168.100.1
netsh interface ipv4 set dnsservers name="$if" source=static address=192.168.100.10 register=primary

ping 192.168.100.10
Resolve-DnsName dc01.corp.lab -Server 192.168.100.10
```

## 3) Domain join command (run on MEMBERSRV01 after tests pass)

```powershell
Add-Computer -DomainName corp.lab -Credential CORP\Administrator -OUPath "OU=Servers,DC=corp,DC=lab" -Restart
```

## 4) If anything fails, collect only this output and share

```powershell
Get-NetAdapter -IncludeHidden | Select-Object Name,Status,InterfaceDescription
ipconfig /all
```

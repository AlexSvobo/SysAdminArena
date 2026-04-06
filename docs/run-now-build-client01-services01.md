# Run Now: Build CLIENT01 + SERVICES01 (Realistic Mode)

This runbook uses your existing ISOs:
- Windows 11 ISO for CLIENT01
- Ubuntu Server ISO for SERVICES01

## Target roles

- CLIENT01: IT technician workstation (player seat)
- SERVICES01: Ubuntu host for osTicket

## Quick start command (host)

Run this once on the host to create both VMs with ISO attachments and the correct NIC pattern:

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\setup-client01-services01-vms.ps1 -StartVMs
```

If your host-only adapter name is not auto-detected correctly, pass it explicitly:

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\setup-client01-services01-vms.ps1 -HostOnlyAdapterName "VirtualBox Host-Only Ethernet Adapter #2" -StartVMs
```

## 1) Create CLIENT01 VM (host machine)

Use VirtualBox UI or equivalent VBoxManage steps:

- Name: CLIENT01
- OS type: Windows 11 (64-bit)
- vCPU: 2
- RAM: 6 GB
- Disk: 80 GB (VDI)
- NIC1: Host-only network (same lab network as DC01/MEMBERSRV01)
- NIC2: NAT (optional, for updates)
- Mount ISO: C:\SysAdminArena\isos\Windows11.iso

Install Windows 11 normally.

## 2) Create SERVICES01 VM (host machine)

- Name: SERVICES01
- OS type: Ubuntu (64-bit)
- vCPU: 2
- RAM: 4 GB
- Disk: 60 GB (VDI)
- NIC1: Host-only network
- NIC2: NAT (recommended for apt updates)
- Mount ISO: C:\SysAdminArena\isos\Ubuntu2204.iso

Install Ubuntu Server.

## 3) Configure SERVICES01 network (inside Ubuntu)

Set static lab IP on the host-only NIC:
- IP: 192.168.100.60/24
- DNS: 192.168.100.10

Keep NAT NIC on DHCP for internet package installs.

Validate:

```bash
ping -c 2 192.168.100.10
ping -c 2 192.168.100.20
```

## 4) Configure CLIENT01 as operator seat (inside CLIENT01)

Run elevated PowerShell:

```powershell
$cred = Get-Credential -UserName CORP\Administrator
Set-Location C:\SysAdminArena\vms\client01
.\setup-client01-ops-seat.ps1 -JoinDomain -DomainCredential $cred
```

If `restartRequired` is true, restart CLIENT01.

## 5) Install osTicket on SERVICES01

Use your preferred deployment method (package install or container). Required outcome:
- osTicket web UI reachable from CLIENT01 at:
  - http://192.168.100.60/osticket

Required bridge endpoint:
- API endpoint at:
  - http://192.168.100.60/osticket/api/tickets.json

Detailed command sequence is documented in:
- C:\SysAdminArena\docs\run-now-services01-ubuntu-osticket.md

## 6) Set bridge API key in config

On host or CLIENT01, edit config:
- C:\SysAdminArena\config.ps1

Set:

```powershell
$OsTicketAPIKey = "<your-osTicket-api-key>"
```

## 7) Validate operator path from CLIENT01

From CLIENT01 PowerShell:

```powershell
Test-NetConnection DC01 -Port 5985
Test-NetConnection MEMBERSRV01 -Port 5985
Test-NetConnection 192.168.100.60 -Port 80
```

All should be reachable before queue automation.

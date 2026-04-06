# Stage C: File Services + FS-01 Ticket

You already joined MEMBERSRV01 to the domain. Run these from files so nothing scrolls away.

## 1) Baseline file shares on MEMBERSRV01

Run on MEMBERSRV01 elevated PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-fileservices.ps1
```

## 2) Generate FS-01 issue (break HR read access)

Run on MEMBERSRV01 elevated PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\fileservices\fs-01-hr-share-access-broken.ps1
```

## 3) Verify FS-01 status

Run on MEMBERSRV01 elevated PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-01-hr-share-access.ps1
```

## 4) Manual fix (simulate ticket resolution)

Run on MEMBERSRV01 elevated PowerShell:

```powershell
Grant-SmbShareAccess -Name "HR" -AccountName "CORP\FS-HR-Read" -AccessRight Read -Force
icacls C:\Shares\HR /grant "CORP\FS-HR-Read:(OI)(CI)RX"
```

Then run verifier again:

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-01-hr-share-access.ps1
```

## 5) Quick proof checks

```powershell
Get-SmbShare -Name HR,UsersHome
Get-SmbShareAccess -Name HR
```

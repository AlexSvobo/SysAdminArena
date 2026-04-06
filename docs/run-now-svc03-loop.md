# Run Now: SVC-03 Full Ticket Loop

Run on MEMBERSRV01 elevated PowerShell.

## 1) Generate the issue (stop spooler)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-services-baseline.ps1 -ServiceName Spooler
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\services\svc-01-member-service-stopped.ps1 -ServiceName Spooler
```

Expected: generator returns `"ticket_id": "SVC-01"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-01-member-service.ps1 -ServiceName Spooler
```

## 3) Command-line fix (ticket resolution)

```powershell
Set-Service -Name Spooler -StartupType Automatic
Start-Service -Name Spooler
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-01-member-service.ps1 -ServiceName Spooler
```

## GUI fix steps (from CLIENT01)

1. Open Services (`services.msc`).
2. Action -> Connect to another computer -> `MEMBERSRV01`.
3. Find `Print Spooler`.
4. Set Startup type to Automatic.
5. Start the service if stopped, apply, and rerun the verifier.

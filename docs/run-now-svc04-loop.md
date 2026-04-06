# Run Now: SVC-04 Full Ticket Loop

Run on DC01 elevated PowerShell.

## 1) Generate the issue (stop DNS service)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-svc02-baseline.ps1 -ServiceName DNS
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\services\svc-02-dns-service-stopped.ps1 -ServiceName DNS
```

Expected: generator returns `"ticket_id": "SVC-02"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-02-dns-service.ps1 -ServiceName DNS
```

## 3) Command-line fix (ticket resolution)

```powershell
Set-Service -Name DNS -StartupType Automatic
Start-Service -Name DNS
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-02-dns-service.ps1 -ServiceName DNS
```

## GUI fix steps (from CLIENT01)

1. Open Services (`services.msc`).
2. Action -> Connect to another computer -> `DC01`.
3. Find `DNS Server`.
4. Set Startup type to Automatic.
5. Start the service if stopped, apply, and rerun the verifier.

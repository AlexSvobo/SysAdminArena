# Run Now: SVC-01 Full Ticket Loop

Run on MEMBERSRV01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-svc01-loop.ps1 -AutoFix

Expected behavior:
1. Baseline ensures Spooler service is running and set to Automatic.
2. Generator stops Spooler.
3. Verifier fails.
4. Auto-fix starts Spooler and sets Automatic startup.
5. Verifier passes.

GUI solution steps (from CLIENT01):
1. Open Services (services.msc).
2. Use Action -> Connect to another computer and connect to MEMBERSRV01.
3. Find Print Spooler.
4. Open Properties and set Startup type to Automatic.
5. Click Start if service is stopped.
6. Apply and re-run the verifier.

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-services-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\services\svc-01-member-service-stopped.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-01-member-service.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-services-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-01-member-service.ps1

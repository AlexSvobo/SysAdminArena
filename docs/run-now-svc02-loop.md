# Run Now: SVC-02 Full Ticket Loop

Run on DC01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-svc02-loop.ps1 -AutoFix

Expected behavior:
1. Baseline ensures DNS service is running and Automatic, with local resolver sanity.
2. Generator stops DNS service.
3. Verifier fails.
4. Auto-fix restores service state.
5. Verifier passes.

GUI solution steps (from CLIENT01):
1. Open Services (services.msc).
2. Use Action -> Connect to another computer and connect to DC01.
3. Find DNS Server service.
4. Open Properties and set Startup type to Automatic.
5. Click Start if service is stopped.
6. Apply and re-run the verifier.

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-svc02-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\services\svc-02-dns-service-stopped.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-02-dns-service.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-svc02-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\services\check-svc-02-dns-service.ps1

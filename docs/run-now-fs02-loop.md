# Run Now: FS-02 Full Ticket Loop

Run on MEMBERSRV01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-fs02-loop.ps1 -AutoFix

Expected behavior:
1. Baseline removes explicit Finance-Users access from HR share.
2. Generator grants over-privileged access to Finance-Users.
3. Verifier fails.
4. Auto-fix removes excessive rights again.
5. Verifier passes.

GUI solution steps (from CLIENT01 using Computer Management):
1. Open Computer Management and connect to MEMBERSRV01.
2. Go to Shared Folders -> Shares -> HR -> Properties -> Share Permissions.
3. Remove CORP\Finance-Users Full or Change rights.
4. Open C:\Shares\HR -> Properties -> Security on MEMBERSRV01.
5. Remove or reduce CORP\Finance-Users so it does not have Modify or Full Control.
6. Apply and re-run the verifier.

If verifier reports "Share 'HR' is missing":

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-fileservices.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-fs02-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-02-finance-overprivileged.ps1

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-fs02-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\fileservices\fs-02-finance-overprivileged.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-02-finance-overprivileged.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-fs02-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-02-finance-overprivileged.ps1

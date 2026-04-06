# Run Now: FS-03 Full Ticket Loop

Run on MEMBERSRV01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-fs03-loop.ps1 -AutoFix

Expected behavior:
1. Baseline ensures HR share exists at C:\Shares\HR.
2. Generator removes the HR share.
3. Verifier fails.
4. Auto-fix recreates the share baseline.
5. Verifier passes.

GUI solution steps (from CLIENT01 using Computer Management):
1. On MEMBERSRV01, ensure folder C:\Shares\HR exists.
2. Open Computer Management -> Shared Folders -> Shares.
3. Create share HR pointing to C:\Shares\HR.
4. Set share permissions: CORP\IT-Admins Full, CORP\FS-HR-Write Change, CORP\FS-HR-Read Read.
5. Set NTFS permissions on C:\Shares\HR to match HR baseline access.
6. Re-run the verifier.

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-fs03-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\fileservices\fs-03-share-missing.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-03-share-exists.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-fs03-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-03-share-exists.ps1

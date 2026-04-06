# Run Now: ACC-04 Full Ticket Loop

Run on DC01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-acc04-loop.ps1 -UserSam noah.king -AutoFix

Expected behavior:
1. Baseline ensures user is in HR-Users and not in Finance-Users.
2. Generator removes user from HR-Users and adds user to Finance-Users.
3. Verifier fails.
4. Auto-fix restores correct group membership.
5. Verifier passes.

GUI solution steps (from CLIENT01 with RSAT):
1. Open Active Directory Users and Computers.
2. Open user properties for the affected account (example: noah.king).
3. Go to Member Of.
4. Remove Finance-Users if present.
5. Add HR-Users and confirm it appears in the membership list.
6. Apply changes and re-run the verifier.

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-acc04-baseline.ps1 -UserSam noah.king
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-04-wrong-group-membership.ps1 -UserSam noah.king
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-04-group-membership.ps1 -UserSam noah.king
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-acc04-baseline.ps1 -UserSam noah.king
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-04-group-membership.ps1 -UserSam noah.king

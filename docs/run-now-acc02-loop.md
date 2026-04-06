# Run Now: ACC-02 Full Ticket Loop

Run on DC01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-acc02-loop.ps1 -UserSam noah.king -AutoFix

Expected behavior:
1. Baseline ensures user exists and is enabled.
2. Generator disables the user.
3. Verifier fails on AccountEnabled.
4. Auto-fix re-enables account.
5. Verifier passes.

GUI solution steps (from CLIENT01 with RSAT):
1. Open Active Directory Users and Computers.
2. Browse to the user account (example: noah.king).
3. Right-click user -> Properties -> Account tab.
4. Clear Account is disabled, then Apply.
5. If the account is locked, use Unlock account in the same dialog.
6. Click OK and re-run the verifier.

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-accounts-baseline.ps1 -UserSam noah.king
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-02-account-disabled.ps1 -UserSam noah.king
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-02-account-enabled.ps1 -UserSam noah.king
Enable-ADAccount -Identity noah.king
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-02-account-enabled.ps1 -UserSam noah.king

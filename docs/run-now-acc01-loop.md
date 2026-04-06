# Run Now: ACC-01 Full Ticket Loop

Run on DC01 elevated PowerShell.

## 1) Generate the issue (lock out user)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-accounts-baseline.ps1 -UserSam casey.diaz
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-01-lockout.ps1 -UserSam casey.diaz
```

Expected: generator returns JSON with `"ticket_id": "ACC-01"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-01-lockout.ps1 -UserSam casey.diaz
```

Expected: `"passed": false` and `NotLockedOut` fails.

## 3) Command-line fix (ticket resolution)

```powershell
Unlock-ADAccount -Identity casey.diaz
Enable-ADAccount -Identity casey.diaz
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-01-lockout.ps1 -UserSam casey.diaz
```

Expected: `"passed": true`.

## GUI fix steps (from CLIENT01 with RSAT)

1. Open Active Directory Users and Computers.
2. Find user `casey.diaz`.
3. Right-click user -> Properties -> Account.
4. If shown, check Unlock account.
5. Ensure Account is disabled is not checked.
6. Click Apply, then rerun the verifier.

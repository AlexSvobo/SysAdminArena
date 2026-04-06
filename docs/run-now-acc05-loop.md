# Run Now: ACC-05 Full Ticket Loop

Run on DC01 elevated PowerShell.

## 1) Generate the issue (lock out user)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-accounts-baseline.ps1 -UserSam dakota.gray
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-01-lockout.ps1 -UserSam dakota.gray
```

Expected: generator returns `"ticket_id": "ACC-01"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-01-lockout.ps1 -UserSam dakota.gray
```

## 3) Command-line fix (ticket resolution)

```powershell
Unlock-ADAccount -Identity dakota.gray
Enable-ADAccount -Identity dakota.gray
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-01-lockout.ps1 -UserSam dakota.gray
```

## GUI fix steps (from CLIENT01 with RSAT)

1. Open Active Directory Users and Computers.
2. Open user `dakota.gray`.
3. On Account tab, unlock the account if prompted.
4. Ensure Account is disabled is not checked.
5. Apply changes and rerun the verifier.

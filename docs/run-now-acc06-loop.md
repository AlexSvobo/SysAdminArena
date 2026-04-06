# Run Now: ACC-06 Full Ticket Loop

Run on DC01 elevated PowerShell.

## 1) Generate the issue (disable user)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-accounts-baseline.ps1 -UserSam skyler.fox
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-02-account-disabled.ps1 -UserSam skyler.fox
```

Expected: generator returns `"ticket_id": "ACC-02"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-02-account-enabled.ps1 -UserSam skyler.fox
```

## 3) Command-line fix (ticket resolution)

```powershell
Enable-ADAccount -Identity skyler.fox
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-02-account-enabled.ps1 -UserSam skyler.fox
```

## GUI fix steps (from CLIENT01 with RSAT)

1. Open Active Directory Users and Computers.
2. Find user `skyler.fox` and open Properties.
3. On Account tab, clear Account is disabled.
4. Apply and rerun the verifier.

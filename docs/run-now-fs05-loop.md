# Run Now: FS-05 Full Ticket Loop

Run on MEMBERSRV01 elevated PowerShell.

## 1) Generate the issue (over-permission marketing on HR share)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-fs02-baseline.ps1 -ShareName HR -Path C:\Shares\HR -FinanceGroup "CORP\Marketing-Users"
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\fileservices\fs-02-finance-overprivileged.ps1 -ShareName HR -Path C:\Shares\HR -FinanceGroup "CORP\Marketing-Users"
```

Expected: generator returns `"ticket_id": "FS-02"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-02-finance-overprivileged.ps1 -ShareName HR -Path C:\Shares\HR -FinanceGroup "CORP\Marketing-Users"
```

## 3) Command-line fix (ticket resolution)

```powershell
Revoke-SmbShareAccess -Name HR -AccountName "CORP\Marketing-Users" -Force
icacls C:\Shares\HR /remove:g "CORP\Marketing-Users"
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-02-finance-overprivileged.ps1 -ShareName HR -Path C:\Shares\HR -FinanceGroup "CORP\Marketing-Users"
```

## GUI fix steps (from CLIENT01)

1. Open Computer Management and connect to `MEMBERSRV01`.
2. Under Shared Folders -> Shares -> `HR`, open Share Permissions.
3. Remove `CORP\Marketing-Users` from share permissions.
4. In `C:\Shares\HR` Security tab, remove `CORP\Marketing-Users` explicit permissions.
5. Apply and rerun the verifier.

# Run Now: FS-04 Full Ticket Loop

Run on MEMBERSRV01 elevated PowerShell.

## 1) Generate the issue (remove write path)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\membersrv01\setup-fileservices.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\fileservices\fs-01-hr-share-access-broken.ps1 -ShareName HR -TargetAccount "CORP\FS-HR-Write"
```

Expected: generator returns `"ticket_id": "FS-01"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-01-hr-share-access.ps1 -ShareName HR -ExpectedReadAccount "CORP\FS-HR-Read" -ExpectedWriteAccount "CORP\FS-HR-Write"
```

## 3) Command-line fix (ticket resolution)

```powershell
Grant-SmbShareAccess -Name HR -AccountName "CORP\FS-HR-Write" -AccessRight Change -Force
icacls C:\Shares\HR /grant "CORP\FS-HR-Write:(OI)(CI)M"
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-01-hr-share-access.ps1 -ShareName HR -ExpectedReadAccount "CORP\FS-HR-Read" -ExpectedWriteAccount "CORP\FS-HR-Write"
```

## GUI fix steps (from CLIENT01)

1. Open Computer Management and connect to `MEMBERSRV01`.
2. Go to Shared Folders -> Shares -> `HR` -> Properties -> Share Permissions.
3. Ensure `CORP\FS-HR-Write` has Change.
4. On `C:\Shares\HR` Security tab, ensure `CORP\FS-HR-Write` has Modify.
5. Apply and rerun the verifier.

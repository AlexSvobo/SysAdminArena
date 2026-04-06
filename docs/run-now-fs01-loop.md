# Run Now: FS-01 Full Ticket Loop

Your baseline is good. Now run the actual break/fix loop so the ticket flow is proven.

## 1) Generate the issue (break HR read access)

Run on MEMBERSRV01 elevated PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\fileservices\fs-01-hr-share-access-broken.ps1
```

Expected: JSON with `"ticket_id": "FS-01"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-01-hr-share-access.ps1
```

Expected: `"passed": false` and a check showing `ShareReadGroupPresent` as false.

## 3) Apply manual fix (simulate ticket resolution)

```powershell
Grant-SmbShareAccess -Name "HR" -AccountName "CORP\FS-HR-Read" -AccessRight Read -Force
icacls C:\Shares\HR /grant "CORP\FS-HR-Read:(OI)(CI)RX"
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\fileservices\check-fs-01-hr-share-access.ps1
```

Expected: `"passed": true`.

## 5) Optional one-command runner

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-fs01-loop.ps1 -AutoFix
```

## GUI solution steps (from CLIENT01 using Computer Management)

1. Open Computer Management and connect to MEMBERSRV01.
2. Go to Shared Folders -> Shares, right-click HR -> Properties.
3. In Share Permissions, ensure CORP\FS-HR-Read has Read.
4. On MEMBERSRV01 file system, open C:\Shares\HR -> Properties -> Security.
5. Ensure CORP\FS-HR-Read has Read and execute, List folder contents, and Read.
6. Apply changes and re-run the verifier.

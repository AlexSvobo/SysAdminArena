# Run Now: GPO-02 Full Ticket Loop

Run on DC01 elevated PowerShell.

## 1) Generate the issue (disable HR GPO link)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-gpo-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\gpo\gpo-01-hr-drive-map-link-disabled.ps1
```

Expected: generator returns `"ticket_id": "GPO-01"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\gpo\check-gpo-01-hr-drive-map.ps1
```

## 3) Command-line fix (ticket resolution)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-gpo-baseline.ps1
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\gpo\check-gpo-01-hr-drive-map.ps1
```

## GUI fix steps (from CLIENT01 with RSAT)

1. Open Group Policy Management and connect to `corp.lab`.
2. Go to `Users-Org` -> `HR` OU.
3. Ensure `GPO-HR-DriveMap` is linked and Link Enabled is checked.
4. Edit `GPO-HR-DriveMap` and confirm registry values under `HKCU\Software\SysAdminArena`:
5. `HRDriveLetter` = `H:` and `HRDriveUNC` = `\\MEMBERSRV01\HR`.
6. Apply and rerun the verifier.

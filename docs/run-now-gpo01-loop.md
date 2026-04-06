# Run Now: GPO-01 Full Ticket Loop

Run on DC01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-gpo01-loop.ps1 -AutoFix

Expected behavior:
1. Baseline creates or repairs GPO-HR-DriveMap and links it to HR OU.
2. Generator disables the link.
3. Verifier fails on LinkEnabled.
4. Auto-fix restores link and policy values.
5. Verifier passes.

GUI solution steps (from CLIENT01 with RSAT, detailed):
1. Open Group Policy Management from CLIENT01.
2. Expand Forest: corp.lab -> Domains -> corp.lab.
3. Confirm the OU path exists: Users-Org -> HR.
4. Click the HR OU, then review the Linked Group Policy Objects pane.
5. Find GPO-HR-DriveMap in the linked list.
6. If the GPO is not linked, right-click HR OU -> Link an Existing GPO -> choose GPO-HR-DriveMap.
7. If it is linked but disabled, right-click the GPO link under HR OU and ensure Link Enabled is checked.
8. Right-click GPO-HR-DriveMap -> Edit.
9. In the editor, go to User Configuration -> Preferences -> Windows Settings -> Registry.
10. Ensure two registry preference items exist under key HKCU\Software\SysAdminArena:
	- Value name HRDriveLetter, type REG_SZ, value H:
	- Value name HRDriveUNC, type REG_SZ, value \\MEMBERSRV01\HR
11. If either item is missing or incorrect, create or edit the item so the value exactly matches the above.
12. Close the editor, return to Group Policy Management, and refresh the HR OU view.
13. Re-run verifier:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\gpo\check-gpo-01-hr-drive-map.ps1

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-gpo-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\gpo\gpo-01-hr-drive-map-link-disabled.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\gpo\check-gpo-01-hr-drive-map.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-gpo-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\gpo\check-gpo-01-hr-drive-map.ps1

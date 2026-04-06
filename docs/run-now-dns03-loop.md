# Run Now: DNS-03 Full Ticket Loop

Run on DC01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-dns03-loop.ps1 -AutoFix

Expected behavior:
1. Baseline ensures reverse zone exists with PTR records for .10 and .20.
2. Generator removes reverse zone.
3. Verifier fails.
4. Auto-fix recreates reverse zone and PTR records.
5. Verifier passes.

GUI solution steps (from CLIENT01 with RSAT):
1. Open DNS Manager.
2. Expand Reverse Lookup Zones.
3. If 100.168.192.in-addr.arpa is missing, create a new primary reverse zone for network ID 192.168.100.
4. In that reverse zone, create PTR for 10 -> dc01.corp.lab.
5. Create PTR for 20 -> membersrv01.corp.lab.
6. Refresh DNS and re-run the verifier.

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dns03-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\dns\dns-03-reverse-zone-missing.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dns-03-reverse-zone.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dns03-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dns-03-reverse-zone.ps1

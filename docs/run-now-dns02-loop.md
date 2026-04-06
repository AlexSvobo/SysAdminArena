# Run Now: DNS-02 Full Ticket Loop

Run on DC01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-dns02-loop.ps1 -AutoFix

Expected behavior:
1. Baseline sets DNS forwarders to 1.1.1.1 and 8.8.8.8.
2. Generator replaces forwarder list with a wrong value.
3. Verifier fails.
4. Auto-fix restores correct forwarders.
5. Verifier passes.

GUI solution steps (from CLIENT01 with RSAT):
1. Open DNS Manager.
2. Right-click the DNS server node (DC01) -> Properties.
3. Open the Forwarders tab.
4. Remove incorrect forwarder IPs.
5. Add 1.1.1.1 and 8.8.8.8.
6. Apply changes and re-run the verifier.

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dns02-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\dns\dns-02-forwarder-broken.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dns-02-forwarder.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dns02-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dns-02-forwarder.ps1

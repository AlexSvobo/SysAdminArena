# Run Now: DHCP-02 Full Ticket Loop

Run on DC01 elevated PowerShell.

One command:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-dhcp02-loop.ps1 -AutoFix

Expected behavior:
1. Baseline ensures scope is active and DNS option 006 is 192.168.100.10.
2. Generator sets DNS option 006 to a wrong value (127.0.0.1).
3. Verifier fails.
4. Auto-fix restores baseline.
5. Verifier passes.

GUI solution steps (from CLIENT01 with RSAT):
1. Open DHCP.
2. Expand IPv4 -> Scope [192.168.100.0].
3. Open Scope Options and edit option 006 DNS Servers.
4. Remove wrong entries such as 127.0.0.1.
5. Add 192.168.100.10 and keep it as the scope DNS value.
6. Apply and re-run the verifier.

Manual per-step commands (optional):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dhcp-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\dns\dhcp-02-wrong-dns-option.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dhcp-02-dns-option.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dhcp-baseline.ps1
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dhcp-02-dns-option.ps1

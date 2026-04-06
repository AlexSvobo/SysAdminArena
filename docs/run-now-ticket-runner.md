# Run Now: Central Ticket Runner

Use one script to list and run validated loops.

## 1) List available tickets (run on any host)

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-ticket.ps1 -List

## 2) Run a specific ticket by ID

Example on DC01:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-ticket.ps1 -TicketId DNS-02 -AutoFix

Example on MEMBERSRV01:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-ticket.ps1 -TicketId FS-03 -AutoFix

## 3) Run a random ticket for this host

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-ticket.ps1 -Random -AutoFix

## 4) Run a random ticket in a category

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-ticket.ps1 -Random -Category dns -AutoFix

Notes:
- The runner enforces host targeting by default (DC01 vs MEMBERSRV01).
- Use -ForceHost only if you intentionally want to bypass host checks.
- Ticket catalog file: C:\SysAdminArena\ticket-engine\ticket-catalog.json

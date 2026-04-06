# Run Now: Scenario Packs

Use scenario packs to run a curated ticket sequence from one command.

## 1) List available scenarios

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-scenario.ps1 -List

## 2) Run beginner scenario for current host

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-scenario.ps1 -Scenario beginner -AutoFix

## 3) Run intermediate scenario without auto-fix

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-scenario.ps1 -Scenario intermediate

## 4) Run advanced scenario shuffled and limited

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\scenarios\run-scenario.ps1 -Scenario advanced -Shuffle -Limit 3 -AutoFix

Notes:
- Scenario runner filters tickets by current host automatically.
- DC/DC01 and MEMBERSRV/MEMBERSRV01 aliases are handled automatically.
- Scenario files are in C:\SysAdminArena\scenarios\*.json.

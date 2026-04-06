# Run Now: Realistic Ops Mode (CLIENT01 First)

This is the default operating model for the simulation.

## Where the player works

- osTicket UI: open from CLIENT01 browser
- Ticket actions: performed in osTicket from CLIENT01
- Remediation work: performed from CLIENT01 against server hosts

Host machine usage is limited to VM power/snapshots/recovery.

## Which account to use on CLIENT01

1. Initial validation/setup: sign in as CORP\\Administrator.
2. Day-to-day operations: sign in as CORP\\sysadmin01 (seeded IT operator account).
3. Break-glass only: local CLIENT01 admin account when domain login is unavailable.

Notes:
- Seeded operator identities are defined in C:\SysAdminArena\ad-config\users.csv.
- If operator accounts are missing, rerun C:\SysAdminArena\ad-config\setup-ad.ps1 on DC01.
- For active lab safety, avoid renaming existing `SamAccountName` values mid-run. The bridge templates now prefer identity-aligned users to keep ticket names realistic without disruptive account migrations.
- Non-destructive alignment report:
	`powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ad-config\check-samname-alignment.ps1`
- Full normalization workflow:
	`C:\SysAdminArena\docs\run-now-identity-normalization.md`

## How the player gets into machines

Use these methods from CLIENT01 in this order:

1. RSAT tools for directory and policy tasks
- Active Directory Users and Computers
- DNS Manager
- Group Policy Management
- DHCP

2. PowerShell remoting for service/file changes

```powershell
Enter-PSSession -ComputerName DC01 -Credential (Get-Credential -UserName CORP\Administrator)
Enter-PSSession -ComputerName MEMBERSRV01 -Credential (Get-Credential -UserName CORP\Administrator)
```

3. RDP fallback (when GUI/server-local tools are needed)

One-time RDP enablement from CLIENT01:

`$cred = Get-Credential -UserName CORP\Administrator`
`Set-Location C:\SysAdminArena\vms`
`.\enable-rdp-for-ops.ps1 -ComputerName "DC","MEMBERSRV01" -Credential $cred`

Important:
- Run the script directly in the same PowerShell session where `$cred` was created.
- Do not pass a plain password string to `-Credential`.
- Avoid `powershell -File ... -Credential $cred` because native process argument passing turns `$cred` into text.

```powershell
mstsc /v:DC01
mstsc /v:MEMBERSRV01
```

## Bridge and queue commands (run on CLIENT01)

Open elevated PowerShell on CLIENT01:

1. Check bridge state

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeState.ps1 -Action summary
```

2. Refill queue to 3 active tickets

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeQueueRefill.ps1 -TargetActive 3
```

3. Poll verifiers after attempting fixes

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeVerifierPoll.ps1
```

This poll command now also refills queue depth to the configured target by default.
Use `-NoRefillQueue` if you want verify-only behavior for a run.

### Hands-off mode (recommended)

Start the bridge worker once in a dedicated CLIENT01 PowerShell window:

`powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Start-BridgeWorker.ps1 -IntervalSeconds 60`

With worker mode running, the player only works tickets in osTicket and performs technical fixes.
Queue verify/refill cycles happen automatically every interval.

### Ticket variety controls

The bridge now uses a larger template catalog plus anti-repeat controls:

- `BridgeTemplateCooldownMinutes` in `C:\SysAdminArena\config.ps1`
- `BridgeMaxSameCategoryActive` in `C:\SysAdminArena\config.ps1`

Defaults are set to reduce repetitive loops and keep category variety in the active queue.

4. Pending-close tickets can be auto-finalized on poll when explicitly enabled.

5. Optional fallback: mark manually closed tickets in bridge state

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeState.ps1 -Action mark-all-pending-closed
```

Config note:
- `BridgeAutoFinalizePending` in `C:\SysAdminArena\config.ps1` controls this behavior.
- `BridgeStopOnOsTicketCreateError` in `C:\SysAdminArena\config.ps1` stops refill after first create failure to prevent hidden drift.
- `BridgeRecoverOnOsTicketCreateError` in `C:\SysAdminArena\config.ps1` runs per-template baseline recovery after a create failure.

Recommended for realistic manual-close operations:
- Keep `BridgeAutoFinalizePending = $false` so bridge state does not auto-close tickets before osTicket closure.

If queue appears to overfill:
- Stop all worker windows on CLIENT01.
- Run one diagnostic poll without refill:
	`powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeVerifierPoll.ps1 -NoRefillQueue`
- Check state summary:
	`powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeState.ps1 -Action summary`
- Restart worker only once after state looks correct.

If osTicket still has old simulation tickets while bridge state is empty:
- Treat those as orphaned UI artifacts from an earlier state file.
- Bulk-close them in osTicket (Open queue -> select simulation tickets by subject prefix like [ACC-], [DNS-], [FS-], [GPO-], [SVC-] -> Close).
- Then run one refill to target depth and continue normal worker operation.

If someone closes a ticket in osTicket but the issue is still unresolved:
- The bridge verifier still tracks the bridge ticket state and will continue to report verify-failed until the technical issue is fixed.
- Closing in osTicket alone does not force bridge verification to pass.

Incorrect close handling policy:
- Bridge state close should only happen from resolved-pending-close.
- `Invoke-BridgeState.ps1 -Action mark-closed` now blocks closing open tickets unless `-Force` is explicitly provided.
- Use `-Force` only for break-glass cleanup and verify remediation immediately after.

Hint system (escalating hints):
- Request a hint for the oldest open ticket:
	`powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeHint.ps1`
- Request a hint for a specific bridge ticket:
	`powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeHint.ps1 -BridgeId BRG-YYYYMMDDHHMMSS-123`
- Hint levels escalate per ticket:
	1. Verifier hint summary.
	2. Specific failing check details.
	3. Runbook path with GUI solution flow.

osTicket UI-only automation mode (single worker):
- Keep one `Start-BridgeWorker.ps1` process running on CLIENT01.
- Operator stays in osTicket for close actions and hint requests.
- Enable event sync by setting in `C:\SysAdminArena\config.ps1`:
	- `BridgeOsTicketAutomationEnabled = $true`
	- `OsTicketAutomationUrl = "http://<services01>/bridge/v1"`
	- `OsTicketAutomationToken = "<token>"` (or env var `OSTICKET_AUTOMATION_TOKEN`)
- Worker then runs `Invoke-BridgeOsTicketSync.ps1` each cycle to process:
	- `ticket_closed` events (validate, close if fixed, reopen/follow-up if unresolved)
	- `thread_command` events (for hint command replies)

Plugin endpoint contract:
- Implement plugin endpoints described in `C:\SysAdminArena\docs\phase2-osticket-plugin-endpoint-contract.md`.
- Deploy endpoint implementation on SERVICES01.
- Reference endpoint package (event queue + action tracking) is available at `C:\SysAdminArena\ticket-engine\osticket-automation-endpoint\`.
- Reference endpoint defaults to log-only action mode; enable SQL mode only when ready for direct reopen/reply execution.
- Native plugin skeleton (event publisher) is available at `C:\SysAdminArena\ticket-engine\osticket-plugin-bridge-automation\`.

## Ticket-to-fix mapping (MVP)

- ACC-02: fix on DC01 (AD account enable)
- DNS-01: fix on DC01 (DNS A record)
- FS-01: fix on MEMBERSRV01 (share/ACL)

## Important mode rules

- Do not run day-to-day queue operations from the host machine.
- If a server becomes inaccessible, use VirtualBox console only as break-glass.
- Keep exactly 3 active tickets in queue for steady workflow realism.

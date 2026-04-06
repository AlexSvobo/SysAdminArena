# Phase 2: osTicket Operations Model

## Goal
Make osTicket the player-facing interface while keeping the validated PowerShell generator/verifier engine as the backend.

## Realistic operator mode (approved)

- Player workstation: CLIENT01 (Windows 11, domain-joined).
- Ticket platform: SERVICES01 (Ubuntu Server running osTicket).
- Host machine role: only VM lifecycle operations (start/stop/snapshots/recovery), not day-to-day ticket operations.
- Fix workflow: player reads/updates tickets in osTicket from CLIENT01, then remediates on DC01/MEMBERSRV01 using RSAT, PowerShell remoting, or RDP.

## Core design decisions

1. Player experience is osTicket-first.
- Player triages and resolves in osTicket only.
- Tickets are auto-generated from backend faults.

2. Queue model is fixed-depth.
- Keep exactly 3 active tickets in queue.
- When one resolves successfully, generate one replacement.
- Never generate duplicate ticket IDs at the same time.
- Apply per-ticket cooldown to avoid repetition.

3. Hint model is on-demand only.
- No automatic hints.
- Player explicitly requests hint via ticket reply command.
- Use staged hints (low -> medium -> high specificity).

4. Scoring is correctness-focused, not gamified points.
- Primary outcome: pass/fail correctness.
- Secondary telemetry: time to resolve, hints used, reopen count.
- Store run logs for reporting and improvement.

5. Manager feedback is simulated in-platform first.
- "Manager" responses posted as osTicket replies/internal notes.
- Optional future enhancement: local email simulation transport.

## System architecture

1. Queue Manager (new, on SERVICES01)
- Maintains active ticket count at 3.
- Chooses next ticket from catalog with cooldown and host rules.

2. Ticket Bridge (new, on SERVICES01)
- Creates osTicket tickets using API.
- Stores ticket metadata (ticket ID, backend scripts, host).

3. Verifier Poller (new, on SERVICES01)
- Polls active tickets at interval.
- Runs verifier script remotely or via host-specific dispatcher.
- Closes/updates osTicket ticket when verification passes.

4. Hint Handler (new, on SERVICES01)
- Watches ticket thread for hint command.
- Posts next-stage hint and records hint count.

5. Audit Logger (new, on SERVICES01)
- Writes JSON logs per ticket lifecycle event.
- Produces summary report files.

6. Operator Seat (CLIENT01)
- Runs bridge/queue commands in realistic mode.
- Hosts RSAT management tools for AD/DNS/GPO/DHCP tasks.
- Uses remoting into server hosts for file/services tasks.

## Operational defaults

- Queue depth: 3
- Verifier poll interval: 60 seconds
- Hint command: /hint
- Cooldown for same ticket ID: 20 minutes
- Max same-category tickets active: 2
- Replace ticket delay after close: 15 seconds

## Rollout plan

## Increment 1 (MVP bridge)
- osTicket create/close integration for a small subset:
  - ACC-02, DNS-01, FS-01
- Persistent ticket state file
- Manual queue refill command

## Increment 2 (live queue)
- Enforce 3-ticket active queue continuously
- Weighted random selection + cooldown
- Automated verifier polling and closure

## Increment 3 (hint + reporting)
- /hint command parsing and staged hint replies
- Per-ticket telemetry logs and session report

## Increment 4 (realism expansion)
- CLIENT01/CLIENT02 symptom-driven templates
- Department/user persona wording
- Time-of-day/burst incident patterns

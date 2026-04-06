# Bridge Automation Endpoint (Reference)

This is a lightweight reference endpoint for bridge worker osTicket sync.

It implements the contract in:
- C:/SysAdminArena/docs/phase2-osticket-plugin-endpoint-contract.md

Status:
- Event ingestion and polling are implemented.
- Action endpoints run in either:
  - log-only mode (default), or
  - SQL mode (optional) for direct osTicket reopen/reply execution.
- Native plugin integration is still recommended for cleaner event hooks and long-term safety.

## Routes

Base prefix expected by worker:
- /bridge/v1

Implemented endpoints:
- GET /bridge/v1/health
- GET /bridge/v1/events?since=<cursor>&limit=<n>
- POST /bridge/v1/events/ingest
- POST /bridge/v1/actions/reopen-or-followup
- POST /bridge/v1/actions/reply

## Authentication

Optional bearer token auth.

Set environment variable:
- BRIDGE_AUTOMATION_TOKEN

Then client must send header:
- Authorization: Bearer <token>

If BRIDGE_AUTOMATION_TOKEN is empty, auth is not enforced.

## Storage

SQLite database path:
- BRIDGE_ENDPOINT_DB

Default if unset:
- ./data/bridge-endpoint.sqlite

Tables:
- bridge_events
- bridge_actions

## Action Mode

Default:
- `BRIDGE_ACTION_SQL_MODE` unset or `0`
- `POST /actions/*` calls are queued/logged in `bridge_actions` only.

SQL mode (optional):
- `BRIDGE_ACTION_SQL_MODE=1`
- `POST /actions/reopen-or-followup` attempts to reopen the target ticket by `ticketRef`.
- `POST /actions/reply` attempts to post a reply into the ticket thread.

Required env vars for SQL mode:
- `BRIDGE_OST_DB_HOST` (default `127.0.0.1`)
- `BRIDGE_OST_DB_PORT` (default `3306`)
- `BRIDGE_OST_DB_USER` (required)
- `BRIDGE_OST_DB_PASS`
- `BRIDGE_OST_DB_NAME` (required)
- `BRIDGE_OST_DB_PREFIX` (default `ost_`)

Notes:
- SQL mode requires PHP `mysqli` extension.
- Action requests are recorded in `bridge_actions` with status `queued`, then updated to `completed` or `failed`.
- Duplicate `eventId` for completed actions is handled idempotently and returns the previous result.

## Quick Local Test (PowerShell)

1. Start PHP built-in server in this folder:

php -S 0.0.0.0:8087 index.php

2. Ingest a sample close event:

curl -X POST http://127.0.0.1:8087/bridge/v1/events/ingest \
  -H "Content-Type: application/json" \
  -d "{\"id\":\"evt-1\",\"type\":\"ticket_closed\",\"ticketRef\":\"123456\",\"bridgeId\":\"BRG-20260401120000-123\"}"

3. Poll events:

curl "http://127.0.0.1:8087/bridge/v1/events?since=&limit=50"

4. Queue a reply action:

curl -X POST http://127.0.0.1:8087/bridge/v1/actions/reply \
  -H "Content-Type: application/json" \
  -d "{\"eventId\":\"evt-1\",\"ticketRef\":\"123456\",\"bridgeId\":\"BRG-20260401120000-123\",\"message\":\"Level 1 hint\"}"

5. Optional: enable SQL mode before starting server:

set BRIDGE_ACTION_SQL_MODE=1
set BRIDGE_OST_DB_HOST=127.0.0.1
set BRIDGE_OST_DB_PORT=3306
set BRIDGE_OST_DB_USER=osticket_user
set BRIDGE_OST_DB_PASS=osticket_pass
set BRIDGE_OST_DB_NAME=osticket
set BRIDGE_OST_DB_PREFIX=ost_

## Worker Integration

Enable in config.ps1:
- BridgeOsTicketAutomationEnabled = $true
- OsTicketAutomationUrl = "http://<services01>/bridge/v1"
- OsTicketAutomationToken = "<token>"

Worker script:
- C:/SysAdminArena/ticket-engine/bridge/Start-BridgeWorker.ps1

Sync script:
- C:/SysAdminArena/ticket-engine/bridge/Invoke-BridgeOsTicketSync.ps1

## Next Upgrade Path

To achieve true osTicket UI behavior:
1. Build native osTicket plugin hook to emit events on ticket close and thread command.
2. Keep endpoint contract stable so worker code remains unchanged.
3. Prefer native in-process action hooks over direct SQL mode for production-like deployments.

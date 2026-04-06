# Phase 2: osTicket Plugin Endpoint Contract

This file defines the endpoint contract for osTicket plugin integration with the bridge worker.

Status:
- Bridge worker support is implemented and optional.
- Reference endpoint implementation exists in this repository.
- Endpoint action routes support both log-only mode and optional SQL action mode.

Reference implementation included:
- `C:\SysAdminArena\ticket-engine\osticket-automation-endpoint\index.php`
- Supports all contract routes with event queue + action tracking.
- Action endpoints can execute reopen/reply directly when SQL mode is enabled.
- Default remains log-only mode unless SQL mode is explicitly enabled.
- Native plugin skeleton for event publishing:
  - `C:\SysAdminArena\ticket-engine\osticket-plugin-bridge-automation\plugin.php`
  - `C:\SysAdminArena\ticket-engine\osticket-plugin-bridge-automation\bridge-automation.php`
- Validate and adjust plugin signal bindings on SERVICES01 if osTicket build uses different signal names.

## Goal

Keep the operator fully inside osTicket while `Start-BridgeWorker.ps1` handles:
- close validation against real infrastructure,
- auto-reopen or follow-up if unresolved,
- `/hint` command replies in ticket threads.

## Auth

Use bearer token auth for all endpoints.

Request header:
- `Authorization: Bearer <token>`

Optional header used by worker:
- `X-Bridge-Host: <hostname>`

## Endpoint 1: Poll Events

Method and path:
- `GET /bridge/v1/events?since=<cursor>&limit=<n>`

Purpose:
- Return operator actions from osTicket that the worker must process.

Response shape:

```json
{
  "events": [
    {
      "id": "evt-20260401-0001",
      "type": "ticket_closed",
      "ticketRef": "123456",
      "bridgeId": "BRG-20260401120000-123",
      "at": "2026-04-01T12:00:00Z"
    },
    {
      "id": "evt-20260401-0002",
      "type": "thread_command",
      "ticketRef": "123456",
      "bridgeId": "BRG-20260401120000-123",
      "command": "/hint",
      "text": "/hint",
      "at": "2026-04-01T12:01:00Z"
    }
  ],
  "nextCursor": "evt-20260401-0002"
}
```

Notes:
- `type` currently used by worker: `ticket_closed`, `thread_command`.
- `bridgeId` is preferred for mapping; `ticketRef` is fallback.
- `nextCursor` should advance strictly forward.

## Endpoint 2: Reopen Or Follow-up

Method and path:
- `POST /bridge/v1/actions/reopen-or-followup`

Purpose:
- Worker requests reopen when user closed unresolved ticket.
- If reopen is not supported, plugin creates linked follow-up ticket.

Request shape:

```json
{
  "eventId": "evt-20260401-0001",
  "bridgeId": "BRG-20260401120000-123",
  "ticketRef": "123456",
  "templateId": "DNS-01",
  "reason": "Closed in osTicket but technical verification failed",
  "failedChecks": [
    {
      "name": "RecordExists",
      "details": "A record intranet.corp.lab is missing."
    }
  ],
  "hint": "Level 1 hint: Recreate intranet A record in corp.lab.",
  "hintLevel": 1
}
```

Response shape:

```json
{
  "ok": true,
  "action": "reopened",
  "ticketRef": "123456",
  "followupTicketRef": ""
}
```

Notes:
- `action` values: `reopened`, `followup-created`, `noop`.
- Reference endpoint SQL mode currently implements `reopened` and `noop` paths.
- `followup-created` remains a future extension point.

## Endpoint 3: Post Reply

Method and path:
- `POST /bridge/v1/actions/reply`

Purpose:
- Worker posts hint text or verification feedback into ticket thread.

Request shape:

```json
{
  "eventId": "evt-20260401-0002",
  "bridgeId": "BRG-20260401120000-123",
  "ticketRef": "123456",
  "message": "Level 2 hint: Check A record and zone."
}
```

Response shape:

```json
{
  "ok": true,
  "posted": true,
  "ticketRef": "123456",
  "threadEntryId": "7890"
}
```

## Worker Config Keys

Set these in `config.ps1`:
- `BridgeOsTicketAutomationEnabled`
- `OsTicketAutomationUrl`
- `OsTicketAutomationToken`
- `BridgeHintCommandRegex`
- `BridgeOsTicketEventCursorPath`
- `BridgeOsTicketEventPollLimit`

Default behavior:
- Automation is disabled until explicitly enabled.

## Event Processing Rules

1. `ticket_closed`
- Worker runs verifier.
- If verifier passes: bridge ticket is closed.
- If verifier fails: worker requests reopen or follow-up and posts hint.

2. `thread_command`
- If command matches hint regex, worker posts escalating hint reply.

## Idempotency

Plugin should treat duplicate `eventId` as already processed.

Expected duplicate-safe behavior:
- Return success with `ok: true` and no double-posting side effects.

## Failure Behavior

On endpoint error:
- Worker logs error and continues next cycle.
- Bridge state remains source-of-truth for technical status.

## SQL Mode Env Vars (Reference Endpoint)

Enable direct osTicket DB action execution:
- `BRIDGE_ACTION_SQL_MODE=1`

Connection settings:
- `BRIDGE_OST_DB_HOST` (default `127.0.0.1`)
- `BRIDGE_OST_DB_PORT` (default `3306`)
- `BRIDGE_OST_DB_USER` (required)
- `BRIDGE_OST_DB_PASS`
- `BRIDGE_OST_DB_NAME` (required)
- `BRIDGE_OST_DB_PREFIX` (default `ost_`)

If SQL mode is not enabled, action routes remain log-only and queue actions for processing.

## Security Notes

- Keep token secret out of docs and logs.
- Restrict endpoint exposure to lab network.
- Validate bridge ID and ticket ref ownership before mutating ticket state.

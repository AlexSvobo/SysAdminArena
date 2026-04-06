# osTicket Bridge Automation Plugin (Skeleton)

This is a native osTicket plugin skeleton that emits two event types to the
Bridge Automation endpoint:

- `ticket_closed`
- `thread_command` (for `/hint` or `hint`)

## Status

- Skeleton implementation for event publishing is included.
- It is defensive and non-blocking to avoid breaking osTicket flow.
- Signal names can vary by osTicket version; adjust if required.

## Files

- `plugin.php` plugin metadata
- `bridge-automation.php` plugin implementation

## Install (SERVICES01)

1. Copy folder into osTicket include plugins path:
   - `/var/www/html/osticket/include/plugins/bridge-automation/`
2. Ensure files are readable by web server user.
3. In osTicket Admin Panel:
   - Manage -> Plugins
   - Install and enable Bridge Automation

## Environment Variables

Set these in Apache/PHP environment for osTicket process:

- `BRIDGE_AUTOMATION_URL`
  - Example: `http://127.0.0.1:8087/bridge/v1`
- `BRIDGE_AUTOMATION_TOKEN`
  - Shared bearer token (optional but recommended)
- `BRIDGE_HINT_COMMAND_REGEX`
  - Optional override for hint trigger regex
  - Default: `^(?:/hint|hint)(?:\s+[0-9]+)?$`
- `BRIDGE_AUTOMATION_DEBUG`
  - Optional diagnostics (`1` enables plugin log lines in Apache error log)

## Notes

- This plugin posts events to endpoint route `/events/ingest`.
- Reopen and reply actions are performed by bridge worker via endpoint action routes.
- Endpoint supports log-only mode by default and optional SQL action mode when enabled.

## Quick Smoke Test

1. Enable plugin.
2. Close a ticket in osTicket.
3. Verify event exists via endpoint:
   - `GET /bridge/v1/events`
4. Add thread reply with `/hint`.
5. Verify `thread_command` event appears.

## Next Steps

1. Validate exact signal names on SERVICES01 and adjust bindings if needed.
2. Add native action hooks so endpoint can execute true reopen/reply.
3. Keep endpoint contract stable so bridge worker does not need changes.

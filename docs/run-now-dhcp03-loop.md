# Run Now: DHCP-03 Full Ticket Loop

Run on DC01 elevated PowerShell.

## 1) Generate the issue (wrong DNS option)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dhcp-baseline.ps1 -ScopeId 192.168.100.0 -ExpectedDns 192.168.100.10
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\dns\dhcp-02-wrong-dns-option.ps1 -ScopeId 192.168.100.0 -WrongDns 127.0.0.1
```

Expected: generator returns `"ticket_id": "DHCP-02"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dhcp-02-dns-option.ps1 -ScopeId 192.168.100.0 -ExpectedDns 192.168.100.10
```

## 3) Command-line fix (ticket resolution)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dhcp-baseline.ps1 -ScopeId 192.168.100.0 -ExpectedDns 192.168.100.10
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dhcp-02-dns-option.ps1 -ScopeId 192.168.100.0 -ExpectedDns 192.168.100.10
```

## GUI fix steps (from CLIENT01 with RSAT)

1. Open DHCP and connect to `DC01`.
2. Expand IPv4 -> Scope `[192.168.100.0]` -> Scope Options.
3. Edit option `006 DNS Servers`.
4. Remove incorrect values (for example `127.0.0.1`).
5. Add `192.168.100.10`, apply, and rerun the verifier.

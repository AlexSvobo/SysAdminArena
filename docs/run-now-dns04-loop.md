# Run Now: DNS-04 Full Ticket Loop

Run on DC01 elevated PowerShell.

## 1) Generate the issue (remove intranet A record)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dns-baseline.ps1 -ZoneName corp.lab -RecordName intranet -TargetIPv4 192.168.100.20
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\dns\dns-01-intranet-a-record-deleted.ps1 -ZoneName corp.lab -RecordName intranet
```

Expected: generator returns `"ticket_id": "DNS-01"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dns-01-intranet-a-record.ps1 -ZoneName corp.lab -RecordName intranet -ExpectedIPv4 192.168.100.20
```

## 3) Command-line fix (ticket resolution)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-dns-baseline.ps1 -ZoneName corp.lab -RecordName intranet -TargetIPv4 192.168.100.20
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\dns\check-dns-01-intranet-a-record.ps1 -ZoneName corp.lab -RecordName intranet -ExpectedIPv4 192.168.100.20
```

## GUI fix steps (from CLIENT01 with RSAT)

1. Open DNS Manager and connect to `DC01`.
2. Expand Forward Lookup Zones -> `corp.lab`.
3. Ensure host record `intranet` exists.
4. If missing, create a new Host (A) record with IP `192.168.100.20`.
5. Apply and rerun the verifier.

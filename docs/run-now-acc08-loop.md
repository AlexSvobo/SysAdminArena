# Run Now: ACC-08 Full Ticket Loop

Run on DC01 elevated PowerShell.

## 1) Generate the issue (wrong group membership)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-acc04-baseline.ps1 -UserSam elliot.wood -ExpectedGroup Finance-Users -WrongGroup HR-Users
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-04-wrong-group-membership.ps1 -UserSam elliot.wood -ExpectedGroup Finance-Users -WrongGroup HR-Users
```

Expected: generator returns `"ticket_id": "ACC-04"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-04-group-membership.ps1 -UserSam elliot.wood -ExpectedGroup Finance-Users -WrongGroup HR-Users
```

## 3) Command-line fix (ticket resolution)

```powershell
Add-ADGroupMember -Identity Finance-Users -Members elliot.wood
Remove-ADGroupMember -Identity HR-Users -Members elliot.wood -Confirm:$false
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-04-group-membership.ps1 -UserSam elliot.wood -ExpectedGroup Finance-Users -WrongGroup HR-Users
```

## GUI fix steps (from CLIENT01 with RSAT)

1. Open Active Directory Users and Computers.
2. Open properties for user `elliot.wood`.
3. Go to Member Of.
4. Remove `HR-Users`.
5. Add `Finance-Users`.
6. Apply and rerun the verifier.

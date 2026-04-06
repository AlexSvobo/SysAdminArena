# Run Now: ACC-07 Full Ticket Loop

Run on DC01 elevated PowerShell.

## 1) Generate the issue (wrong group membership)

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-acc04-baseline.ps1 -UserSam reese.james -ExpectedGroup Marketing-Users -WrongGroup Finance-Users
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-04-wrong-group-membership.ps1 -UserSam reese.james -ExpectedGroup Marketing-Users -WrongGroup Finance-Users
```

Expected: generator returns `"ticket_id": "ACC-04"` and `"generated": true`.

## 2) Verify should fail now

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-04-group-membership.ps1 -UserSam reese.james -ExpectedGroup Marketing-Users -WrongGroup Finance-Users
```

## 3) Command-line fix (ticket resolution)

```powershell
Add-ADGroupMember -Identity Marketing-Users -Members reese.james
Remove-ADGroupMember -Identity Finance-Users -Members reese.james -Confirm:$false
```

## 4) Verify should pass again

```powershell
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-04-group-membership.ps1 -UserSam reese.james -ExpectedGroup Marketing-Users -WrongGroup Finance-Users
```

## GUI fix steps (from CLIENT01 with RSAT)

1. Open Active Directory Users and Computers.
2. Open properties for user `reese.james`.
3. Go to Member Of.
4. Remove `Finance-Users`.
5. Add `Marketing-Users`.
6. Apply and rerun the verifier.

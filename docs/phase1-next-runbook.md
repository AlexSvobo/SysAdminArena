# SysAdmin Arena Phase 1 Runbook

## 1) Seed AD structure and users
Run on DC in elevated PowerShell:

```powershell
& "C:\SysAdminArena\ad-config\setup-ad.ps1"
```

## 2) Generate first ticket condition (ACC-01)

```powershell
& "C:\SysAdminArena\ticket-engine\problem-generators\accounts\acc-01-lockout.ps1" -UserSam "noah.king"
```

## 3) Verify fix status

```powershell
& "C:\SysAdminArena\ticket-engine\verifiers\accounts\check-acc-01-lockout.ps1" -UserSam "noah.king"
```

## 4) Resolve manually (simulate helpdesk action)

```powershell
Unlock-ADAccount -Identity "noah.king"
```

Run verifier again until `passed` is true.

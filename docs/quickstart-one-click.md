# Quickstart: One-Click Lab Setup

This quickstart uses two stages:
- Host stage: prerequisites, config, VM creation.
- CLIENT01 stage: domain/operator prep, AD seed, baseline reset, smoke validation.

For full-lab VM creation (DC01, MEMBERSRV01, CLIENT01, SERVICES01), use IncludeCoreVms.

## 1) Host stage (run on host in elevated PowerShell)

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Install-SysAdminArena.ps1 -RequireIsos -StartVMs

Single-command orchestrator (preferred for maximum automation):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickProvision.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword"

Single-command strict profile wrapper (recommended operator path):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickStrict.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword"

Enable plugin-origin evidence enforcement in strict wrapper (recommended after at least one close/hint event exists):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickStrict.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -RequirePluginEvidence

Strict fail-fast mode with machine-readable report file:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickProvision.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -CompactReport -ReportPath reports\oneclick-latest.json -FailOnBlockers -AsJson

Strict mode with endpoint event round-trip probe enforcement:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickProvision.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -RunServices01EventProbe -RequireServices01EventProbe -UseRealOsTicketSmokeInFinalize -CompactReport -ReportPath reports\oneclick-latest.json -FailOnBlockers -AsJson

Optional stricter plugin-signal evidence gate (recommended after you have worked at least one ticket close or hint command in UI):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickProvision.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -RunServices01EventProbe -RequireServices01EventProbe -RunServices01PluginEventScan -RequireServices01PluginEventSeen -ServicesPluginEventScanLimit 1000 -UseRealOsTicketSmokeInFinalize -CompactReport -ReportPath reports\oneclick-latest.json -FailOnBlockers -AsJson

If you run orchestrator before completing the osTicket web wizard/plugin/API key, temporarily relax readiness blockers:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickProvision.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -AllowServices01SetupDirectory -AllowServices01PluginDisabled -AllowServices01ApiKeyMissing

After wizard completion, enforce hard readiness again and optionally apply setup lock-down in the same run:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickProvision.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -ApplyServices01Lockdown -CompactReport -ReportPath reports\oneclick-ready.json -FailOnBlockers -AsJson

After wizard completion, try automatic plugin/API remediation and sync API key + endpoints into config.ps1:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickProvision.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -TryServices01AutoRemediation -SyncServicesApiKeyToConfig -RunServices01EventProbe -RequireServices01EventProbe -UseRealOsTicketSmokeInFinalize -ApplyServices01Lockdown -CompactReport -ReportPath reports\oneclick-ready.json -FailOnBlockers -AsJson

If you want it to try remote finalizer on CLIENT01 (when WinRM is ready):

$clientCred = Get-Credential
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickProvision.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -TryRemoteClientFinalize -ClientFinalizeCredential $clientCred

If you also want remote DC bootstrap attempt in same run:

$dcCred = Get-Credential
$clientCred = Get-Credential
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Invoke-OneClickProvision.ps1 -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -TryRemoteDcBootstrap -DcBootstrapCredential $dcCred -TryRemoteClientFinalize -ClientFinalizeCredential $clientCred

To create all core VMs (not just CLIENT01/SERVICES01):

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Install-SysAdminArena.ps1 -RequireIsos -IncludeCoreVms -StartVMs

Optional unattended install attempt for all VMs:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Install-SysAdminArena.ps1 -RequireIsos -IncludeCoreVms -EnableUnattendedInstall -UnattendedUser arenaadmin -UnattendedPassword "Arena@dm1n!"

When unattended mode is enabled, answer files are generated under C:\SysAdminArena\unattended.

Optional: set ISO paths first if needed.

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Initialize-Config.ps1 -WinServerIso "C:\SysAdminArena\isos\WinServer2022.iso" -Win11Iso "C:\SysAdminArena\isos\Windows11.iso" -UbuntuIso "C:\SysAdminArena\isos\Ubuntu2204.iso"

## 2) Complete manual OS boundary

Complete OS installs and first-login setup for:
- CLIENT01 (Windows 11)
- SERVICES01 (Ubuntu + osTicket)

If DC01 was built from ISO (new VM), run this once in elevated PowerShell on DC01:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\vms\dc01\setup-domain-controller.ps1

If it returns restartRequired true, reboot DC01 and run it once more.

Use these runbooks if needed:
- C:\SysAdminArena\docs\run-now-build-client01-services01.md
- C:\SysAdminArena\docs\run-now-services01-ubuntu-osticket.md

## 3) CLIENT01 stage (run in elevated PowerShell on CLIENT01)

$cred = Get-Credential -UserName CORP\Administrator
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Finalize-TicketReady.ps1 -Credential $cred -TargetActive 1

If SERVICES01 still needs osTicket + endpoint + plugin deployment, run from CLIENT01 first:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Install-Services01Automation.ps1 -ServicesHost 192.168.100.60 -ServicesUser arenaadmin -OsTicketDbPassword "ChangeMe-StrongPassword"

After completing the osTicket web wizard and enabling the Bridge Automation plugin/API key in UI, run readiness validation:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Test-Services01Readiness.ps1 -ServicesHost 192.168.100.60 -ServicesUser arenaadmin -OsTicketDbPassword "ChangeMe-StrongPassword" -RunEventIngestProbe -RequireEventIngestRoundTrip -ApplyLockdown -AsJson

If you want readiness to attempt plugin registration/enable and API key provisioning automatically:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Test-Services01Readiness.ps1 -ServicesHost 192.168.100.60 -ServicesUser arenaadmin -OsTicketDbPassword "ChangeMe-StrongPassword" -AutoRegisterPlugin -AutoEnablePlugin -AutoProvisionApiKey -IncludeApiKeyInOutput -RunEventIngestProbe -RequireEventIngestRoundTrip -ApplyLockdown -AsJson

Optional plugin-origin event evidence check from endpoint history:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Test-Services01Readiness.ps1 -ServicesHost 192.168.100.60 -ServicesUser arenaadmin -OsTicketDbPassword "ChangeMe-StrongPassword" -RunPluginOriginEventScan -RequirePluginOriginEventSeen -PluginOriginEventScanLimit 1000 -AsJson

Then run finalizer with integrated SERVICES01 provisioning:

$cred = Get-Credential -UserName CORP\Administrator
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Finalize-TicketReady.ps1 -Credential $cred -ProvisionServices01 -ServicesSshHost 192.168.100.60 -ServicesSshUser arenaadmin -ServicesOsTicketDbPassword "ChangeMe-StrongPassword" -TargetActive 1

If you want a real osTicket API smoke test instead of local mode:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Finalize-TicketReady.ps1 -Credential $cred -TargetActive 1 -UseRealOsTicketSmokeTest

## 4) Start gameplay worker on CLIENT01

Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Start-BridgeWorker.ps1 -IntervalSeconds 60

## 5) Optional combined call on CLIENT01

If host provisioning is already done and you want one command from CLIENT01:

$cred = Get-Credential -UserName CORP\Administrator
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\bootstrap\Install-SysAdminArena.ps1 -SkipVmCreate -RunFinalize -Credential $cred -FinalizeJoinDomainIfNeeded

## Notes

- Use source-controlled scripts for reproducibility.
- Keep VM images and ISOs out of git.
- Use config.template.ps1 as the baseline for new hosts.
- Unattended install support depends on VirtualBox and OS media behavior; if unattended fails, complete that VM's OS install manually and continue.
- osTicket web installer remains a one-time manual boundary.
- Plugin auto-registration/enable and API key auto-provision can be attempted by readiness automation. If plugin registration still fails, open osTicket Admin -> Manage -> Plugins once and rerun readiness.
- Endpoint event round-trip probe can be enforced via readiness/orchestrator flags to verify ingest->poll behavior, not only service health.
- Plugin-origin event scan validates that endpoint history contains events emitted by source osticket-plugin; this is most useful after at least one close/hint action has occurred in osTicket UI.

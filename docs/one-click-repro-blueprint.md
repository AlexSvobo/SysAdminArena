# One-Click Repro Blueprint

## Current checkpoint status

The simulator is at a solid checkpoint for save/share:
- bridge queue refill/verifier/sync loop is functioning
- osTicket integration path is functioning
- expanded template catalog + runbooks are present
- all-lab VM creation script now exists with optional unattended-install attempts
- unattended answer-file generator now exists for Windows and Ubuntu assets
- SERVICES01 automation script now exists for osTicket + endpoint + plugin deployment over SSH
- orchestrator script now exists to chain host provisioning + services automation + blocker reporting in one run
- orchestrator now supports compact report output files and optional non-zero fail-fast mode when blockers remain
- SERVICES01 readiness checker now exists for post-wizard validation (setup lock-down, plugin enabled, API key presence)
- orchestrator/readiness now support optional auto-remediation for plugin registration/enable + API key provisioning and can sync API key/endpoints into config.ps1
- readiness/orchestrator can now run an endpoint event ingest->poll probe and optionally enforce it as a blocker for stricter ticket-ready verification
- orchestrator can now request finalizer real osTicket smoke validation so strict runs check actual API ticket creation path
- readiness/orchestrator can now optionally require plugin-origin event evidence from endpoint history to confirm osTicket plugin signal flow has been observed

## Goal

Provide a one-click setup for other users to get the same lab + IT simulator experience.

## Recommended distribution model

Use two tracks:

1. Source-reproducible install (recommended)
- Rebuilds lab from scripts
- Avoids committing VM disks to git
- Better for updates and long-term maintenance

2. Optional prebuilt lab pack (fast start)
- Exported VM appliances for quick local import
- Large downloads, versioned per release
- Good for workshop/demo cohorts

## Constraints to design around

- Windows VM licensing: cannot freely redistribute licensed images without proper terms
- Host requirements: virtualization enabled, enough CPU/RAM/disk
- Network consistency: host-only/LAN adapter assumptions must be scripted and validated

## One-click user flow (source-reproducible)

1. User clones repo and runs a single bootstrap command.
2. Bootstrap checks prerequisites:
- admin rights
- virtualization support
- VirtualBox presence/version
- required PowerShell modules
3. Bootstrap asks for ISO locations (or downloads where allowed).
4. Bootstrap generates local config from a template.
5. Bootstrap runs VM provisioning scripts in order.
6. Bootstrap applies baseline scripts on DC/MEMBERSRV/CLIENT.
7. Bootstrap runs simulator smoke test:
- queue refill target 1
- verifier poll
- state summary
8. Bootstrap prints success report + next commands.

## Implemented bootstrap files

- config.template.ps1
- bootstrap/Install-SysAdminArena.ps1
- bootstrap/Test-Prereqs.ps1
- bootstrap/Initialize-Config.ps1
- bootstrap/Run-SmokeTest.ps1
- bootstrap/Finalize-TicketReady.ps1
- bootstrap/Invoke-OneClickProvision.ps1
- bootstrap/Invoke-OneClickStrict.ps1
- bootstrap/Generate-UnattendedAssets.ps1
- bootstrap/Test-Services01Readiness.ps1
- docs/quickstart-one-click.md

## First implementation milestone

Deliver a single command that takes a fresh host to a validated simulator state:

powershell -ExecutionPolicy Bypass -File .\bootstrap\Install-SysAdminArena.ps1

## Acceptance criteria

- completes without manual file edits
- creates and boots required VMs
- initializes bridge state and templates
- creates at least 1 ticket successfully
- prints final health summary with pass/fail checks

## Suggested release shape

- GitHub repository: scripts, docs, templates
- GitHub Releases:
- versioned bootstrap bundles
- optional prebuilt VM pack metadata/checksums
- changelog per release with migration notes

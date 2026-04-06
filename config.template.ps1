# SysAdmin Arena - Config Template
# Copy this file to config.ps1 for local use.

$LabDomain        = "corp.lab"
$LabNetBIOS       = "CORP"
$LabDomainDN      = "DC=corp,DC=lab"
$LabSubnet        = "192.168.100"
$IP_DC01          = "192.168.100.10"
$IP_MEMBERSRV01   = "192.168.100.20"
$IP_CLIENT01      = "192.168.100.30"
$IP_CLIENT02      = "192.168.100.31"
$IP_SERVICES01    = "192.168.100.60"

$DHCP_Start       = "192.168.100.100"
$DHCP_End         = "192.168.100.200"

$LocalAdminPass   = if ($env:SYSADMINARENA_LOCAL_ADMIN_PASS) { $env:SYSADMINARENA_LOCAL_ADMIN_PASS } else { "Arena@dm1n!" }
$DomainAdminPass  = if ($env:SYSADMINARENA_DOMAIN_ADMIN_PASS) { $env:SYSADMINARENA_DOMAIN_ADMIN_PASS } else { "Arena@dm1n!" }
$SafeModePass     = if ($env:SYSADMINARENA_SAFEMODE_PASS) { $env:SYSADMINARENA_SAFEMODE_PASS } else { "SafeMode@dm1n!" }
$LinuxAdminUser   = "arenaadmin"
$LinuxAdminPass   = if ($env:SYSADMINARENA_LINUX_ADMIN_PASS) { $env:SYSADMINARENA_LINUX_ADMIN_PASS } else { "Arena@dm1n!" }

$LabRoot          = "C:\SysAdminArena"
$ISO_WinServer    = "$LabRoot\isos\WinServer2022.iso"
$ISO_Win11        = "$LabRoot\isos\Windows11.iso"
$ISO_Ubuntu       = "$LabRoot\isos\Ubuntu2204.iso"
$VBoxManage       = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$VMStoragePath    = "$LabRoot\vms"

$OsTicketAPIKey   = if ($env:OSTICKET_API_KEY) { $env:OSTICKET_API_KEY } else { "" }
$OsTicketApiUrl   = "http://$IP_SERVICES01/osticket/api/tickets.json"
$OsTicketApiTimeoutSeconds = 20
$OsTicketCloseMode = "manual" # manual | webhook | state-only
$OsTicketCloseWebhook = ""

$BridgeAutoFinalizePending = $false
$BridgeAutoRefillOnPoll = $true
$BridgeStopOnOsTicketCreateError = $true
$BridgeRecoverOnOsTicketCreateError = $true
$BridgeQueueDepth = 3
$BridgeTemplateCooldownMinutes = 30
$BridgeMaxSameCategoryActive = 1
$BridgeOsTicketAutomationEnabled = $false
$OsTicketAutomationUrl = "http://$IP_SERVICES01:8087/bridge/v1"
$OsTicketAutomationToken = if ($env:OSTICKET_AUTOMATION_TOKEN) { $env:OSTICKET_AUTOMATION_TOKEN } else { "" }
$BridgeHintCommandRegex = "^(?:/hint|hint)(?:\s+[0-9]+)?$"
$BridgeOsTicketEventCursorPath = "$LabRoot\ticket-engine\bridge\logs\osticket-events.cursor"
$BridgeOsTicketEventPollLimit = 50

$BridgeStatePath  = "$LabRoot\ticket-engine\bridge\bridge-state.json"
$BridgeTemplatePath = "$LabRoot\ticket-engine\bridge\ticket-templates.json"
$OperatorSeatHost = "CLIENT01"
$TicketPlatformHost = "SERVICES01"

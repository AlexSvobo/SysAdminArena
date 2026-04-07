[CmdletBinding()]
param(
    [string]$LabRoot = "C:\SysAdminArena",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [string]$ServicesHost = "",
    [string]$ServicesUser = "",
    [string]$OsTicketDbName = "osticket",
    [string]$OsTicketDbUser = "osticket",
    [string]$OsTicketDbPassword = "",
    [int]$BridgeEndpointPort = 8087,
    [string]$BridgeAutomationToken = "",
    [string]$ApiClientIp = "",
    [bool]$RequirePluginEnabled = $true,
    [bool]$RequireSetupRemoved = $true,
    [bool]$RequireEndpointHealthy = $true,
    [bool]$RequireEventIngestRoundTrip = $false,
    [bool]$RequirePluginOriginEventSeen = $false,
    [bool]$RequireApiKeyForClient = $true,
    [switch]$AutoEnablePlugin,
    [switch]$AutoRegisterPlugin,
    [switch]$AutoProvisionApiKey,
    [switch]$IncludeApiKeyInOutput,
    [switch]$RunEventIngestProbe,
    [switch]$RunPluginOriginEventScan,
    [int]$PluginOriginEventScanLimit = 500,
    [switch]$ApplyLockdown,
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $ConfigPath)) {
    throw "Config file not found: $ConfigPath"
}

. $ConfigPath

if ([string]::IsNullOrWhiteSpace($ServicesHost)) {
    if ($IP_SERVICES01) {
        $ServicesHost = [string]$IP_SERVICES01
    } elseif ($TicketPlatformHost) {
        $ServicesHost = [string]$TicketPlatformHost
    } else {
        $ServicesHost = "192.168.100.60"
    }
}

if ([string]::IsNullOrWhiteSpace($ServicesUser)) {
    if ($LinuxAdminUser) {
        $ServicesUser = [string]$LinuxAdminUser
    } else {
        $ServicesUser = "arenaadmin"
    }
}

if ([string]::IsNullOrWhiteSpace($ApiClientIp)) {
    if ($IP_CLIENT01) {
        $ApiClientIp = [string]$IP_CLIENT01
    } else {
        $ApiClientIp = "192.168.100.30"
    }
}

if ([string]::IsNullOrWhiteSpace($OsTicketDbPassword) -and $LinuxAdminPass) {
    $OsTicketDbPassword = [string]$LinuxAdminPass
}

if ([string]::IsNullOrWhiteSpace($BridgeAutomationToken) -and $OsTicketAutomationToken) {
    $BridgeAutomationToken = [string]$OsTicketAutomationToken
}

if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    throw "OpenSSH client (ssh) was not found in PATH."
}

function Escape-BashDoubleQuoted {
    param([string]$Value)

    $safe = [string]$Value
    $safe = $safe.Replace('\', '\\')
    $safe = $safe.Replace('"', '\"')
    $safe = $safe.Replace('$', '\$')
    $safe = $safe.Replace('`', '\`')
    return $safe
}

function Add-Check {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][bool]$Passed,
        [Parameter(Mandatory = $true)][string]$Details,
        [ValidateSet("error", "warning", "info")][string]$Severity = "error"
    )

    $script:checks += [pscustomobject]@{
        name = $Name
        passed = $Passed
        severity = $Severity
        details = $Details
    }
}

$remoteScript = @"
#!/usr/bin/env bash
set -euo pipefail

OST_DB_NAME="__DB_NAME__"
OST_DB_USER="__DB_USER__"
OST_DB_PASS="__DB_PASS__"
ENDPOINT_PORT="__ENDPOINT_PORT__"
BRIDGE_TOKEN="__BRIDGE_TOKEN__"
API_CLIENT_IP="__API_CLIENT_IP__"
APPLY_LOCKDOWN="__APPLY_LOCKDOWN__"
AUTO_ENABLE_PLUGIN="__AUTO_ENABLE_PLUGIN__"
AUTO_REGISTER_PLUGIN="__AUTO_REGISTER_PLUGIN__"
AUTO_PROVISION_API_KEY="__AUTO_PROVISION_API_KEY__"
INCLUDE_API_KEY_OUTPUT="__INCLUDE_API_KEY_OUTPUT__"
RUN_EVENT_PROBE="__RUN_EVENT_PROBE__"
RUN_PLUGIN_EVENT_SCAN="__RUN_PLUGIN_EVENT_SCAN__"
PLUGIN_EVENT_SCAN_LIMIT="__PLUGIN_EVENT_SCAN_LIMIT__"

OST_ROOT="/var/www/html/osticket"
OST_CONFIG="$OST_ROOT/include/ost-config.php"
SETUP_DIR="$OST_ROOT/setup"
PLUGIN_DIR="$OST_ROOT/include/plugins/bridge-automation"

apache_active=$(systemctl is-active apache2 2>/dev/null || true)
mariadb_active=$(systemctl is-active mariadb 2>/dev/null || true)
endpoint_service_active=$(systemctl is-active bridge-automation-endpoint 2>/dev/null || true)

osticket_http_code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1/osticket/ || true)
endpoint_http_code=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${ENDPOINT_PORT}/bridge/v1/health" || true)

probe_run="0"
probe_event_id=""
probe_ingest_http=""
probe_ingest_accepted=""
probe_events_http=""
probe_seen="0"
probe_error=""

plugin_event_scan_run="0"
plugin_event_http=""
plugin_event_count="0"
plugin_event_found="0"
plugin_event_error=""

if [ "$RUN_EVENT_PROBE" = "1" ]; then
    probe_run="1"
    probe_event_id="probe-$(date -u +%Y%m%d%H%M%S)-$(cat /proc/sys/kernel/random/uuid | tr -d '-' | cut -c1-6)"
    probe_payload=$(cat <<JSON
{"events":[{"id":"${probe_event_id}","type":"readiness_probe","ticketRef":"READINESS-PROBE","bridgeId":"READINESS-PROBE","at":"$(date -u +%Y-%m-%dT%H:%M:%SZ)","meta":{"source":"services01-readiness","probe":true}}]}
JSON
)

    if [ -n "$BRIDGE_TOKEN" ]; then
        probe_ingest_http=$(curl -s -m 8 -o /tmp/bridge_probe_ingest.json -w "%{http_code}" -H "Authorization: Bearer ${BRIDGE_TOKEN}" -H "Content-Type: application/json" -X POST "http://127.0.0.1:${ENDPOINT_PORT}/bridge/v1/events/ingest" --data "$probe_payload" || true)
    else
        probe_ingest_http=$(curl -s -m 8 -o /tmp/bridge_probe_ingest.json -w "%{http_code}" -H "Content-Type: application/json" -X POST "http://127.0.0.1:${ENDPOINT_PORT}/bridge/v1/events/ingest" --data "$probe_payload" || true)
    fi

    if [ -f /tmp/bridge_probe_ingest.json ]; then
        probe_ingest_accepted=$(grep -oE '"accepted":[0-9]+' /tmp/bridge_probe_ingest.json | head -n1 | cut -d: -f2 || true)
    fi

    if [ -n "$BRIDGE_TOKEN" ]; then
        probe_events_http=$(curl -s -m 8 -o /tmp/bridge_probe_events.json -w "%{http_code}" -H "Authorization: Bearer ${BRIDGE_TOKEN}" "http://127.0.0.1:${ENDPOINT_PORT}/bridge/v1/events?since=&limit=500" || true)
    else
        probe_events_http=$(curl -s -m 8 -o /tmp/bridge_probe_events.json -w "%{http_code}" "http://127.0.0.1:${ENDPOINT_PORT}/bridge/v1/events?since=&limit=500" || true)
    fi

    if [ -f /tmp/bridge_probe_events.json ] && grep -q "\"id\":\"${probe_event_id}\"" /tmp/bridge_probe_events.json; then
        probe_seen="1"
    fi

    if [ "$probe_seen" != "1" ]; then
        probe_error="probe event not found in /events output"
    fi

    rm -f /tmp/bridge_probe_ingest.json /tmp/bridge_probe_events.json || true
fi

if ! [[ "$PLUGIN_EVENT_SCAN_LIMIT" =~ ^[0-9]+$ ]]; then
    PLUGIN_EVENT_SCAN_LIMIT="500"
fi
if [ "$PLUGIN_EVENT_SCAN_LIMIT" -lt 1 ]; then
    PLUGIN_EVENT_SCAN_LIMIT="500"
fi
if [ "$PLUGIN_EVENT_SCAN_LIMIT" -gt 5000 ]; then
    PLUGIN_EVENT_SCAN_LIMIT="5000"
fi

if [ "$RUN_PLUGIN_EVENT_SCAN" = "1" ]; then
    plugin_event_scan_run="1"

    if [ -n "$BRIDGE_TOKEN" ]; then
        plugin_event_http=$(curl -s -m 8 -o /tmp/bridge_plugin_scan.json -w "%{http_code}" -H "Authorization: Bearer ${BRIDGE_TOKEN}" "http://127.0.0.1:${ENDPOINT_PORT}/bridge/v1/events?since=&limit=${PLUGIN_EVENT_SCAN_LIMIT}" || true)
    else
        plugin_event_http=$(curl -s -m 8 -o /tmp/bridge_plugin_scan.json -w "%{http_code}" "http://127.0.0.1:${ENDPOINT_PORT}/bridge/v1/events?since=&limit=${PLUGIN_EVENT_SCAN_LIMIT}" || true)
    fi

    if [ -f /tmp/bridge_plugin_scan.json ]; then
        plugin_event_count=$(grep -o '"source":"osticket-plugin"' /tmp/bridge_plugin_scan.json | wc -l | tr -d ' ' || true)
    fi

    if [ -z "$plugin_event_count" ]; then
        plugin_event_count="0"
    fi

    if [ "$plugin_event_count" -ge 1 ] 2>/dev/null; then
        plugin_event_found="1"
    else
        plugin_event_error="no plugin-origin events observed in sampled endpoint history"
    fi

    rm -f /tmp/bridge_plugin_scan.json || true
fi

config_exists=0
if [ -f "$OST_CONFIG" ]; then
  config_exists=1
fi

setup_exists=0
if [ -d "$SETUP_DIR" ]; then
  setup_exists=1
fi

plugin_files_present=0
if [ -f "$PLUGIN_DIR/plugin.php" ] && [ -f "$PLUGIN_DIR/bridge-automation.php" ]; then
  plugin_files_present=1
fi

lockdown_applied=0
if [ "$APPLY_LOCKDOWN" = "1" ]; then
  if [ -f "$OST_CONFIG" ]; then
    sudo chmod 0644 "$OST_CONFIG" || true
  fi

  if [ -d "$SETUP_DIR" ]; then
    sudo rm -rf "$SETUP_DIR" || true
  fi

  sudo systemctl restart apache2 || true
  lockdown_applied=1

  setup_exists=0
  if [ -d "$SETUP_DIR" ]; then
    setup_exists=1
  fi
fi

plugin_table_exists="0"
plugin_row_exists="0"
plugin_install_path=""
plugin_enabled=""
plugin_status_known="0"
plugin_auto_enabled="0"
plugin_auto_registered="0"
api_table_exists="0"
api_key_count=""
api_key_present="0"
api_key_autoprovisioned="0"
api_key_value=""

if [ -n "$OST_DB_PASS" ]; then
  export MYSQL_PWD="$OST_DB_PASS"
  plugin_table_exists=$(mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${OST_DB_NAME}' AND table_name='ost_plugin';" 2>/dev/null || echo "0")

  if [ "$plugin_table_exists" = "1" ]; then
        plugin_row=$(mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "SELECT id, install_path, isactive FROM ost_plugin WHERE install_path IN ('plugins/bridge-automation', 'bridge-automation', 'bridge-automation/bridge-automation.php') OR install_path LIKE '%bridge-automation%' OR name LIKE '%Bridge Automation%' ORDER BY (install_path='plugins/bridge-automation') DESC, isactive DESC, id ASC LIMIT 1;" 2>/dev/null || true)

        if [ -z "$plugin_row" ] && [ "$AUTO_REGISTER_PLUGIN" = "1" ] && [ "$plugin_files_present" = "1" ]; then
            plugin_name="Bridge Automation"
            plugin_version=""

            if [ -f "$PLUGIN_DIR/plugin.php" ]; then
                parsed_name=$(grep -E "['\" ]name['\" ]\s*=>" "$PLUGIN_DIR/plugin.php" | head -n1 | sed -E "s/.*=>\s*['\"]([^'\"]+)['\"].*/\\1/" || true)
                parsed_version=$(grep -E "['\" ]version['\" ]\s*=>" "$PLUGIN_DIR/plugin.php" | head -n1 | sed -E "s/.*=>\s*['\"]([^'\"]+)['\"].*/\\1/" || true)
                if [ -n "$parsed_name" ]; then
                    plugin_name="$parsed_name"
                fi
                if [ -n "$parsed_version" ]; then
                    plugin_version="$parsed_version"
                fi
            fi

            plugin_name_sql=$(printf "%s" "$plugin_name" | sed "s/'/''/g")
            plugin_version_sql=$(printf "%s" "$plugin_version" | sed "s/'/''/g")

            mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "INSERT IGNORE INTO ost_plugin (name, install_path, isphar, isactive, version, notes, installed) VALUES ('${plugin_name_sql}', 'plugins/bridge-automation', 0, 0, '${plugin_version_sql}', 'auto-registered by SysAdminArena readiness', NOW());" 2>/dev/null || true

            plugin_row=$(mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "SELECT id, install_path, isactive FROM ost_plugin WHERE install_path IN ('plugins/bridge-automation', 'bridge-automation', 'bridge-automation/bridge-automation.php') OR install_path LIKE '%bridge-automation%' OR name LIKE '%Bridge Automation%' ORDER BY (install_path='plugins/bridge-automation') DESC, isactive DESC, id ASC LIMIT 1;" 2>/dev/null || true)
            if [ -n "$plugin_row" ]; then
                plugin_auto_registered="1"
            fi
        fi

        if [ -n "$plugin_row" ]; then
            plugin_row_exists="1"
            IFS=$'\t' read -r plugin_id plugin_install_path plugin_enabled <<< "$plugin_row"
      plugin_status_known="1"

            if [ "$AUTO_ENABLE_PLUGIN" = "1" ] && [ "$plugin_enabled" != "1" ]; then
                mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "UPDATE ost_plugin SET isactive=1 WHERE id=${plugin_id};" 2>/dev/null || true
                plugin_enabled="1"
                plugin_auto_enabled="1"
            fi
    fi
  fi

  if [ -n "$API_CLIENT_IP" ]; then
    api_table_exists=$(mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${OST_DB_NAME}' AND table_name='ost_api_key';" 2>/dev/null || echo "0")
    if [ "$api_table_exists" = "1" ]; then
            api_row=$(mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "SELECT id, apikey, isactive FROM ost_api_key WHERE ipaddr='${API_CLIENT_IP}' ORDER BY isactive DESC, id ASC LIMIT 1;" 2>/dev/null || true)
            if [ -n "$api_row" ]; then
                IFS=$'\t' read -r api_key_id api_key_value api_key_isactive <<< "$api_row"
                if [ "$api_key_isactive" != "1" ] && [ "$AUTO_PROVISION_API_KEY" = "1" ]; then
                    mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "UPDATE ost_api_key SET isactive=1, can_create_tickets=1, can_exec_cron=1, updated=NOW() WHERE id=${api_key_id};" 2>/dev/null || true
                    api_key_autoprovisioned="1"
                fi
                api_key_present="1"
            elif [ "$AUTO_PROVISION_API_KEY" = "1" ]; then
                generated_key="$(cat /proc/sys/kernel/random/uuid | tr -d '-')$(cat /proc/sys/kernel/random/uuid | tr -d '-')"
                generated_key="${generated_key:0:64}"
                mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "INSERT INTO ost_api_key (isactive, ipaddr, apikey, can_create_tickets, can_exec_cron, notes, updated, created) VALUES (1, '${API_CLIENT_IP}', '${generated_key}', 1, 1, 'auto-provisioned by SysAdminArena readiness', NOW(), NOW());" 2>/dev/null || true
                api_key_value="$generated_key"
                api_key_present="1"
                api_key_autoprovisioned="1"
            fi

      api_key_count=$(mysql -u "$OST_DB_USER" -D "$OST_DB_NAME" -Nse "SELECT COUNT(*) FROM ost_api_key WHERE isactive=1 AND ipaddr='${API_CLIENT_IP}';" 2>/dev/null || true)

            if [ "$INCLUDE_API_KEY_OUTPUT" != "1" ] && [ -n "$api_key_value" ]; then
                api_key_value="present"
            fi
    fi
  fi

  unset MYSQL_PWD
fi

echo "apache_active=$apache_active"
echo "mariadb_active=$mariadb_active"
echo "endpoint_service_active=$endpoint_service_active"
echo "osticket_http_code=$osticket_http_code"
echo "endpoint_http_code=$endpoint_http_code"
echo "probe_run=$probe_run"
echo "probe_event_id=$probe_event_id"
echo "probe_ingest_http=$probe_ingest_http"
echo "probe_ingest_accepted=$probe_ingest_accepted"
echo "probe_events_http=$probe_events_http"
echo "probe_seen=$probe_seen"
echo "probe_error=$probe_error"
echo "plugin_event_scan_run=$plugin_event_scan_run"
echo "plugin_event_http=$plugin_event_http"
echo "plugin_event_count=$plugin_event_count"
echo "plugin_event_found=$plugin_event_found"
echo "plugin_event_error=$plugin_event_error"
echo "config_exists=$config_exists"
echo "setup_exists=$setup_exists"
echo "plugin_files_present=$plugin_files_present"
echo "lockdown_applied=$lockdown_applied"
echo "plugin_table_exists=$plugin_table_exists"
echo "plugin_row_exists=$plugin_row_exists"
echo "plugin_install_path=$plugin_install_path"
echo "plugin_status_known=$plugin_status_known"
echo "plugin_enabled=$plugin_enabled"
echo "plugin_auto_enabled=$plugin_auto_enabled"
echo "plugin_auto_registered=$plugin_auto_registered"
echo "api_table_exists=$api_table_exists"
echo "api_key_count=$api_key_count"
echo "api_key_present=$api_key_present"
echo "api_key_autoprovisioned=$api_key_autoprovisioned"
echo "api_key_value=$api_key_value"
"@

$replacements = @{
    "__DB_NAME__" = $OsTicketDbName
    "__DB_USER__" = $OsTicketDbUser
    "__DB_PASS__" = $OsTicketDbPassword
    "__ENDPOINT_PORT__" = [string]$BridgeEndpointPort
    "__BRIDGE_TOKEN__" = $BridgeAutomationToken
    "__API_CLIENT_IP__" = $ApiClientIp
    "__APPLY_LOCKDOWN__" = (if ($ApplyLockdown) { "1" } else { "0" })
    "__AUTO_ENABLE_PLUGIN__" = (if ($AutoEnablePlugin) { "1" } else { "0" })
    "__AUTO_REGISTER_PLUGIN__" = (if ($AutoRegisterPlugin) { "1" } else { "0" })
    "__AUTO_PROVISION_API_KEY__" = (if ($AutoProvisionApiKey) { "1" } else { "0" })
    "__INCLUDE_API_KEY_OUTPUT__" = (if ($IncludeApiKeyInOutput) { "1" } else { "0" })
    "__RUN_EVENT_PROBE__" = (if ($RunEventIngestProbe -or $RequireEventIngestRoundTrip) { "1" } else { "0" })
    "__RUN_PLUGIN_EVENT_SCAN__" = (if ($RunPluginOriginEventScan -or $RequirePluginOriginEventSeen) { "1" } else { "0" })
    "__PLUGIN_EVENT_SCAN_LIMIT__" = [string]$PluginOriginEventScanLimit
}

foreach ($key in $replacements.Keys) {
    $safeValue = Escape-BashDoubleQuoted -Value ([string]$replacements[$key])
    $remoteScript = $remoteScript.Replace($key, $safeValue)
}

$remoteTarget = "$ServicesUser@$ServicesHost"
$remoteOutput = $remoteScript | & ssh $remoteTarget "bash -s"
if ($LASTEXITCODE -ne 0) {
    throw "Readiness check command failed on $remoteTarget"
}

$kv = @{}
foreach ($line in @(([string]$remoteOutput) -split "`r?`n")) {
    $text = [string]$line
    if ($text -notmatch '=') {
        continue
    }

    $split = $text.Split('=', 2)
    if ($split.Count -eq 2) {
        $kv[$split[0].Trim()] = $split[1].Trim()
    }
}

$checks = @()

$apacheOk = (($kv["apache_active"] -eq "active") -or ($kv["apache_active"] -eq "activating"))
Add-Check -Name "ApacheService" -Passed $apacheOk -Severity "error" -Details "apache2 state: $($kv["apache_active"])"

$mariaOk = (($kv["mariadb_active"] -eq "active") -or ($kv["mariadb_active"] -eq "activating"))
Add-Check -Name "MariaDbService" -Passed $mariaOk -Severity "error" -Details "mariadb state: $($kv["mariadb_active"])"

$endpointServiceOk = (($kv["endpoint_service_active"] -eq "active") -or ($kv["endpoint_service_active"] -eq "activating"))
$endpointServiceSeverity = if ($RequireEndpointHealthy) { "error" } else { "warning" }
Add-Check -Name "BridgeEndpointService" -Passed $endpointServiceOk -Severity $endpointServiceSeverity -Details "bridge-automation-endpoint state: $($kv["endpoint_service_active"])"

$osticketHttpCode = [string]$kv["osticket_http_code"]
$osticketHttpOk = ($osticketHttpCode -match '^(2|3)\d\d$')
Add-Check -Name "OsTicketHttp" -Passed $osticketHttpOk -Severity "error" -Details "HTTP code: $osticketHttpCode"

$endpointHttpCode = [string]$kv["endpoint_http_code"]
$endpointHttpOk = ($endpointHttpCode -match '^(2|3)\d\d$')
$endpointSeverity = if ($RequireEndpointHealthy) { "error" } else { "warning" }
Add-Check -Name "BridgeEndpointHttp" -Passed $endpointHttpOk -Severity $endpointSeverity -Details "HTTP code: $endpointHttpCode"

$probeRan = ($kv["probe_run"] -eq "1")
$probeSeverity = if ($RequireEventIngestRoundTrip) { "error" } else { "warning" }

if ($RequireEventIngestRoundTrip -and -not $probeRan) {
    Add-Check -Name "BridgeEndpointProbeIngest" -Passed $false -Severity "error" -Details "Event ingest probe was required but did not run."
    Add-Check -Name "BridgeEndpointProbeRoundTrip" -Passed $false -Severity "error" -Details "Event round-trip probe was required but did not run."
} elseif ($probeRan) {
    $probeIngestHttp = [string]$kv["probe_ingest_http"]
    $probeEventsHttp = [string]$kv["probe_events_http"]
    $probeAcceptedText = [string]$kv["probe_ingest_accepted"]
    $probeAccepted = 0
    if ($probeAcceptedText -match '^\d+$') {
        $probeAccepted = [int]$probeAcceptedText
    }

    $probeSeen = ($kv["probe_seen"] -eq "1")
    $probeIngestOk = ($probeIngestHttp -match '^(2|3)\d\d$') -and ($probeAccepted -ge 1)
    Add-Check -Name "BridgeEndpointProbeIngest" -Passed $probeIngestOk -Severity $probeSeverity -Details "ingest_http=$probeIngestHttp accepted=$probeAccepted"

    $probeRoundTripOk = ($probeEventsHttp -match '^(2|3)\d\d$') -and $probeSeen
    $probeDetails = "events_http=$probeEventsHttp seen=$probeSeen"
    if (-not [string]::IsNullOrWhiteSpace([string]$kv["probe_error"])) {
        $probeDetails += " error=$([string]$kv['probe_error'])"
    }
    Add-Check -Name "BridgeEndpointProbeRoundTrip" -Passed $probeRoundTripOk -Severity $probeSeverity -Details $probeDetails
}

$pluginEventScanRan = ($kv["plugin_event_scan_run"] -eq "1")
$pluginEventSeverity = if ($RequirePluginOriginEventSeen) { "error" } else { "warning" }

if ($RequirePluginOriginEventSeen -and -not $pluginEventScanRan) {
    Add-Check -Name "PluginOriginEventObserved" -Passed $false -Severity "error" -Details "Plugin-origin event scan was required but did not run."
} elseif ($pluginEventScanRan) {
    $pluginEventHttp = [string]$kv["plugin_event_http"]
    $pluginEventCountText = [string]$kv["plugin_event_count"]
    $pluginEventCount = 0
    if ($pluginEventCountText -match '^\d+$') {
        $pluginEventCount = [int]$pluginEventCountText
    }

    $pluginEventFound = ($kv["plugin_event_found"] -eq "1")
    $pluginEventOk = ($pluginEventHttp -match '^(2|3)\d\d$') -and $pluginEventFound
    $pluginEventDetails = "http=$pluginEventHttp count=$pluginEventCount"
    if (-not [string]::IsNullOrWhiteSpace([string]$kv["plugin_event_error"])) {
        $pluginEventDetails += " error=$([string]$kv['plugin_event_error'])"
    }

    Add-Check -Name "PluginOriginEventObserved" -Passed $pluginEventOk -Severity $pluginEventSeverity -Details $pluginEventDetails
}

$configExists = ($kv["config_exists"] -eq "1")
Add-Check -Name "OsTicketConfigFile" -Passed $configExists -Severity "error" -Details "include/ost-config.php exists=$configExists"

$setupExists = ($kv["setup_exists"] -eq "1")
$setupRemoved = -not $setupExists
$setupSeverity = if ($RequireSetupRemoved) { "error" } else { "warning" }
Add-Check -Name "OsTicketSetupRemoved" -Passed $setupRemoved -Severity $setupSeverity -Details "setup directory present=$setupExists"

$pluginFilesPresent = ($kv["plugin_files_present"] -eq "1")
Add-Check -Name "PluginFilesPresent" -Passed $pluginFilesPresent -Severity "error" -Details "bridge automation plugin files present=$pluginFilesPresent"

$pluginStatusKnown = ($kv["plugin_status_known"] -eq "1")
$pluginEnabled = ([string]$kv["plugin_enabled"] -eq "1")
$pluginInstallPath = [string]$kv["plugin_install_path"]
$pluginSeverity = if ($RequirePluginEnabled) { "error" } else { "warning" }

if ($RequirePluginEnabled) {
    if ([string]::IsNullOrWhiteSpace($OsTicketDbPassword)) {
        Add-Check -Name "PluginEnabledInDb" -Passed $false -Severity "error" -Details "DB password not provided; cannot verify plugin enabled state."
    } elseif (-not $pluginStatusKnown) {
        $pluginMissingDetails = if ($AutoRegisterPlugin) {
            "Plugin row not detected in DB after auto-registration attempt. Open osTicket Admin > Manage > Plugins once to register plugin, then re-run readiness."
        } else {
            "Plugin row not detected in DB. Rerun with -AutoRegisterPlugin or open osTicket Admin > Manage > Plugins once, then re-run readiness."
        }
        Add-Check -Name "PluginEnabledInDb" -Passed $false -Severity "error" -Details $pluginMissingDetails
    } else {
        Add-Check -Name "PluginEnabledInDb" -Passed $pluginEnabled -Severity "error" -Details "plugin enabled flag=$($kv["plugin_enabled"]), install_path=$pluginInstallPath"
    }
} else {
    Add-Check -Name "PluginEnabledInDb" -Passed $pluginEnabled -Severity $pluginSeverity -Details "plugin enabled flag=$($kv["plugin_enabled"]), install_path=$pluginInstallPath"
}

$apiCountText = [string]$kv["api_key_count"]
$apiCount = 0
if ($apiCountText -match '^\d+$') {
    $apiCount = [int]$apiCountText
}

$apiKeyPresent = ($kv["api_key_present"] -eq "1")
$apiKeyValue = [string]$kv["api_key_value"]
$apiKeyAutoProvisioned = ($kv["api_key_autoprovisioned"] -eq "1")

if ($RequireApiKeyForClient -and -not [string]::IsNullOrWhiteSpace($ApiClientIp)) {
    if ([string]::IsNullOrWhiteSpace($OsTicketDbPassword)) {
        Add-Check -Name "ApiKeyForClientIp" -Passed $false -Severity "error" -Details "DB password not provided; cannot verify API key for $ApiClientIp."
    } elseif (($kv["api_table_exists"] -ne "1")) {
        Add-Check -Name "ApiKeyForClientIp" -Passed $false -Severity "error" -Details "ost_api_key table not found; complete osTicket installer first."
    } else {
        Add-Check -Name "ApiKeyForClientIp" -Passed ($apiCount -ge 1) -Severity "error" -Details "active keys for $ApiClientIp: $apiCount"
    }
}

if ($ApplyLockdown) {
    Add-Check -Name "LockdownApplied" -Passed ($kv["lockdown_applied"] -eq "1") -Severity "info" -Details "Lockdown operation requested/applied."
}

$failedErrors = @($checks | Where-Object { -not $_.passed -and $_.severity -eq "error" })

$result = [pscustomobject]@{
    completedAt = (Get-Date).ToString("s")
    servicesHost = $ServicesHost
    servicesUser = $ServicesUser
    passed = ($failedErrors.Count -eq 0)
    errorCount = $failedErrors.Count
    plugin = [pscustomobject]@{
        rowFound = ($kv["plugin_row_exists"] -eq "1")
        enabled = $pluginEnabled
        autoEnabled = ($kv["plugin_auto_enabled"] -eq "1")
        autoRegistered = ($kv["plugin_auto_registered"] -eq "1")
        installPath = $pluginInstallPath
    }
    apiKey = [pscustomobject]@{
        clientIp = $ApiClientIp
        present = $apiKeyPresent
        activeCount = $apiCount
        autoProvisioned = $apiKeyAutoProvisioned
        value = $apiKeyValue
    }
    eventProbe = [pscustomobject]@{
        ran = $probeRan
        eventId = [string]$kv["probe_event_id"]
        ingestHttp = [string]$kv["probe_ingest_http"]
        ingestAccepted = [string]$kv["probe_ingest_accepted"]
        eventsHttp = [string]$kv["probe_events_http"]
        seen = ($kv["probe_seen"] -eq "1")
        error = [string]$kv["probe_error"]
    }
    pluginEventScan = [pscustomobject]@{
        ran = $pluginEventScanRan
        http = [string]$kv["plugin_event_http"]
        count = [string]$kv["plugin_event_count"]
        found = ($kv["plugin_event_found"] -eq "1")
        error = [string]$kv["plugin_event_error"]
    }
    checks = $checks
    next = if ($failedErrors.Count -eq 0) {
        @(
            "SERVICES01 readiness checks passed.",
            "Proceed with bridge worker and ticket gameplay."
        )
    } else {
        @(
            "Fix failing checks on SERVICES01.",
            "Rerun Test-Services01Readiness.ps1 or Invoke-OneClickProvision.ps1."
        )
    }
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 12
} else {
    $result
}
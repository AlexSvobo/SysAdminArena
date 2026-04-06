[CmdletBinding()]
param(
    [string]$LabRoot = "C:\SysAdminArena",
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [string]$ServicesHost = "",
    [string]$ServicesUser = "",
    [string]$RemoteTempPath = "/tmp/sysadminarena-bootstrap",
    [string]$RemoteInstallPath = "/opt/sysadminarena",
    [string]$OsTicketDbName = "osticket",
    [string]$OsTicketDbUser = "osticket",
    [string]$OsTicketDbPassword = "",
    [string]$BridgeAutomationToken = "",
    [int]$BridgeEndpointPort = 8087,
    [string]$ApiClientIp = "",
    [switch]$SkipPackageInstall,
    [switch]$SkipEndpoint,
    [switch]$SkipPlugin,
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

if ([string]::IsNullOrWhiteSpace($OsTicketDbPassword)) {
    if ($LinuxAdminPass) {
        $OsTicketDbPassword = [string]$LinuxAdminPass
    } else {
        throw "OsTicketDbPassword is required. Pass -OsTicketDbPassword explicitly or set LinuxAdminPass in config."
    }
}

if ([string]::IsNullOrWhiteSpace($BridgeAutomationToken)) {
    if ($OsTicketAutomationToken) {
        $BridgeAutomationToken = [string]$OsTicketAutomationToken
    } else {
        $BridgeAutomationToken = ([guid]::NewGuid().ToString("N"))
    }
}

if ([string]::IsNullOrWhiteSpace($ApiClientIp)) {
    if ($IP_CLIENT01) {
        $ApiClientIp = [string]$IP_CLIENT01
    } else {
        $ApiClientIp = "192.168.100.30"
    }
}

$endpointPath = Join-Path $LabRoot "ticket-engine\osticket-automation-endpoint"
$pluginPath = Join-Path $LabRoot "ticket-engine\osticket-plugin-bridge-automation"

foreach ($path in @($endpointPath, $pluginPath)) {
    if (-not (Test-Path $path)) {
        throw "Required path missing: $path"
    }
}

if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    throw "OpenSSH client (ssh) was not found in PATH."
}

if (-not (Get-Command scp -ErrorAction SilentlyContinue)) {
    throw "OpenSSH client (scp) was not found in PATH."
}

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("sysadminarena-services01-" + [guid]::NewGuid().ToString("N"))
New-Item -Path $tempRoot -ItemType Directory -Force | Out-Null

$endpointZip = Join-Path $tempRoot "endpoint.zip"
$pluginZip = Join-Path $tempRoot "plugin.zip"
$remoteScriptLocal = Join-Path $tempRoot "install-services01-automation.sh"

Compress-Archive -Path (Join-Path $endpointPath "*") -DestinationPath $endpointZip -Force
Compress-Archive -Path (Join-Path $pluginPath "*") -DestinationPath $pluginZip -Force

function Escape-BashDoubleQuoted {
    param([string]$Value)

    $safe = [string]$Value
    $safe = $safe.Replace('\', '\\')
    $safe = $safe.Replace('"', '\"')
    $safe = $safe.Replace('$', '\$')
    $safe = $safe.Replace('`', '\`')
    return $safe
}

$remoteScript = @"
#!/usr/bin/env bash
set -euo pipefail

REMOTE_TEMP_PATH="__REMOTE_TEMP_PATH__"
REMOTE_INSTALL_PATH="__REMOTE_INSTALL_PATH__"
OST_DB_NAME="__OST_DB_NAME__"
OST_DB_USER="__OST_DB_USER__"
OST_DB_PASS="__OST_DB_PASS__"
BRIDGE_TOKEN="__BRIDGE_TOKEN__"
ENDPOINT_PORT="__ENDPOINT_PORT__"
API_CLIENT_IP="__API_CLIENT_IP__"
SKIP_PACKAGE_INSTALL="__SKIP_PACKAGE_INSTALL__"
SKIP_ENDPOINT="__SKIP_ENDPOINT__"
SKIP_PLUGIN="__SKIP_PLUGIN__"

sudo mkdir -p "${REMOTE_TEMP_PATH}" "${REMOTE_INSTALL_PATH}"

if [ "${SKIP_PACKAGE_INSTALL}" != "1" ]; then
  sudo apt update
  sudo DEBIAN_FRONTEND=noninteractive apt install -y software-properties-common ca-certificates lsb-release apt-transport-https unzip curl git rsync apache2 mariadb-server
  sudo add-apt-repository -y ppa:ondrej/php
  sudo apt update
  sudo DEBIAN_FRONTEND=noninteractive apt install -y php8.2 libapache2-mod-php8.2 php8.2-mysql php8.2-imap php8.2-apcu php8.2-intl php8.2-gd php8.2-xml php8.2-mbstring php8.2-zip php8.2-bcmath php8.2-cli php8.2-curl
  sudo phpenmod -v 8.2 imap
  sudo a2dismod php8.1 2>/dev/null || true
  sudo a2enmod php8.2 rewrite headers
  sudo systemctl enable --now apache2 mariadb
fi

sudo rm -rf /tmp/osticket-src
git clone --depth 1 https://github.com/osTicket/osTicket.git /tmp/osticket-src

sudo mkdir -p /var/www/html/osticket
sudo rsync -a --delete --exclude '.git' /tmp/osticket-src/ /var/www/html/osticket/
sudo cp /var/www/html/osticket/include/ost-sampleconfig.php /var/www/html/osticket/include/ost-config.php
sudo chown -R www-data:www-data /var/www/html/osticket
sudo chmod 0664 /var/www/html/osticket/include/ost-config.php

sudo tee /etc/apache2/conf-available/osticket.conf >/dev/null <<'APACHECONF'
<Directory /var/www/html/osticket>
    AllowOverride All
    Require all granted
</Directory>
APACHECONF

echo "*/5 * * * * www-data php /var/www/html/osticket/api/cron.php >/dev/null 2>&1" | sudo tee /etc/cron.d/osticket >/dev/null
sudo chmod 644 /etc/cron.d/osticket

sudo mysql <<SQL
CREATE DATABASE IF NOT EXISTS ${OST_DB_NAME} CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS '${OST_DB_USER}'@'localhost';
CREATE USER '${OST_DB_USER}'@'localhost' IDENTIFIED BY '${OST_DB_PASS}';
GRANT ALL PRIVILEGES ON ${OST_DB_NAME}.* TO '${OST_DB_USER}'@'localhost';
FLUSH PRIVILEGES;
SQL

if [ "${SKIP_ENDPOINT}" != "1" ]; then
  sudo mkdir -p "${REMOTE_INSTALL_PATH}/ticket-engine/osticket-automation-endpoint"
  sudo rm -rf "${REMOTE_INSTALL_PATH}/ticket-engine/osticket-automation-endpoint"/*
  sudo unzip -q -o "${REMOTE_TEMP_PATH}/endpoint.zip" -d "${REMOTE_INSTALL_PATH}/ticket-engine/osticket-automation-endpoint"

  sudo mkdir -p "${REMOTE_INSTALL_PATH}/ticket-engine/osticket-automation-endpoint/data"
  sudo chown -R www-data:www-data "${REMOTE_INSTALL_PATH}/ticket-engine/osticket-automation-endpoint"

  sudo tee /etc/systemd/system/bridge-automation-endpoint.service >/dev/null <<SERVICE
[Unit]
Description=SysAdmin Arena Bridge Automation Endpoint
After=network.target

[Service]
Type=simple
WorkingDirectory=${REMOTE_INSTALL_PATH}/ticket-engine/osticket-automation-endpoint
Environment=BRIDGE_AUTOMATION_TOKEN=${BRIDGE_TOKEN}
Environment=BRIDGE_ACTION_SQL_MODE=0
ExecStart=/usr/bin/php -S 0.0.0.0:${ENDPOINT_PORT} ${REMOTE_INSTALL_PATH}/ticket-engine/osticket-automation-endpoint/index.php
Restart=always
RestartSec=2
User=www-data
Group=www-data

[Install]
WantedBy=multi-user.target
SERVICE

  sudo systemctl daemon-reload
  sudo systemctl enable --now bridge-automation-endpoint
fi

if [ "${SKIP_PLUGIN}" != "1" ]; then
  sudo rm -rf /tmp/bridge-automation-plugin
  sudo mkdir -p /tmp/bridge-automation-plugin
  sudo unzip -q -o "${REMOTE_TEMP_PATH}/plugin.zip" -d /tmp/bridge-automation-plugin
  sudo mkdir -p /var/www/html/osticket/include/plugins/bridge-automation
  sudo rsync -a --delete /tmp/bridge-automation-plugin/ /var/www/html/osticket/include/plugins/bridge-automation/
  sudo chown -R www-data:www-data /var/www/html/osticket/include/plugins/bridge-automation
fi

sudo tee /etc/apache2/conf-available/bridge-automation.conf >/dev/null <<APENV
SetEnv BRIDGE_AUTOMATION_URL "http://127.0.0.1:${ENDPOINT_PORT}/bridge/v1"
SetEnv BRIDGE_AUTOMATION_TOKEN "${BRIDGE_TOKEN}"
SetEnv BRIDGE_HINT_COMMAND_REGEX "^(?:/hint|hint)(?:\\s+[0-9]+)?$"
SetEnv BRIDGE_AUTOMATION_DEBUG "0"
APENV

sudo a2enconf osticket bridge-automation
sudo systemctl restart apache2

if [ -n "${API_CLIENT_IP}" ]; then
  echo "ACTION: Add osTicket API key source IP ${API_CLIENT_IP} in Admin Panel > Manage > API."
fi

echo "SERVICES01 automation complete."
echo "NEXT: Complete osTicket web installer at http://$(hostname -I | awk '{print $1}')/osticket/setup/"
echo "NEXT: Enable Bridge Automation plugin in osTicket Admin > Manage > Plugins."
echo "NEXT: Run Test-Services01Readiness.ps1 after wizard/plugin/API setup to verify readiness and apply lock-down."
echo "NEXT: Optional auto-remediation: Test-Services01Readiness.ps1 -AutoRegisterPlugin -AutoEnablePlugin -AutoProvisionApiKey"
echo "NEXT: Optional strict probe: add -RunEventIngestProbe -RequireEventIngestRoundTrip"
"@

$replacements = @{
    "__REMOTE_TEMP_PATH__" = $RemoteTempPath
    "__REMOTE_INSTALL_PATH__" = $RemoteInstallPath
    "__OST_DB_NAME__" = $OsTicketDbName
    "__OST_DB_USER__" = $OsTicketDbUser
    "__OST_DB_PASS__" = $OsTicketDbPassword
    "__BRIDGE_TOKEN__" = $BridgeAutomationToken
    "__ENDPOINT_PORT__" = [string]$BridgeEndpointPort
    "__API_CLIENT_IP__" = $ApiClientIp
    "__SKIP_PACKAGE_INSTALL__" = (if ($SkipPackageInstall) { "1" } else { "0" })
    "__SKIP_ENDPOINT__" = (if ($SkipEndpoint) { "1" } else { "0" })
    "__SKIP_PLUGIN__" = (if ($SkipPlugin) { "1" } else { "0" })
}

foreach ($key in $replacements.Keys) {
    $safeValue = Escape-BashDoubleQuoted -Value ([string]$replacements[$key])
    $remoteScript = $remoteScript.Replace($key, $safeValue)
}

Set-Content -Path $remoteScriptLocal -Value $remoteScript -NoNewline

$remoteTarget = "$ServicesUser@$ServicesHost"

& ssh $remoteTarget "mkdir -p $RemoteTempPath"
if ($LASTEXITCODE -ne 0) {
    throw "Failed to create remote temp path via ssh on $remoteTarget"
}

foreach ($file in @($endpointZip, $pluginZip, $remoteScriptLocal)) {
    & scp $file "$remoteTarget`:$RemoteTempPath/"
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to copy file to remote host: $file"
    }
}

$remoteScriptPath = "$RemoteTempPath/install-services01-automation.sh"
& ssh $remoteTarget "chmod +x $remoteScriptPath ; bash $remoteScriptPath"
if ($LASTEXITCODE -ne 0) {
    throw "Remote installer failed on $remoteTarget"
}

$result = [pscustomobject]@{
    completedAt = (Get-Date).ToString("s")
    servicesHost = $ServicesHost
    servicesUser = $ServicesUser
    remoteInstallPath = $RemoteInstallPath
    endpointPort = $BridgeEndpointPort
    bridgeAutomationToken = $BridgeAutomationToken
    osTicketDbName = $OsTicketDbName
    osTicketDbUser = $OsTicketDbUser
    next = @(
        "Complete osTicket setup wizard at http://$ServicesHost/osticket/setup/",
        "Enable Bridge Automation plugin in osTicket Admin > Manage > Plugins.",
        "Run Test-Services01Readiness.ps1 with -ApplyLockdown after wizard/plugin/API key setup.",
        "Optional: use Test-Services01Readiness.ps1 with -AutoRegisterPlugin -AutoEnablePlugin -AutoProvisionApiKey to reduce manual steps.",
        "Optional: add -RunEventIngestProbe -RequireEventIngestRoundTrip for strict endpoint event path validation.",
        "Set OsTicketAutomationUrl to http://${ServicesHost}:$BridgeEndpointPort/bridge/v1 in config.ps1 if needed.",
        "Run Finalize-TicketReady.ps1 from CLIENT01 for final readiness verification."
    )
}

Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue

if ($AsJson) {
    $result | ConvertTo-Json -Depth 10
} else {
    $result
}
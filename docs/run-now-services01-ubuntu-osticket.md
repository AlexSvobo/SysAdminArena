# Run Now: SERVICES01 Ubuntu + osTicket Setup

Use this from the SERVICES01 Ubuntu console after OS install.

## 1) Identify NIC names

Run:

bash
ip -br a
ip route

Interpretation:
- NAT interface is the one carrying the default route.
- Host-only interface is the second interface (same lab network as DC01/MEMBERSRV01).

Set variables (replace names if needed):

bash
NAT_IF=$(ip route | awk '/default/ {print $5; exit}')
HOSTONLY_IF=$(ls /sys/class/net | awk -v nat="$NAT_IF" '$0 != "lo" && $0 != nat {print; exit}')
echo "NAT_IF=$NAT_IF"
echo "HOSTONLY_IF=$HOSTONLY_IF"

if [ -z "$HOSTONLY_IF" ]; then
  echo "Could not auto-detect host-only NIC. Run: ip -br a"
  echo "Then set HOSTONLY_IF manually, for example: HOSTONLY_IF=enp0s8"
fi

## 2) Configure static lab IP on host-only NIC

Run:

bash
sudo mkdir -p /etc/netplan/backup
for f in /etc/netplan/*.yaml; do [ -f "$f" ] && sudo cp "$f" /etc/netplan/backup/; done
sudo tee /etc/netplan/01-services01.yaml >/dev/null <<EOF
network:
  version: 2
  renderer: networkd
  ethernets:
    ${NAT_IF}:
      dhcp4: true
    ${HOSTONLY_IF}:
      dhcp4: false
      addresses:
        - 192.168.100.60/24
      nameservers:
        addresses:
          - 192.168.100.10
          - 1.1.1.1
EOF
sudo chmod 600 /etc/netplan/01-services01.yaml
sudo netplan generate
sudo netplan apply

# Keep only this netplan file active to avoid merged DHCP config from installer defaults.
for f in /etc/netplan/*.yaml; do
  [ "$f" = "/etc/netplan/01-services01.yaml" ] || sudo mv "$f" /etc/netplan/backup/
done

# IMPORTANT: flush host-only NIC (HOSTONLY_IF), not NAT_IF.
sudo ip addr flush dev ${HOSTONLY_IF}
sudo ip route del default via 192.168.100.1 dev ${HOSTONLY_IF} 2>/dev/null || true
sudo netplan generate
sudo netplan apply

# "Cannot call Open vSwitch" warning can be ignored when Open vSwitch is not used.

If netplan reports "expected mapping (check indentation)", inspect the file and rewrite it using spaces (not tabs):

bash
sudo sed -n '1,120p' /etc/netplan/01-services01.yaml

Validate:

bash
ip -br a
ip route
ping -c 2 192.168.100.10
ping -c 2 192.168.100.20

If enp0s3 still shows an extra DHCP address (for example 192.168.100.100) or a default route via 192.168.100.1, run this recovery block:

bash
sudo mkdir -p /etc/cloud/cloud.cfg.d
echo 'network: {config: disabled}' | sudo tee /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg >/dev/null

sudo tee /etc/netplan/01-services01.yaml >/dev/null <<'EOF'
network:
  version: 2
  renderer: networkd
  ethernets:
    enp0s8:
      dhcp4: true
    enp0s3:
      dhcp4: false
      dhcp6: false
      addresses:
        - 192.168.100.60/24
      nameservers:
        addresses:
          - 192.168.100.10
          - 1.1.1.1
EOF

sudo chmod 600 /etc/netplan/01-services01.yaml
sudo pkill -f 'dhclient.*enp0s3' || true
sudo ip addr flush dev enp0s3
sudo ip route del default via 192.168.100.1 dev enp0s3 2>/dev/null || true
sudo systemctl restart systemd-networkd || true
sudo netplan generate
sudo netplan apply

ip -br a
ip route

If DHCP still reappears on enp0s3 after the recovery block, force a clean network source and reboot once:

bash
sudo mkdir -p /etc/netplan/backup
for f in /etc/netplan/*.yaml; do
  sudo mv "$f" /etc/netplan/backup/
done

echo 'network: {config: disabled}' | sudo tee /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg >/dev/null

sudo tee /etc/netplan/01-services01.yaml >/dev/null <<'EOF'
network:
  version: 2
  renderer: networkd
  ethernets:
    enp0s8:
      dhcp4: true
    enp0s3:
      dhcp4: false
      dhcp6: false
      addresses:
        - 192.168.100.60/24
      nameservers:
        addresses:
          - 192.168.100.10
          - 1.1.1.1
EOF

sudo chmod 600 /etc/netplan/01-services01.yaml
sudo rm -f /run/netplan/*.yaml
sudo netplan generate
sudo reboot

After reboot verify:

bash
ip -br a
ip route

## 3) Set hostname

bash
sudo hostnamectl set-hostname SERVICES01
if ! grep -qi "services01" /etc/hosts; then
  echo "192.168.100.60 SERVICES01 services01.corp.lab" | sudo tee -a /etc/hosts
fi

## 4) Install LAMP dependencies for osTicket

bash
sudo apt update
sudo DEBIAN_FRONTEND=noninteractive apt install -y software-properties-common ca-certificates lsb-release apt-transport-https
sudo add-apt-repository -y ppa:ondrej/php
sudo apt update
sudo DEBIAN_FRONTEND=noninteractive apt install -y apache2 mariadb-server unzip curl git rsync
sudo DEBIAN_FRONTEND=noninteractive apt install -y php8.2 libapache2-mod-php8.2 php8.2-mysql php8.2-imap php8.2-apcu php8.2-intl php8.2-gd php8.2-xml php8.2-mbstring php8.2-zip php8.2-bcmath php8.2-cli php8.2-curl
sudo phpenmod -v 8.2 imap
sudo a2dismod php8.1 2>/dev/null || true
sudo a2enmod php8.2
sudo update-alternatives --set php /usr/bin/php8.2
sudo a2enmod rewrite headers
sudo systemctl enable --now apache2 mariadb

Validate PHP runtime:

bash
php -v
php -m | grep -E 'mysqli|imap|apcu|intl|gd|xml|mbstring|zip|bcmath|curl'

## 5) Create osTicket database

bash
read -s -p "Set DB password for osticket user: " DB_PASS; echo
sudo mysql <<SQL
CREATE DATABASE IF NOT EXISTS osticket CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'osticket'@'localhost';
CREATE USER 'osticket'@'localhost' IDENTIFIED BY '${DB_PASS}';
GRANT ALL PRIVILEGES ON osticket.* TO 'osticket'@'localhost';
FLUSH PRIVILEGES;
SQL

## 6) Deploy osTicket files

bash
sudo rm -rf /tmp/osticket-src
git clone --depth 1 https://github.com/osTicket/osTicket.git /tmp/osticket-src
sudo mkdir -p /var/www/html/osticket
sudo rsync -a --delete --exclude '.git' /tmp/osticket-src/ /var/www/html/osticket/
sudo cp /var/www/html/osticket/include/ost-sampleconfig.php /var/www/html/osticket/include/ost-config.php
sudo chown -R www-data:www-data /var/www/html/osticket
sudo chmod 0664 /var/www/html/osticket/include/ost-config.php

## 7) Configure Apache access and cron

bash
sudo tee /etc/apache2/conf-available/osticket.conf >/dev/null <<'EOF'
<Directory /var/www/html/osticket>
    AllowOverride All
    Require all granted
</Directory>
EOF
sudo a2enconf osticket
echo "*/5 * * * * www-data php /var/www/html/osticket/api/cron.php >/dev/null 2>&1" | sudo tee /etc/cron.d/osticket
sudo chmod 644 /etc/cron.d/osticket
sudo systemctl restart apache2

## 8) Validate local web service

bash
sudo ss -ltnp | grep ':80 '
curl -I http://127.0.0.1/osticket/ | head -n 1
hostname -I

Expected:
- Apache listening on port 80
- HTTP response line present
- 192.168.100.60 appears in IP list

## 9) Complete osTicket web installer from CLIENT01

Open in CLIENT01 browser:
- http://192.168.100.60/osticket/setup/

Use DB settings:
- Database: osticket
- User: osticket
- Password: value used for DB_PASS
- Host: localhost

Create admin account in installer.

## 10) Lock down after installer

bash
sudo chmod 0644 /var/www/html/osticket/include/ost-config.php
sudo rm -rf /var/www/html/osticket/setup

## 11) Configure API key in osTicket

From osTicket Admin panel:
- Admin Panel > Manage > API > Add New API Key
- Set source IP to CLIENT01 IP (example: 192.168.100.101)
- Enable key and copy it

## 12) Final bridge checks from CLIENT01

powershell
Test-NetConnection 192.168.100.60 -Port 80
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeState.ps1 -Action summary
powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ticket-engine\bridge\Invoke-BridgeQueueRefill.ps1 -TargetActive 1

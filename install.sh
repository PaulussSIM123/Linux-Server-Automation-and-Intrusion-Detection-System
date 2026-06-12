#!/bin/bash
# ============================================================
#  Linux Server Automation & IDS - Full Auto Install Script
#  Target OS : Ubuntu Server 22.04 LTS
#  Author    : github.com/PaulussSIM123
#  Usage     : sudo bash install.sh
# ============================================================

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

LOG_FILE="/var/log/ids-install.log"
IFACE=$(ip route | grep default | awk '{print $5}' | head -1)
SERVER_IP=$(hostname -I | awk '{print $1}')

log()  { echo -e "${GREEN}[OK]${NC} $1" | tee -a "$LOG_FILE"; }
warn() { echo -e "${YELLOW}[!!]${NC} $1" | tee -a "$LOG_FILE"; }
info() { echo -e "${CYAN}[..] $1${NC}" | tee -a "$LOG_FILE"; }
err()  { echo -e "${RED}[ERR]${NC} $1" | tee -a "$LOG_FILE"; exit 1; }
section() {
  echo "" | tee -a "$LOG_FILE"
  echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}" | tee -a "$LOG_FILE"
  echo -e "${BLUE}  $1${NC}" | tee -a "$LOG_FILE"
  echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}" | tee -a "$LOG_FILE"
}

# ── Root check ────────────────────────────────────────────
if [[ $EUID -ne 0 ]]; then
  err "Jalankan script ini sebagai root: sudo bash install.sh"
fi

# ── Banner ────────────────────────────────────────────────
clear
echo -e "${BLUE}"
cat << 'BANNER'
  ██╗██████╗ ███████╗    ██╗      █████╗ ██████╗
  ██║██╔══██╗██╔════╝    ██║     ██╔══██╗██╔══██╗
  ██║██║  ██║███████╗    ██║     ███████║██████╔╝
  ██║██║  ██║╚════██║    ██║     ██╔══██║██╔══██╗
  ██║██████╔╝███████║    ███████╗██║  ██║██████╔╝
  ╚═╝╚═════╝ ╚══════╝    ╚══════╝╚═╝  ╚═╝╚═════╝
  Linux Server Automation & Intrusion Detection
BANNER
echo -e "${NC}"
echo -e "  Server IP  : ${GREEN}$SERVER_IP${NC}"
echo -e "  Interface  : ${GREEN}$IFACE${NC}"
echo -e "  Log file   : ${GREEN}$LOG_FILE${NC}"
echo ""
read -rp "  Lanjutkan instalasi? (y/n): " CONFIRM
[[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]] && echo "Dibatalkan." && exit 0

# ── Telegram Bot (opsional) ───────────────────────────────
echo ""
read -rp "  Setup Telegram alert? (y/n): " USE_TG
if [[ "$USE_TG" == "y" || "$USE_TG" == "Y" ]]; then
  read -rp "  Masukkan BOT_TOKEN Telegram: " TG_TOKEN
  read -rp "  Masukkan CHAT_ID Telegram  : " TG_CHATID
fi

echo "" | tee -a "$LOG_FILE"
date | tee -a "$LOG_FILE"

# ════════════════════════════════════════════════════════════
section "FASE 1 — Update Sistem & Paket Dasar"
# ════════════════════════════════════════════════════════════
info "Update apt dan upgrade sistem..."
apt-get update -y >> "$LOG_FILE" 2>&1
apt-get upgrade -y >> "$LOG_FILE" 2>&1

info "Install paket dasar..."
apt-get install -y \
  curl wget git vim net-tools htop unzip \
  build-essential libpcap-dev libpcre3-dev \
  libdumbnet-dev bison flex zlib1g-dev \
  liblzma-dev openssl libssl-dev \
  auditd audispd-plugins \
  rsyslog logwatch \
  python3 python3-pip \
  >> "$LOG_FILE" 2>&1
log "Paket dasar terinstall"

# ════════════════════════════════════════════════════════════
section "FASE 2 — Konfigurasi Firewall (UFW)"
# ════════════════════════════════════════════════════════════
info "Setup UFW firewall..."
ufw --force reset >> "$LOG_FILE" 2>&1
ufw default deny incoming >> "$LOG_FILE" 2>&1
ufw default allow outgoing >> "$LOG_FILE" 2>&1
ufw allow 22/tcp   comment 'SSH'       >> "$LOG_FILE" 2>&1
ufw allow 80/tcp   comment 'HTTP'      >> "$LOG_FILE" 2>&1
ufw allow 443/tcp  comment 'HTTPS'     >> "$LOG_FILE" 2>&1
ufw allow 3000/tcp comment 'Grafana'   >> "$LOG_FILE" 2>&1
ufw allow 9090/tcp comment 'Prometheus'>> "$LOG_FILE" 2>&1
ufw --force enable >> "$LOG_FILE" 2>&1
log "UFW firewall aktif"

# ════════════════════════════════════════════════════════════
section "FASE 3 — Install Fail2Ban"
# ════════════════════════════════════════════════════════════
info "Install Fail2Ban..."
apt-get install -y fail2ban >> "$LOG_FILE" 2>&1

cat > /etc/fail2ban/jail.local << 'F2B'
[DEFAULT]
bantime  = 3600
findtime = 600
maxretry = 5
backend  = systemd

[sshd]
enabled  = true
port     = ssh
logpath  = %(sshd_log)s
maxretry = 3
bantime  = 7200

[http-auth]
enabled  = true
port     = http,https
logpath  = %(apache_error_log)s
maxretry = 5
F2B

systemctl enable fail2ban >> "$LOG_FILE" 2>&1
systemctl restart fail2ban >> "$LOG_FILE" 2>&1
log "Fail2Ban aktif — max 3x SSH gagal = ban 2 jam"

# ════════════════════════════════════════════════════════════
section "FASE 4 — Install Snort 3 (IDS)"
# ════════════════════════════════════════════════════════════
info "Install Snort 3 via apt..."
apt-get install -y snort >> "$LOG_FILE" 2>&1 || {
  warn "Snort tidak tersedia via apt, install manual..."
  apt-get install -y snort3 >> "$LOG_FILE" 2>&1 || warn "Snort skip, install manual nanti"
}

# Buat direktori rules custom
mkdir -p /etc/snort/rules
mkdir -p /var/log/snort

# Custom rules untuk deteksi serangan umum
cat > /etc/snort/rules/local.rules << 'RULES'
# ── Port Scan Detection ──────────────────────────────────
alert tcp any any -> $HOME_NET any (msg:"PORT SCAN detected"; flags:S; threshold:type threshold, track by_src, count 20, seconds 5; sid:1000001; rev:1;)

# ── SSH Brute Force ──────────────────────────────────────
alert tcp any any -> $HOME_NET 22 (msg:"SSH BRUTE FORCE attempt"; flow:to_server,established; content:"SSH"; threshold:type threshold, track by_src, count 5, seconds 60; sid:1000002; rev:1;)

# ── Nmap SYN Scan ────────────────────────────────────────
alert tcp any any -> $HOME_NET any (msg:"NMAP SYN SCAN detected"; flags:S; threshold:type both, track by_src, count 30, seconds 10; sid:1000003; rev:1;)

# ── Ping Flood / ICMP DoS ────────────────────────────────
alert icmp any any -> $HOME_NET any (msg:"ICMP FLOOD detected"; threshold:type threshold, track by_src, count 50, seconds 5; sid:1000004; rev:1;)

# ── FTP Brute Force ──────────────────────────────────────
alert tcp any any -> $HOME_NET 21 (msg:"FTP BRUTE FORCE"; flow:to_server,established; content:"PASS"; threshold:type threshold, track by_src, count 5, seconds 60; sid:1000005; rev:1;)

# ── HTTP Scan ────────────────────────────────────────────
alert tcp any any -> $HOME_NET 80 (msg:"HTTP DIRECTORY SCAN"; flow:to_server,established; content:"GET"; http_method; threshold:type threshold, track by_src, count 50, seconds 10; sid:1000006; rev:1;)
RULES

log "Snort rules custom dibuat di /etc/snort/rules/local.rules"

# ════════════════════════════════════════════════════════════
section "FASE 5 — Install Prometheus"
# ════════════════════════════════════════════════════════════
info "Download dan install Prometheus..."
PROM_VER="2.51.2"
cd /tmp
wget -q "https://github.com/prometheus/prometheus/releases/download/v${PROM_VER}/prometheus-${PROM_VER}.linux-amd64.tar.gz" -O prometheus.tar.gz >> "$LOG_FILE" 2>&1
tar xf prometheus.tar.gz >> "$LOG_FILE" 2>&1
cd "prometheus-${PROM_VER}.linux-amd64"
mv prometheus promtool /usr/local/bin/ >> "$LOG_FILE" 2>&1
mkdir -p /etc/prometheus /var/lib/prometheus
mv prometheus.yml /etc/prometheus/ >> "$LOG_FILE" 2>&1
cd /tmp && rm -rf prometheus*

# Prometheus config
cat > /etc/prometheus/prometheus.yml << 'PROMCFG'
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: 'prometheus'
    static_configs:
      - targets: ['localhost:9090']

  - job_name: 'node_exporter'
    static_configs:
      - targets: ['localhost:9100']
PROMCFG

# Prometheus systemd service
cat > /etc/systemd/system/prometheus.service << 'PROMSVC'
[Unit]
Description=Prometheus Monitoring
After=network.target

[Service]
User=root
ExecStart=/usr/local/bin/prometheus \
  --config.file=/etc/prometheus/prometheus.yml \
  --storage.tsdb.path=/var/lib/prometheus \
  --web.listen-address=0.0.0.0:9090
Restart=always

[Install]
WantedBy=multi-user.target
PROMSVC

# Node Exporter (metrik OS)
info "Install Node Exporter..."
NODE_VER="1.7.0"
wget -q "https://github.com/prometheus/node_exporter/releases/download/v${NODE_VER}/node_exporter-${NODE_VER}.linux-amd64.tar.gz" -O /tmp/node_exp.tar.gz >> "$LOG_FILE" 2>&1
tar xf /tmp/node_exp.tar.gz -C /tmp >> "$LOG_FILE" 2>&1
mv "/tmp/node_exporter-${NODE_VER}.linux-amd64/node_exporter" /usr/local/bin/ >> "$LOG_FILE" 2>&1

cat > /etc/systemd/system/node_exporter.service << 'NODESVC'
[Unit]
Description=Node Exporter
After=network.target

[Service]
User=root
ExecStart=/usr/local/bin/node_exporter
Restart=always

[Install]
WantedBy=multi-user.target
NODESVC

systemctl daemon-reload >> "$LOG_FILE" 2>&1
systemctl enable prometheus node_exporter >> "$LOG_FILE" 2>&1
systemctl start prometheus node_exporter >> "$LOG_FILE" 2>&1
log "Prometheus :9090 dan Node Exporter :9100 aktif"

# ════════════════════════════════════════════════════════════
section "FASE 6 — Install Grafana"
# ════════════════════════════════════════════════════════════
info "Install Grafana..."
apt-get install -y apt-transport-https software-properties-common >> "$LOG_FILE" 2>&1
wget -q -O /usr/share/keyrings/grafana.key https://apt.grafana.com/gpg.key >> "$LOG_FILE" 2>&1
echo "deb [signed-by=/usr/share/keyrings/grafana.key] https://apt.grafana.com stable main" \
  > /etc/apt/sources.list.d/grafana.list
apt-get update -y >> "$LOG_FILE" 2>&1
apt-get install -y grafana >> "$LOG_FILE" 2>&1
systemctl enable grafana-server >> "$LOG_FILE" 2>&1
systemctl start grafana-server >> "$LOG_FILE" 2>&1
log "Grafana aktif di port 3000 (admin/admin)"

# ════════════════════════════════════════════════════════════
section "FASE 7 — Setup Auditd & Logging"
# ════════════════════════════════════════════════════════════
info "Konfigurasi auditd rules..."
cat > /etc/audit/rules.d/ids-audit.rules << 'AUDITRULES'
# Monitor login dan autentikasi
-w /var/log/auth.log -p rwa -k auth_log
-w /etc/passwd -p wa -k passwd_change
-w /etc/shadow -p wa -k shadow_change
-w /etc/sudoers -p wa -k sudoers_change

# Monitor perintah berbahaya
-a always,exit -F arch=b64 -S execve -F path=/bin/nc -k netcat_use
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/nmap -k nmap_use
-a always,exit -F arch=b64 -S execve -F path=/bin/bash -F uid=0 -k root_shell

# Monitor perubahan file sistem kritis
-w /etc/crontab -p wa -k cron_change
-w /etc/ssh/sshd_config -p wa -k ssh_config_change
-w /var/spool/cron -p wa -k cron_change
AUDITRULES

systemctl enable auditd >> "$LOG_FILE" 2>&1
systemctl restart auditd >> "$LOG_FILE" 2>&1
log "Auditd aktif dengan custom rules"

# ════════════════════════════════════════════════════════════
section "FASE 8 — Automation Scripts"
# ════════════════════════════════════════════════════════════
mkdir -p /opt/ids-automation

# Script 1: Health check harian
cat > /opt/ids-automation/health-check.sh << 'HC'
#!/bin/bash
DATE=$(date '+%Y-%m-%d %H:%M:%S')
CPU=$(top -bn1 | grep "Cpu(s)" | awk '{print $2}' | cut -d. -f1)
RAM=$(free | awk '/Mem/{printf("%.0f"), $3/$2*100}')
DISK=$(df / | awk 'NR==2{print $5}' | tr -d '%')
FAIL2BAN_BANS=$(fail2ban-client status sshd 2>/dev/null | grep "Banned IP" | awk '{print $NF}')
SNORT_ALERTS=$(wc -l < /var/log/snort/alert 2>/dev/null || echo 0)

REPORT="[$DATE] Health Check
CPU Usage   : ${CPU}%
RAM Usage   : ${RAM}%
Disk Usage  : ${DISK}%
F2B Bans    : $FAIL2BAN_BANS
Snort Alerts: $SNORT_ALERTS"

echo "$REPORT" >> /var/log/ids-health.log

# Alert jika ada resource kritis
if [[ $CPU -gt 90 || $RAM -gt 90 || $DISK -gt 85 ]]; then
  echo "[ALERT] $DATE - Resource kritis! CPU:${CPU}% RAM:${RAM}% DISK:${DISK}%" >> /var/log/ids-health.log
fi
HC
chmod +x /opt/ids-automation/health-check.sh

# Script 2: Monitor log intrusi real-time
cat > /opt/ids-automation/watch-intrusion.sh << 'WI'
#!/bin/bash
# Jalankan: bash /opt/ids-automation/watch-intrusion.sh
echo "=== Monitoring Intrusi Real-Time ==="
echo "Tekan Ctrl+C untuk berhenti"
echo ""
tail -f /var/log/auth.log | grep --line-buffered -E \
  "Failed password|Invalid user|BREAK-IN|authentication failure|sshd.*error" \
  | while read LINE; do
    TIMESTAMP=$(date '+%H:%M:%S')
    echo "[$TIMESTAMP] ALERT: $LINE"
  done
WI
chmod +x /opt/ids-automation/watch-intrusion.sh

# Script 3: Laporan harian
cat > /opt/ids-automation/daily-report.sh << 'DR'
#!/bin/bash
DATE=$(date '+%Y-%m-%d')
REPORT_FILE="/var/log/ids-report-${DATE}.txt"

echo "========================================" > "$REPORT_FILE"
echo " IDS Daily Report - $DATE" >> "$REPORT_FILE"
echo "========================================" >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"

echo "[ SSH Failed Logins ]" >> "$REPORT_FILE"
grep "Failed password" /var/log/auth.log | grep "$DATE" | \
  awk '{print $11}' | sort | uniq -c | sort -rn | head -10 >> "$REPORT_FILE"

echo "" >> "$REPORT_FILE"
echo "[ Banned IPs by Fail2Ban ]" >> "$REPORT_FILE"
fail2ban-client status sshd 2>/dev/null >> "$REPORT_FILE"

echo "" >> "$REPORT_FILE"
echo "[ Snort Alerts Today ]" >> "$REPORT_FILE"
grep "$DATE" /var/log/snort/alert 2>/dev/null | tail -20 >> "$REPORT_FILE"

echo "" >> "$REPORT_FILE"
echo "[ Top Attacker IPs ]" >> "$REPORT_FILE"
grep "Failed password" /var/log/auth.log | grep "$DATE" | \
  grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | sort | uniq -c | sort -rn | head -10 >> "$REPORT_FILE"

cat "$REPORT_FILE"
DR
chmod +x /opt/ids-automation/daily-report.sh

log "Automation scripts dibuat di /opt/ids-automation/"

# ════════════════════════════════════════════════════════════
section "FASE 9 — Telegram Alert Bot"
# ════════════════════════════════════════════════════════════
if [[ -n "$TG_TOKEN" && -n "$TG_CHATID" ]]; then
  cat > /opt/ids-automation/telegram-alert.sh << TGSCRIPT
#!/bin/bash
BOT_TOKEN="${TG_TOKEN}"
CHAT_ID="${TG_CHATID}"

send_alert() {
  local MESSAGE="\$1"
  curl -s -X POST "https://api.telegram.org/bot\${BOT_TOKEN}/sendMessage" \\
    -d "chat_id=\${CHAT_ID}" \\
    -d "text=\${MESSAGE}" \\
    -d "parse_mode=Markdown" > /dev/null
}

# Monitor dan kirim alert
tail -F /var/log/auth.log | grep --line-buffered "Failed password" | while read LINE; do
  IP=\$(echo "\$LINE" | grep -oE '([0-9]{1,3}\\.){3}[0-9]{1,3}')
  USER=\$(echo "\$LINE" | grep -oP '(?<=for )\S+')
  TIME=\$(date '+%Y-%m-%d %H:%M:%S')
  send_alert "*[IDS ALERT]* SSH Brute Force!\\nIP: \`\${IP}\`\\nUser: \`\${USER}\`\\nWaktu: \${TIME}\\nServer: \$(hostname)"
done
TGSCRIPT
  chmod +x /opt/ids-automation/telegram-alert.sh

  # Jalankan sebagai service
  cat > /etc/systemd/system/telegram-alert.service << TGSVC
[Unit]
Description=IDS Telegram Alert Bot
After=network.target

[Service]
ExecStart=/bin/bash /opt/ids-automation/telegram-alert.sh
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
TGSVC

  systemctl daemon-reload >> "$LOG_FILE" 2>&1
  systemctl enable telegram-alert >> "$LOG_FILE" 2>&1
  systemctl start telegram-alert >> "$LOG_FILE" 2>&1
  log "Telegram alert bot aktif"
else
  warn "Telegram bot dilewati (tidak ada token)"
fi

# ════════════════════════════════════════════════════════════
section "FASE 10 — Cron Jobs Otomatis"
# ════════════════════════════════════════════════════════════
crontab -l 2>/dev/null > /tmp/crontab_backup || true
cat >> /tmp/crontab_backup << 'CRON'
# IDS Lab - Cron Jobs
*/5 * * * *  /opt/ids-automation/health-check.sh >> /var/log/ids-health.log 2>&1
0   6 * * *  /opt/ids-automation/daily-report.sh >> /var/log/ids-daily.log 2>&1
0   2 * * *  apt-get -y upgrade >> /var/log/ids-update.log 2>&1
0   3 * * *  find /var/log -name "*.log" -mtime +30 -delete 2>/dev/null
CRON
crontab /tmp/crontab_backup
log "Cron jobs terpasang"

# ════════════════════════════════════════════════════════════
section "SELESAI — Ringkasan Instalasi"
# ════════════════════════════════════════════════════════════
echo ""
echo -e "${GREEN}╔══════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║          INSTALASI BERHASIL SELESAI              ║${NC}"
echo -e "${GREEN}╚══════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "  ${CYAN}Dashboard & Akses:${NC}"
echo -e "  Grafana     → ${GREEN}http://$SERVER_IP:3000${NC}  (admin / admin)"
echo -e "  Prometheus  → ${GREEN}http://$SERVER_IP:9090${NC}"
echo ""
echo -e "  ${CYAN}Tools yang Terinstall:${NC}"
echo -e "  ${GREEN}✓${NC} UFW Firewall"
echo -e "  ${GREEN}✓${NC} Fail2Ban (SSH brute force protection)"
echo -e "  ${GREEN}✓${NC} Snort IDS + Custom Rules"
echo -e "  ${GREEN}✓${NC} Prometheus + Node Exporter"
echo -e "  ${GREEN}✓${NC} Grafana Dashboard"
echo -e "  ${GREEN}✓${NC} Auditd (system call monitoring)"
echo -e "  ${GREEN}✓${NC} Automation scripts di /opt/ids-automation/"
echo -e "  ${GREEN}✓${NC} Cron jobs terjadwal"
[[ -n "$TG_TOKEN" ]] && echo -e "  ${GREEN}✓${NC} Telegram Alert Bot"
echo ""
echo -e "  ${CYAN}Langkah Selanjutnya:${NC}"
echo -e "  1. Buka Grafana dan tambahkan Prometheus sebagai datasource"
echo -e "  2. Jalankan: ${YELLOW}bash /opt/ids-automation/watch-intrusion.sh${NC}"
echo -e "  3. Dari Kali Linux, coba: ${YELLOW}nmap -sS $SERVER_IP${NC}"
echo -e "  4. Cek laporan: ${YELLOW}bash /opt/ids-automation/daily-report.sh${NC}"
echo ""
echo -e "  Log instalasi lengkap: ${GREEN}$LOG_FILE${NC}"
echo ""

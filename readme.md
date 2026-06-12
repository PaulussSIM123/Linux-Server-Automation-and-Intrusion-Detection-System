# Linux Server Automation & IDS — Install Script

## Cara Pakai

```bash
# 1. Download script ke Ubuntu Server
wget https://raw.githubusercontent.com/PaulussSIM123/Linux-Server-Automation-and-Intrusion-Detection-System/main/install.sh

# 2. Beri izin eksekusi
chmod +x install.sh

# 3. Jalankan sebagai root
sudo bash install.sh
```

## Yang Diinstall Otomatis

| Komponen | Fungsi |
|---|---|
| UFW | Firewall rules |
| Fail2Ban | Auto-ban brute force |
| Snort | Network IDS |
| Auditd | System call monitoring |
| Prometheus | Metrics collector |
| Node Exporter | OS metrics |
| Grafana | Dashboard visualisasi |
| Telegram Bot | Alert real-time (opsional) |

## Akses Dashboard

- Grafana    : `http://<SERVER_IP>:3000` — login: admin / admin
- Prometheus : `http://<SERVER_IP>:9090`

## Automation Scripts

| Script | Fungsi |
|---|---|
| `/opt/ids-automation/health-check.sh` | Cek CPU/RAM/disk setiap 5 menit |
| `/opt/ids-automation/watch-intrusion.sh` | Monitor log intrusi real-time |
| `/opt/ids-automation/daily-report.sh` | Laporan harian serangan |
| `/opt/ids-automation/telegram-alert.sh` | Kirim alert ke Telegram |

## Test dari Kali Linux

```bash
# Port scan
nmap -sS <SERVER_IP>

# SSH brute force (simulasi)
hydra -l root -P /usr/share/wordlists/rockyou.txt ssh://<SERVER_IP>

# Ping flood
hping3 -S --flood <SERVER_IP>
```

## Cek Hasil di Ubuntu Server

```bash
# Lihat IP yang diblokir Fail2Ban
sudo fail2ban-client status sshd

# Lihat alert Snort
tail -f /var/log/snort/alert

# Laporan harian
bash /opt/ids-automation/daily-report.sh
```

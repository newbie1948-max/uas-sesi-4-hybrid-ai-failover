#!/usr/bin/env bash
# ==============================================================================
# Skrip 4 (Azure VPS): Setup Swap 2 GB Permanen, UFW, SSL Self-Signed, Basic Auth,
#                      & SSH Hardening Drop-in
#
# Jalankan dari root folder repository pada VM Azure:
#   chmod +x scripts/azure_setup_swap_and_security.sh
#   sudo ./scripts/azure_setup_swap_and_security.sh <AZURE_DOMAIN> <ADMIN_USER>
# Contoh:
#   sudo ./scripts/azure_setup_swap_and_security.sh uas-2505110046.southeastasia.cloudapp.azure.com adminuas
# ==============================================================================
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] Jalankan skrip ini dengan sudo."
  exit 1
fi

if [[ $# -lt 2 ]]; then
  echo "Penggunaan: sudo $0 <AZURE_DOMAIN> <ADMIN_USER>"
  echo "Contoh    : sudo $0 uas-2505110046.southeastasia.cloudapp.azure.com adminuas"
  exit 1
fi

AZURE_DOMAIN="$1"
ADMIN_USER="$2"

echo "=== [1/5] Membuat & Mengaktifkan Linux Swap 2 GB Permanen (/etc/fstab) ==="
if swapon --show | grep -q '/swapfile'; then
  echo "[INFO] /swapfile sudah aktif."
else
  if [[ ! -f /swapfile ]]; then
    fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048 status=progress
    chmod 600 /swapfile
    mkswap /swapfile
  fi
  swapon /swapfile
fi

if ! grep -q '^/swapfile ' /etc/fstab; then
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

# Optimasi swappiness agar RAM diprioritaskan namun swap siap mencegah OOM
sysctl -w vm.swappiness=20 >/dev/null
if ! grep -q '^vm.swappiness=' /etc/sysctl.conf; then
  echo 'vm.swappiness=20' >> /etc/sysctl.conf
fi
free -h
grep swapfile /etc/fstab

echo ""
echo "=== [2/5] Memasang utilitas SSL & htpasswd (openssl, apache2-utils) ==="
apt-get update -qq
apt-get install -y -qq openssl apache2-utils ufw

echo ""
echo "=== [3/5] Membuat Sertifikat SSL Self-Signed untuk ${AZURE_DOMAIN} ==="
mkdir -p nginx/azure/certs nginx/azure/auth
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout nginx/azure/certs/server.key \
  -out nginx/azure/certs/server.crt \
  -subj "/C=ID/ST=Jawa Tengah/L=Semarang/O=UNNES TIJK UAS Sesi 4/CN=${AZURE_DOMAIN}" \
  -addext "subjectAltName=DNS:${AZURE_DOMAIN}"

# UID/GID 101 adalah user non-root 'nginx' di dalam image nginxinc/nginx-unprivileged
chown 101:101 nginx/azure/certs/server.key nginx/azure/certs/server.crt
chmod 600 nginx/azure/certs/server.key
chmod 644 nginx/azure/certs/server.crt
echo "[OK] Sertifikat SSL berhasil dibuat di nginx/azure/certs/."

echo ""
echo "=== [4/5] Membuat Kredensial HTTP Basic Auth (.htpasswd) ==="
echo "Masukkan password untuk user admin '${ADMIN_USER}':"
htpasswd -c nginx/azure/auth/.htpasswd "${ADMIN_USER}"
chown 101:101 nginx/azure/auth/.htpasswd
chmod 640 nginx/azure/auth/.htpasswd
echo "[OK] File nginx/azure/auth/.htpasswd berhasil dibuat."

echo ""
echo "=== [5/5] Konfigurasi Firewall UFW (Hanya SSH 22, HTTP 80, HTTPS 443) ==="
ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp comment 'SSH'
ufw allow 80/tcp comment 'HTTP Redirect'
ufw allow 443/tcp comment 'HTTPS Gateway'
ufw --force enable
ufw status verbose

echo ""
echo "=============================================================================="
echo "SELESAI SETUP SWAP, SSL, BASIC AUTH, & UFW DI AZURE!"
echo "Langkah opsional/wajib SSH Hardening (PASTIKAN SSH key sudah aktif di VM Azure!):"
echo "  sudo tee /etc/ssh/sshd_config.d/99-uas.conf >/dev/null <<'EOF'"
echo "  PermitRootLogin no"
echo "  PasswordAuthentication no"
echo "  KbdInteractiveAuthentication no"
echo "  PubkeyAuthentication yes"
echo "  EOF"
echo "  sudo sshd -t && sudo systemctl reload ssh"
echo ""
echo "Setelah .env diisi, jalankan layanan Azure dengan:"
echo "  docker compose -f docker-compose.azure.yml up -d --build"
echo "=============================================================================="

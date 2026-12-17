#!/usr/bin/env bash
# ==============================================================================
# Skrip 2 (Jetson): Zero-Trust Firewall (UFW + DOCKER-USER)
# Mengizinkan trafik HTTP ke Nginx LB Jetson (port 8080) HANYA dari IP VPN Azure.
# Akses langsung ke port 8080 dari laptop Anda di VPN yang sama maupun LAN
# akan DITOLAK oleh firewall (termasuk mencegah Docker bypass UFW).
#
# Penggunaan:
#   chmod +x scripts/jetson_firewall_zerotrust.sh
#   sudo ./scripts/jetson_firewall_zerotrust.sh <AZURE_VPN_IP> [JETSON_LB_PORT]
# Contoh:
#   sudo ./scripts/jetson_firewall_zerotrust.sh 100.88.12.34 8080
# ==============================================================================
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] Jalankan skrip ini dengan sudo."
  exit 1
fi

if [[ $# -lt 1 ]]; then
  echo "Penggunaan: sudo $0 <AZURE_VPN_IP> [JETSON_LB_PORT]"
  echo "Contoh    : sudo $0 100.88.12.34 8080"
  exit 1
fi

AZURE_VPN_IP="$1"
JETSON_LB_PORT="${2:-8080}"

echo "=== Mengonfigurasi Zero-Trust Firewall di Jetson ==="
echo "  - IP VPN Azure diizinkan : ${AZURE_VPN_IP}"
echo "  - Port Nginx LB Jetson   : ${JETSON_LB_PORT}/tcp"

# 1. Aturan UFW dasar
ufw --force reset
ufw default deny incoming
ufw default allow outgoing

# Izinkan SSH (baik via LAN maupun Tailscale) agar akses manajemen tidak putus
ufw allow 22/tcp comment 'SSH Access'

# Izinkan trafik HTTP ke Nginx LB Jetson HANYA dari IP VPN Azure melalui tailscale0
ufw allow in on tailscale0 from "${AZURE_VPN_IP}" to any port "${JETSON_LB_PORT}" proto tcp comment 'Azure VPN to Jetson Nginx LB'

# 2. Aturan DOCKER-USER di /etc/ufw/after.rules (PERSISTEN setelah reboot!)
# Penting: Docker mem-bypass chain INPUT UFW lewat NAT PREROUTING/FORWARD.
# Tanpa aturan DOCKER-USER, laptop di VPN Tailscale yang sama tetap bisa mengakses port Docker!
AFTER_RULES="/etc/ufw/after.rules"
sed -i '/# BEGIN UFW AND DOCKER ZERO-TRUST/,/# END UFW AND DOCKER ZERO-TRUST/d' "$AFTER_RULES"

cat >> "$AFTER_RULES" <<EOF
# BEGIN UFW AND DOCKER ZERO-TRUST
*raw
:PREROUTING ACCEPT [0:0]
-A PREROUTING -i tailscale0 ! -s ${AZURE_VPN_IP}/32 -p tcp --dport ${JETSON_LB_PORT} -j DROP
COMMIT
*filter
:ufw-user-forward - [0:0]
:DOCKER-USER - [0:0]
-A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
-A DOCKER-USER -i br-+ -j RETURN
-A DOCKER-USER -i docker0 -j RETURN
-A DOCKER-USER -i tailscale0 -s ${AZURE_VPN_IP}/32 -p tcp --dport ${JETSON_LB_PORT} -j RETURN
-A DOCKER-USER -p tcp --dport ${JETSON_LB_PORT} -j DROP
-A DOCKER-USER -j RETURN
COMMIT
# END UFW AND DOCKER ZERO-TRUST
EOF

# Terapkan langsung ke iptables aktif (table raw mencegah bypass oleh ts-forward/ts-input Tailscale)
ufw --force enable
ufw reload

iptables -t raw -F PREROUTING 2>/dev/null || true
iptables -t raw -A PREROUTING -i tailscale0 ! -s "${AZURE_VPN_IP}/32" -p tcp --dport "${JETSON_LB_PORT}" -j DROP

# Pastikan chain DOCKER-USER di kernel langsung memuat aturan baru tanpa perlu reboot dulu
iptables -F DOCKER-USER 2>/dev/null || iptables -N DOCKER-USER
iptables -A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
iptables -A DOCKER-USER -i br-+ -j RETURN
iptables -A DOCKER-USER -i docker0 -j RETURN
iptables -A DOCKER-USER -i tailscale0 -s "${AZURE_VPN_IP}/32" -p tcp --dport "${JETSON_LB_PORT}" -j RETURN
iptables -A DOCKER-USER -p tcp --dport "${JETSON_LB_PORT}" -j DROP
iptables -A DOCKER-USER -j RETURN

echo ""
echo "=== Status UFW ==="
ufw status verbose
echo ""
echo "=== Aturan iptables Chain DOCKER-USER ==="
iptables -L DOCKER-USER -n -v --line-numbers
echo ""
echo "[OK] Zero-Trust Firewall aktif! Uji sekarang:"
echo "  - Dari Azure VM   : curl -i http://<JETSON_VPN_IP>:${JETSON_LB_PORT}/health   (HARUS 200 OK)"
echo "  - Dari Laptop VPN : curl -m 5 http://<JETSON_VPN_IP>:${JETSON_LB_PORT}/health (HARUS TIMEOUT/DITOLAK)"

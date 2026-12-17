#!/usr/bin/env bash
# ==============================================================================
# Skrip 3 (Jetson): Pemulihan Unit Lab di Akhir Sesi (WAJIB!)
# 1. Menghentikan seluruh container Docker proyek UAS
# 2. Menghapus file drop-in hardening SSH (/etc/ssh/sshd_config.d/99-uas.conf) & reload ssh
# 3. Menghapus blok DOCKER-USER & mereset UFW agar akses SSH LAN akun lab terbuka
# 4. Logout VPN Tailscale
#
# Penggunaan:
#   chmod +x scripts/jetson_cleanup_end_session.sh
#   sudo ./scripts/jetson_cleanup_end_session.sh
# ==============================================================================
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] Jalankan skrip ini dengan sudo."
  exit 1
fi

echo "=== [1/4] Menghentikan Container Docker Proyek UAS ==="
if [[ -f docker-compose.jetson.yml ]]; then
  docker compose -f docker-compose.jetson.yml down || true
fi
# Pastikan tidak ada container proyek tersisa yang masih berjalan
for cname in jetson-nginx edge-primary-1 edge-primary-2; do
  docker rm -f "$cname" 2>/dev/null || true
done
docker ps -a

echo ""
echo "=== [2/4] Menghapus Hardening SSH Drop-in (/etc/ssh/sshd_config.d/99-uas.conf) ==="
if [[ -f /etc/ssh/sshd_config.d/99-uas.conf ]]; then
  rm -f /etc/ssh/sshd_config.d/99-uas.conf
  echo "[OK] /etc/ssh/sshd_config.d/99-uas.conf dihapus."
else
  echo "[INFO] /etc/ssh/sshd_config.d/99-uas.conf sudah tidak ada."
fi
sshd -t
systemctl reload ssh || systemctl reload sshd
echo "[OK] Layanan SSH berhasil di-reload (login akun lab dasar pulih)."

echo ""
echo "=== [3/4] Mereset UFW & Membersihkan DOCKER-USER ==="
if [[ -f /etc/ufw/after.rules ]]; then
  sed -i '/# BEGIN UFW AND DOCKER ZERO-TRUST/,/# END UFW AND DOCKER ZERO-TRUST/d' /etc/ufw/after.rules
fi
iptables -t raw -F PREROUTING 2>/dev/null || true
iptables -F DOCKER-USER 2>/dev/null || true
iptables -A DOCKER-USER -j RETURN 2>/dev/null || true

ufw --force reset
ufw default allow outgoing
ufw allow 22/tcp comment 'SSH Lab Default'
ufw --force disable
echo "[OK] UFW telah direset agar akses SSH LAN sesi berikutnya terbuka."
ufw status verbose

echo ""
echo "=== [4/4] Logout VPN Tailscale ==="
if command -v tailscale >/dev/null 2>&1; then
  tailscale down || true
  tailscale logout || true
  echo "[OK] Tailscale berhasil logout. Status:"
  tailscale status || true
fi

echo ""
echo "=============================================================================="
echo "PEMULIHAN UNIT JETSON SELESAI!"
echo "Jangan lupa: Hentikan (STOP / DEALLOCATE) VM Microsoft Azure di Azure Portal"
echo "             dan ambil screenshot bukti status 'Stopped (deallocated)'."
echo "=============================================================================="

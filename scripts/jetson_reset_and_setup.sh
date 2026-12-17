#!/usr/bin/env bash
# ==============================================================================
# Skrip 1 (Jetson): Clean-Slate Reset + Pembuatan Akun Individu (uas-2505110046)
# Jalankan sebagai akun lab dasar (memiliki sudo) via SSH headless.
#
# Penggunaan:
#   chmod +x scripts/jetson_reset_and_setup.sh
#   sudo ./scripts/jetson_reset_and_setup.sh [USERNAME]
# Default USERNAME jika tidak diisi: uas-2505110046
# ==============================================================================
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] Jalankan skrip ini dengan sudo."
  exit 1
fi

USERNAME="${1:-uas-2505110046}"

echo "=== [1/4] Clean-Slate Reset Docker (Container & Volume Sisa Sesi Sebelumnya) ==="
if command -v docker >/dev/null 2>&1; then
  CONTAINERS=$(docker ps -aq || true)
  if [[ -n "$CONTAINERS" ]]; then
    docker stop $CONTAINERS || true
    docker rm -f $CONTAINERS || true
  fi
  VOLUMES=$(docker volume ls -q || true)
  if [[ -n "$VOLUMES" ]]; then
    docker volume rm -f $VOLUMES || true
  fi
  docker network prune -f || true
  echo "[OK] Docker bersih. Cek:"
  docker ps -a
  docker volume ls
else
  echo "[WARN] Docker belum terpasang. Pastikan Docker Engine & docker compose plugin terpasang."
fi

echo ""
echo "=== [2/4] Clean-Slate Reset UFW ke Kondisi Awal ==="
if command -v ufw >/dev/null 2>&1; then
  # Bersihkan blok DOCKER-USER lama jika ada di /etc/ufw/after.rules
  if [[ -f /etc/ufw/after.rules ]]; then
    sed -i '/# BEGIN UFW AND DOCKER ZERO-TRUST/,/# END UFW AND DOCKER ZERO-TRUST/d' /etc/ufw/after.rules
  fi
  ufw --force reset
  ufw default deny incoming
  ufw default allow outgoing
  ufw allow 22/tcp comment 'SSH sementara selama setup'
  ufw --force enable
  ufw status verbose
else
  echo "[WARN] UFW belum terpasang. Memasang ufw..."
  apt-get update && apt-get install -y ufw
fi

echo ""
echo "=== [3/4] Logout Tailscale Sesi Sebelumnya ==="
if command -v tailscale >/dev/null 2>&1; then
  tailscale down || true
  tailscale logout || true
  echo "[OK] Tailscale telah logout. Status:"
  tailscale status || true
else
  echo "[INFO] Tailscale belum terpasang. Pasang dengan: curl -fsSL https://tailscale.com/install.sh | sh"
fi

echo ""
echo "=== [4/4] Membuat Akun Linux '${USERNAME}' (sudo & docker) ==="
getent group docker >/dev/null 2>&1 || groupadd docker

if id "$USERNAME" >/dev/null 2>&1; then
  echo "[INFO] User '$USERNAME' sudah ada, memastikan grup sudo & docker..."
else
  useradd -m -s /bin/bash "$USERNAME"
  # Kunci password awal agar hanya menggunakan SSH Key
  passwd -l "$USERNAME" >/dev/null 2>&1 || true
  echo "[OK] User '$USERNAME' berhasil dibuat."
fi
usermod -aG sudo,docker "$USERNAME"

SSH_DIR="/home/${USERNAME}/.ssh"
mkdir -p "$SSH_DIR"
touch "${SSH_DIR}/authorized_keys"
chmod 700 "$SSH_DIR"
chmod 600 "${SSH_DIR}/authorized_keys"
chown -R "${USERNAME}:${USERNAME}" "$SSH_DIR"

echo ""
echo "=============================================================================="
echo "SELESAI CLEAN-SLATE & PEMBUATAN USER '${USERNAME}'!"
echo "Langkah berikutnya SEBELUM mematikan login password SSH:"
echo "  1. Tempel SSH public key laptop Anda ke: ${SSH_DIR}/authorized_keys"
echo "  2. Uji login SSH key dari laptop Anda: ssh ${USERNAME}@<IP_JETSON>"
echo "  3. Setelah login SSH key dipastikan berhasil, jalankan hardening SSH:"
echo "     sudo tee /etc/ssh/sshd_config.d/99-uas.conf >/dev/null <<'EOF'"
echo "     PermitRootLogin no"
echo "     PasswordAuthentication no"
echo "     KbdInteractiveAuthentication no"
echo "     PubkeyAuthentication yes"
echo "     EOF"
echo "     sudo sshd -t && sudo systemctl reload ssh"
echo "  4. Login Tailscale Anda: sudo tailscale up"
echo "=============================================================================="

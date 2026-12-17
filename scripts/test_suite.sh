#!/usr/bin/env bash
# ==============================================================================
# Skrip 5: Suite Pengujian Otomatis UAS Sesi 4 (Bukti Laporan)
# Menguji HTTPS Redirect, Header X-UAS-Group, Token Internal, Rate Limit 429,
# HTTP Basic Auth (401 -> 200), dan Benchmark Inferensi.
#
# Penggunaan:
#   chmod +x scripts/test_suite.sh
#   ./scripts/test_suite.sh <AZURE_DOMAIN> <ADMIN_USER> <ADMIN_PASS> [PATH_FOTO_JPG]
# ==============================================================================
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "Penggunaan: $0 <AZURE_DOMAIN> <ADMIN_USER> <ADMIN_PASS> [PATH_FOTO_JPG]"
  echo "Contoh    : $0 uas-2505110046.southeastasia.cloudapp.azure.com adminuas Rahasia123 ./sample.jpg"
  exit 1
fi

DOMAIN="$1"
ADMIN_USER="$2"
ADMIN_PASS="$3"
IMAGE_PATH="${4:-}"

echo "=============================================================================="
echo "1. UJI HTTP -> HTTPS REDIRECT (301) & HEADER X-UAS-Group"
echo "=============================================================================="
curl -sI "http://${DOMAIN}/" | grep -iE "HTTP/|location:|x-uas-group:" || true
echo ""
curl -skI "https://${DOMAIN}/" | grep -iE "HTTP/|x-uas-group:" || true

echo ""
echo "=============================================================================="
echo "2. UJI HTTP BASIC AUTH (/admin, /api/stats/export, /api/stats/reset)"
echo "=============================================================================="
echo -n "GET  /admin tanpa auth            -> HTTP "
curl -sk -o /dev/null -w "%{http_code}\n" "https://${DOMAIN}/admin"
echo -n "GET  /admin dengan auth           -> HTTP "
curl -sk -u "${ADMIN_USER}:${ADMIN_PASS}" -o /dev/null -w "%{http_code}\n" "https://${DOMAIN}/admin"

echo -n "GET  /api/stats/export tanpa auth -> HTTP "
curl -sk -o /dev/null -w "%{http_code}\n" "https://${DOMAIN}/api/stats/export"
echo -n "GET  /api/stats/export dgn auth   -> HTTP "
curl -sk -u "${ADMIN_USER}:${ADMIN_PASS}" -o /dev/null -w "%{http_code}\n" "https://${DOMAIN}/api/stats/export"

echo -n "POST /api/stats/reset tanpa auth  -> HTTP "
curl -sk -X POST -o /dev/null -w "%{http_code}\n" "https://${DOMAIN}/api/stats/reset"

echo ""
echo "=============================================================================="
echo "3. UJI RATE LIMITING (15 REQUEST CEPAT -> HARUS MEMICU HTTP 429)"
echo "=============================================================================="
for i in $(seq 1 15); do
  CODE=$(curl -sk -o /dev/null -w "%{http_code}" "https://${DOMAIN}/api/stats")
  printf "Request #%02d -> HTTP %s\n" "$i" "$CODE"
done

if [[ -n "$IMAGE_PATH" && -f "$IMAGE_PATH" ]]; then
  echo ""
  echo "=============================================================================="
  echo "4. UJI UPLOAD & BENCHMARK 5 REQUEST BERUNTUN (Jeda 1 detik agar tidak kena 429)"
  echo "=============================================================================="
  sleep 2
  for i in $(seq 1 5); do
    RESP=$(curl -sk -F "image=@${IMAGE_PATH}" "https://${DOMAIN}/api/predict")
    echo "Upload #$i:"
    echo "$RESP" | python3 -c '
import json, sys
d = json.load(sys.stdin)
srv = d.get("server", {})
top1 = (d.get("predictions") or [{}])[0]
print(f"  status={d.get(\"status\")} | role={srv.get(\"node_role\")} | worker={srv.get(\"worker_id\")} | arch={srv.get(\"architecture\")} | kernel={srv.get(\"kernel\")} | inference_ms={d.get(\"inference_ms\")} ms | top1={top1.get(\"label\")} ({top1.get(\"confidence_pct\")}%)")
' || echo "  Raw: $RESP"
    sleep 1
  done
else
  echo ""
  echo "[INFO] Lewati uji upload karena path gambar tidak diberikan."
  echo "       Jalankan ulang dengan argumen ke-4 berisi path foto (misal foto > 2 MB)."
fi

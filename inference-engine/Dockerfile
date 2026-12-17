FROM python:3.11-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=5000 \
    DATA_DIR=/app/data \
    GUNICORN_WORKERS=1 \
    GUNICORN_THREADS=2 \
    ORT_NUM_THREADS=0

WORKDIR /app

# Dependensi runtime ringan untuk onnxruntime & opencv-python-headless (kompatibel x86_64 & aarch64)
RUN apt-get update \
    && apt-get install -y --no-install-recommends libgomp1 libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py engine.py ./
COPY models ./models

# Pastikan model tersedia; jika belum ada di repo, unduh saat build
RUN python models/download_model.py

# Buat user non-root dengan UID/GID tetap (10001) dan siapkan /app/data
# agar named volume yang di-mount ke /app/data otomatis mewarisi ownership appuser:appgroup
RUN groupadd -g 10001 appgroup \
    && useradd -u 10001 -g appgroup -m -s /usr/sbin/nologin appuser \
    && mkdir -p /app/data \
    && chown -R appuser:appgroup /app

USER appuser

EXPOSE 5000

HEALTHCHECK --interval=15s --timeout=5s --start-period=20s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:5000/health', timeout=3)" || exit 1

CMD ["sh", "-c", "exec gunicorn --bind 0.0.0.0:${PORT} --workers ${GUNICORN_WORKERS} --threads ${GUNICORN_THREADS} --timeout 60 --access-logfile - --error-logfile - app:app"]

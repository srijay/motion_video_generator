# syntax=docker/dockerfile:1
# Build for linux/amd64 for an NVIDIA GPU VM or GKE node.
# CUDA user-space libraries are installed by the PyTorch cu128 wheels below;
# the host supplies its NVIDIA driver through NVIDIA Container Toolkit.
FROM python:3.12-slim-bookworm

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    HF_HOME=/cache/huggingface \
    GRADIO_SERVER_NAME=0.0.0.0 \
    GRADIO_SERVER_PORT=8080 \
    GRADIO_SSR_MODE=false \
    GRADIO_ANALYTICS_ENABLED=false \
    SPACES_ZERO_GPU=0 \
    NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        ffmpeg \
        libgomp1 \
        libstdc++6 \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 1000 app \
    && useradd --uid 1000 --gid app --create-home app \
    && mkdir -p /app /cache/huggingface \
    && chown -R app:app /app /cache

WORKDIR /app

# Install without importing app.py: builds need neither a GPU nor an HF token.
COPY requirements.txt requirements.docker.txt ./
RUN python -m pip install --upgrade pip \
    && python -m pip install -r requirements.docker.txt \
    && python -m pip check

COPY --chown=app:app app.py wan_backend.py model_loading.py reference.py \
    caption_worker.py media.py index.html app.js style.css ./

USER app
EXPOSE 8080

# Initial model downloads and loading can take several minutes. The endpoint
# becomes healthy only when both models are ready. Adapt GKE startup probes too.
HEALTHCHECK --interval=30s --timeout=10s --start-period=60m --retries=3 \
    CMD ["python", "-c", "import json, os, urllib.request; r = urllib.request.urlopen('http://127.0.0.1:' + os.environ['GRADIO_SERVER_PORT'] + '/health', timeout=5); raise SystemExit(0 if json.load(r).get('model_ready') else 1)"]

# Supply HF_TOKEN at runtime; checkpoints stay in the mounted HF_HOME cache.
CMD ["python", "app.py"]

# RTX 4070 Ubuntu Inference Host

This directory contains the Docker Compose stack for running local LLM
inference (`llama-swap` + CUDA `llama-server`), Bearer-token auth (`caddy`),
and GPU Prometheus telemetry (`nvidia_gpu_exporter`) on the Ubuntu workstation
(`192.168.11.16`, NVIDIA GeForce RTX 4070 12 GiB VRAM).

Design baseline: `docs/design/ai/local-llm-inference.md`.

## Initial Model Set

- `chat-main`: `unsloth/NVIDIA-Nemotron-3.5-Bolt-E4B-GGUF`
  (`NVIDIA-Nemotron-3.5-Bolt-E4B-UD-Q6_K_XL.gguf`, 6.76 GB — near-lossless
  quality with 32k context in 12 GiB VRAM; `UD-Q4_K_XL.gguf` at 4.71 GB is
  available if you prefer faster HDD cold loads).
- `chat-fast`: initially symlinked to `chat-main.gguf` until a dedicated second
  chat model is added.
- `embed`: `Qwen/Qwen3-Embedding-0.6B-GGUF`
  (`Qwen3-Embedding-0.6B-Q8_0.gguf`, 0.60 GB, `--pooling last`, co-resident
  with chat models).

## Prerequisites

1. Assign `192.168.11.16` a static DHCP reservation on the LAN router.
2. Stop `ollama.service` when running `llama-swap` so both do not compete for
   the 12 GiB VRAM:

   ```bash
   sudo systemctl disable --now ollama
   ```

3. Prepare `/var/lib/llama-models`, download the initial GGUF files, and create
   the logical symlinks expected by `config.yaml`:

   ```bash
   sudo mkdir -p /var/lib/llama-models
   sudo chown -R "$USER:$USER" /var/lib/llama-models

   curl -fL -C - -o /var/lib/llama-models/NVIDIA-Nemotron-3.5-Bolt-E4B-UD-Q6_K_XL.gguf \
     https://huggingface.co/unsloth/NVIDIA-Nemotron-3.5-Bolt-E4B-GGUF/resolve/main/NVIDIA-Nemotron-3.5-Bolt-E4B-UD-Q6_K_XL.gguf

   curl -fL -C - -o /var/lib/llama-models/Qwen3-Embedding-0.6B-Q8_0.gguf \
     https://huggingface.co/Qwen/Qwen3-Embedding-0.6B-GGUF/resolve/main/Qwen3-Embedding-0.6B-Q8_0.gguf

   ln -sf NVIDIA-Nemotron-3.5-Bolt-E4B-UD-Q6_K_XL.gguf /var/lib/llama-models/chat-main.gguf
   ln -sf NVIDIA-Nemotron-3.5-Bolt-E4B-UD-Q6_K_XL.gguf /var/lib/llama-models/chat-fast.gguf
   ln -sf Qwen3-Embedding-0.6B-Q8_0.gguf /var/lib/llama-models/embed.gguf
   ```

4. Create `.env` from `.env.example` with a generated token (and record the
   same token in Vault under `litellm/config` key `rtx4070-api-key`):

   ```bash
   cp .env.example .env
   chmod 600 .env
   # Generate a token: openssl rand -hex 32
   ```

5. Restrict inbound LAN access to the four Talos Kubernetes nodes via `ufw`:

   ```bash
   for ip in 192.168.11.3 192.168.11.10 192.168.11.11 192.168.11.12; do
     sudo ufw allow from "$ip" to any port 8080 proto tcp comment 'home-cloud litellm to llama-swap'
     sudo ufw allow from "$ip" to any port 9835 proto tcp comment 'home-cloud prometheus to nvidia-gpu-exporter'
   done
   ```

## Run & Verify

```bash
docker compose up -d
docker compose ps
curl -sS http://127.0.0.1:8080/healthz
curl -sS -H "Authorization: Bearer $(grep '^INFERENCE_API_KEY=' .env | cut -d= -f2-)" \
  http://127.0.0.1:8080/v1/models | jq .
curl -sS http://127.0.0.1:9835/metrics | grep -E '^nvidia_smi_(memory|utilization|temperature)' | head
```

For live TPS and model activity monitoring, Caddy exposes the UI-only proxy on
port `8090` (blocking `/v1/*` and `/upstream/*` so inference stays behind
Bearer-authenticated port `8080`), surfaced via Cloudflare Tunnel + Access at:

- `https://llama.kanadome.com/ui/`

## Notes for Future OS Migration

Because `/var/lib/llama-models` and this repository both live under `/`, an
`rsync` migration from HDD (`sda2`) to NVMe (`nvme0n1p2`) carries the entire
stack and downloaded GGUF files over without path changes. Once on NVMe, chat
model `ttl` in `config.yaml` can be lowered (e.g. `600` seconds) for faster
VRAM reclamation.

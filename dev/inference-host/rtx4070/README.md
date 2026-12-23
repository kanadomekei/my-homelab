# RTX 4070 Ubuntu Inference Host (old Docker setup)

> Replaced by `hosts/rtx4070` on 2026-12-23. The stopped Docker containers still
> mount files from this folder, so it stays until going back is no longer needed.
> Do not run both: they use the same ports.

Docker Compose stack for the local LLM service on the Ubuntu workstation
(`192.168.11.16`, GeForce RTX 4070 12 GiB). It does not need the cluster.

Design: `docs/design/ai/local-llm-inference.md`.

| Service | Address | Role |
| --- | --- | --- |
| `open-webui` | `127.0.0.1:3000` | Chat, RAG, web search |
| `llama-swap` | `:8080` | OpenAI-compatible API and model UI (API key) |
| `searxng` | internal only | Web search backend |
| `nvidia-gpu-exporter` | `:9835` | GPU metrics for Prometheus |

## Models

Use the alias in clients. `config.yaml` maps it to a model. Aliases are not in
the `/v1/models` list, and the embedding model is hidden there. When moving
`chat`, also change `DEFAULT_MODELS` in `docker-compose.yaml`.

| Model | Alias | Source |
| --- | --- | --- |
| `nemotron-3.5-bolt-e4b` | | `unsloth/NVIDIA-Nemotron-3.5-Bolt-E4B-GGUF` |
| `qwen3.5-9b` | | `Qwen3.5-9B-UD-Q4_K_XL.gguf` |
| `gemma-4-e4b` | | `gemma-4-E4B-it-UD-Q6_K_XL.gguf` |
| `lfm2.5-24b-a2b` | | `LFM2.5-24B-A2B-QAD-Q2_K_L.gguf` |
| `gemma-4-26b-a4b` | `chat`, `code` | `unsloth/gemma-4-26B-A4B-it-qat-GGUF` (UD-Q4_K_XL) |
| `gemma-4-12b` | | `unsloth/gemma-4-12B-it-qat-GGUF` (UD-Q4_K_XL) |
| `ornith-1.0-9b` | | `unsloth/Ornith-1.0-9B-GGUF` (UD-Q6_K_XL) |
| `muse-glimmer-1.5-30b` | | `unsloth/Muse-Glimmer-1.5-30B-GGUF` (UD-Q2_K_XL) |
| `inkling-2-mini` | | `ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF` (IQ3_S) |
| `qwen3-embedding-0.6b` | `embed` | `Qwen/Qwen3-Embedding-0.6B-GGUF` |

GGUF files live in `/var/lib/llama-models`. Only one chat model is loaded at a
time; it unloads after an hour idle.

## Setup

1. Give `192.168.11.16` a static DHCP reservation, and keep Ollama off so it
   does not compete for VRAM: `sudo systemctl disable --now ollama`.
2. Put the GGUF files named in `config.yaml` in `/var/lib/llama-models`.
3. Create `.env`, then replace each token with `openssl rand -hex 32` output:

   ```bash
   cp .env.example .env && chmod 600 .env
   ```

4. Keep the CDI spec in `/etc/cdi`. By default it is in `/var/run/cdi`, which is
   empty at boot until after Docker starts, so the GPU containers would fail
   with `unresolvable CDI devices` on every reboot:

   ```bash
   sudo mkdir -p /etc/cdi && echo 'NVIDIA_CTK_CDI_OUTPUT_FILE_PATH=/etc/cdi/nvidia.yaml' | sudo tee -a /etc/nvidia-container-toolkit/nvidia-cdi-refresh.env && sudo systemctl restart nvidia-cdi-refresh.service
   ```

5. Start the stack:

   ```bash
   docker compose up -d
   ```

6. Publish it to the tailnet over HTTPS. This persists across reboots:

   ```bash
   sudo tailscale serve --bg --https=443 http://127.0.0.1:3000
   sudo tailscale serve --bg --https=8443 http://127.0.0.1:8080
   ```

7. Open the chat UI and create the first account at once. It becomes the admin,
   and sign-up is closed afterwards.

## Verify

```bash
docker compose ps
docker exec llama-swap nvidia-smi -L
curl -sS -H "Authorization: Bearer $(grep '^INFERENCE_API_KEY=' .env | cut -d= -f2-)" \
  http://127.0.0.1:8080/v1/models | jq -r '.data[].id'
```

If `nvidia-smi` fails inside the container, inference has silently fallen back to
the CPU. Run `docker compose restart llama-swap`. If the container is stopped with
a CDI error, run `docker compose up -d`.

## Clients

- Base URL: `https://<machine>.<tailnet>.ts.net:8443/v1`
- API key: `INFERENCE_API_KEY`
- Model: `chat`, `code`, or `embed`

## Moving to NVMe

Models, volumes, and this repository are all under `/`, so they move with the OS.
Procedure: `docs/design/ai/inference-host-nvme-migration.md`.

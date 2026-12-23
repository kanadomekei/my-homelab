# Local LLM Inference Architecture

The Ubuntu development PC (`192.168.11.16`, Core i7-13700F, 32 GiB RAM, GeForce
RTX 4070 12 GiB) runs the complete local LLM service: inference, API, chat UI,
and web search. The `home-cloud` cluster is an optional client of it.

This replaces the first design, which put the gateway (LiteLLM) and chat UI
(Open WebUI) in the cluster and so stopped working whenever the cluster did.

## Requirements

- Uses: everyday chat, coding assistance, an API for self-made apps, and RAG.
- One user, at home and away.
- Works while the cluster is down; the cluster can still use it when up.
- No new hardware and no cloud models.

## Architecture

```text
Own devices (home or away)
  |  Tailscale, HTTPS
  v
Ubuntu PC: hosts/rtx4070/ (rootless Podman, systemd)
  |
  +-- Open WebUI (127.0.0.1:3000) --> SearXNG (internal only)
  |        |
  |        v
  +-- llama-swap (:8080, API key) --> llama-server (llama.cpp, CUDA)
  |        ^
  +-- nvidia_gpu_exporter (:9835)
           ^
           |  LAN, only while the cluster is up
home-cloud cluster: apps, Prometheus
```

## Decisions

| Topic | Decision | Reason |
| --- | --- | --- |
| API gateway | llama-swap only; no LiteLLM, PostgreSQL, or Caddy | Its `apiKeys` cover the API and web UI, which is enough for one user. |
| Remote access | Tailscale Serve | Already on the PC, and API clients need no extra Cloudflare Access headers. |
| Model names | Role aliases `chat`, `code`, `embed` | A role can move to another model without changing clients. |
| Open WebUI settings | `ENABLE_PERSISTENT_CONFIG=false` | The Quadlet file stays the source of truth. |
| Embedding device | GPU, resident | About 16,700 tokens/s against 160 on 8 CPU threads, for about 1.7 GiB of VRAM. |
| GPU access | CDI (`nvidia.com/gpu=all`) | See below. |
| Container runtime | Rootless Podman 6 with Quadlet (from 2026-12-23) | No root daemon; systemd starts, restarts, and logs the services. Ubuntu ships 4.9, so Podman comes from the nixpkgs commit pinned in `flake.lock`. |

### GPU access through CDI

On 2026-12-22 the containers lost GPU access while running (`Failed to
initialize NVML: Unknown Error`) although the host GPU was healthy.
`llama-server` did not fail; it silently ran on the CPU. The containers ran in
Docker with Compose `deploy.resources` GPU reservations, so the stack moved to
CDI devices.

The trigger was not identified. A cgroup update (`docker update`) broke neither
method when tested, so CDI is a precaution, not a proven fix. The README has the
check.

CDI needs its spec before the containers start. On 2026-12-22 a reboot left the GPU
containers stopped because `/var/run/cdi` was still empty; the README moves the
spec to `/etc/cdi`.

### Model roles

Compared on 2026-12-22 with small self-made tasks: 8 coding problems run three
times (once with default settings, twice asking for thinking off), 8 tool-calling
cases, and 6 Japanese prompts.

| Model | Code | Tools | Japanese | Avg. s per Japanese prompt |
| --- | --- | --- | --- | --- |
| `nemotron-3.5-bolt-e4b` | 12/24 | 8/8 | Best | 4.5 |
| `gemma-4-e4b` | 15/24 | 8/8 | Good | 8.2 |
| `qwen3.5-9b` | 11/24 | 8/8 | Fair | 46.6 |
| `lfm2.5-24b-a2b` | 10/24 | 7/8 | Factual and wording errors | 8.3 |
| `gemma-4-26b-a4b` (`chat`, `code`) | 20/24 | 8/8 | Very good | 27.2 |
| `gemma-4-12b` | 18/24 | 8/8 | Very good | 21.1 |
| `ornith-1.0-9b` | 12/24 | 8/8 | Fair | 39.7 |
| `muse-glimmer-1.5-30b` | 16/16 (see below) | 8/8 | Very good | 16.8 |

The coding gap is small enough to be partly chance. With default settings Qwen
hit the 6,000-token limit on 5 of 8 coding problems. Long code and RAG were not
tested.

`gemma-4-26b-a4b` does not fit in VRAM but still generates 55-65 tokens/s with
some of its experts in main memory. Its first load from the HDD took over two
minutes. It holds both roles so that switching between them never reloads a model.

`muse-glimmer-1.5-30b` was measured differently: low reasoning effort, two code
runs, an 8K context, and the embedding model unloaded (about 20 tokens/s). It is
a dense model, so beside the embedding model it drops to about 3 tokens/s.

## Accepted Trade-offs

- No per-client usage history, budgets, or permissions; all API keys are equal.
- Chats live in a Podman volume on the PC, outside the cluster's Velero backups.
  A daily backup stays on the same disk; **a copy outside the PC is still to be
  added.**
- 12 GiB of VRAM holds one chat model at a time. Coding use is realistic for
  small edits and questions, not large autonomous tasks.
- Port 8080 listens on the LAN so the cluster can reach it. The API key protects
  it; `ufw` is off on this PC.

## Rollout

1. **PC stack**: run the stack and publish it on the tailnet.
2. **Model selection** (done 2026-12-22, see below).
3. **NVMe migration**: follow `inference-host-nvme-migration.md`. Model loads
   from the HDD are slow.
4. **Cluster cleanup** (2026-12-23): LiteLLM and its database, the in-cluster
   Open WebUI and SearXNG, the `llama-swap-ui` bridge, and the `llm`, `chat`, and
   `llama` Cloudflare routes are removed. The old chats were not migrated.

Cluster apps can reach the API at `llm-rtx4070.ai-system.svc.cluster.local:8080`,
and Prometheus still collects GPU metrics, both through
`k8s/control-plane/services/ai/inference-bridge`.

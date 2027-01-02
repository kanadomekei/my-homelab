# Local LLM Inference Architecture

The Ubuntu development PC (`192.168.11.16`, Core i7-13700F, 32 GiB RAM, GeForce
RTX 4070 12 GiB) runs the complete local LLM service: inference, API, chat UI,
and web search. The `home-cloud` cluster only collects its GPU metrics.

This replaces the first design, which put the gateway (LiteLLM) and chat UI
(Open WebUI) in the cluster and so stopped working whenever the cluster did.

## Requirements

- Uses: everyday chat, coding assistance, an API for self-made apps on this PC, and questions
  about documents.
- One user, at home and away.
- Works while the cluster is down.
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
  +-- llm-engine (:8090, API key, this PC only): Skiff, on the PC itself
  |
  +-- nvidia_gpu_exporter (:9835)
           ^
           |  LAN, only while the cluster is up
home-cloud cluster: Prometheus
```

## Decisions

| Topic | Decision | Reason |
| --- | --- | --- |
| API gateway | None; no LiteLLM, PostgreSQL, or Caddy | Skiff has its own API key, which is enough for one user. |
| Chat answers | [Skiff](https://github.com/kanadomekei/skiff), since 2026-12-31 | The owner's own engine, for models larger than VRAM. |
| llama-swap | Removed on 2027-01-02 | Since 2026-12-31 it only made embeddings, which nobody had asked for, and it held about 1.7 GiB of VRAM. Git has its last configuration. |
| Remote access | Tailscale Serve | Already on the PC. |
| Open WebUI settings | `ENABLE_PERSISTENT_CONFIG=false` | The Quadlet file stays the source of truth. |
| Documents | Whole text in the question, no embedding model | Simple, and nothing relevant is left out. Skiff reads 29,500 tokens in about 12 s. A conversation with its documents must fit in 32,768 tokens. |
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

### Model comparison

Compared on 2026-12-22 with llama.cpp and small self-made tasks: 8 coding problems run three
times (once with default settings, twice asking for thinking off), 8 tool-calling
cases, and 6 Japanese prompts.

| Model | Code | Tools | Japanese | Avg. s per Japanese prompt |
| --- | --- | --- | --- | --- |
| `nemotron-3.5-bolt-e4b` | 12/24 | 8/8 | Best | 4.5 |
| `gemma-4-e4b` | 15/24 | 8/8 | Good | 8.2 |
| `qwen3.5-9b` | 11/24 | 8/8 | Fair | 46.6 |
| `lfm2.5-24b-a2b` | 10/24 | 7/8 | Factual and wording errors | 8.3 |
| `gemma-4-26b-a4b` (the default) | 20/24 | 8/8 | Very good | 27.2 |
| `gemma-4-12b` | 18/24 | 8/8 | Very good | 21.1 |
| `ornith-1.0-9b` | 12/24 | 8/8 | Fair | 39.7 |
| `muse-glimmer-1.5-30b` | 16/16 (see below) | 8/8 | Very good | 16.8 |

The coding gap is small enough to be partly chance. With default settings Qwen
hit the 6,000-token limit on 5 of 8 coding problems. Long code and questions
about documents were not tested.

`gemma-4-26b-a4b` did not fit in VRAM but still generated 55-65 tokens/s with
some of its experts in main memory.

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
- Long documents do not fit: there is no search for the relevant parts.
- Port 9835 (GPU metrics) listens on the LAN so the cluster can reach it; `ufw` is
  off on this PC.

## Use From The Cluster

Cluster apps cannot reach the API. Prometheus collects GPU metrics through
`k8s/workloads/inference-bridge`.

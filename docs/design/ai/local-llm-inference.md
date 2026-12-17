# Local LLM Inference Architecture

This note defines the architecture for integrating the always-on Ubuntu
development PC (`192.168.11.16`, Intel Core i7-13700F, 32 GiB RAM, NVIDIA
GeForce RTX 4070 12 GiB VRAM) as a local LLM inference backend for the
`home-cloud` Kubernetes cluster.

## Goals

- Provide a unified OpenAI-compatible LLM and embeddings API for cluster
  workloads, developer IDEs, CLI tools, and the future Go Platform API.
- Keep the existing plain-Talos Kubernetes cluster pure without mixing an Ubuntu
  desktop host directly into cluster node management.
- Keep the RTX 4070 host usable as a normal Ubuntu Linux development workstation
  while running 24/7 inference services cleanly in containers.
- Reuse existing `my-homelab` platform patterns: 3-layer Flux GitOps,
  CloudNativePG, Vault + External Secrets Operator, Cilium, Prometheus/Grafana,
  and Cloudflare Tunnel + Cloudflare Access.
- Make future OS migration of the Ubuntu host (HDD `sda` to NVMe `nvme0n1`)
  transparent by storing models and stack configuration under standard root
  paths.

## Non-Goals (Initial Phase)

- Do not join the Ubuntu workstation as a Kubernetes worker node.
- Do not pass the RTX 4070 through to a Talos VM via VFIO (the Core i7-13700F
  has no integrated GPU, so single-GPU passthrough would remove local display
  output).
- Do not expose unauthenticated inference endpoints to the LAN or internet.
- Do not deploy a user-facing chat UI (such as Open WebUI) in the first cut;
  add it as a follow-up under `k8s/resources/apps/production/`.

## High-Level Architecture

```text
External Clients (IDE / CLI / Scripts / Admin Browser)
  |
  |  https://llm.kanadome.com
  |  - Admin UI (/ui): Cloudflare Access browser login
  |  - API (/v1/*):    Cloudflare Access Service Token + LiteLLM Virtual Key
  v
Cloudflare Tunnel (home-lab-cloudflared)
  |
  v
Kubernetes Cluster (home-cloud / Flux GitOps)
  Namespace: ai-system
  Source:    k8s/control-plane/services/ai/litellm/
  |
  +-- LiteLLM Proxy (Deployment)
  |     - Service: litellm.ai-system.svc.cluster.local:4000 (API + /ui)
  |     - Metrics: port 4001 (/metrics) -> Prometheus ServiceMonitor
  |     - Secrets: Vault via ExternalSecret (master-key, salt-key, backend key)
  |     - State:   Internal PostgreSQL 17 StatefulSet (litellm-postgres, ceph-block)
  |
  +-- Cluster Bridge (Selector-less Service + EndpointSlice)
  |     - llm-rtx4070.ai-system.svc.cluster.local:8080  -> 192.168.11.16:8080
  |     - gpu-exporter-rtx4070.ai-system.svc.cluster.local:9835 -> 192.168.11.16:9835
  |
  v  LAN (192.168.11.16 static DHCP lease, UFW restricted to Talos node IPs)
Ubuntu Inference Host (kanadome-B660M-Pro-RS, RTX 4070 12 GiB)
  Source: dev/inference-host/rtx4070/ (Docker Compose + NVIDIA Container Toolkit)
  |
  +-- Caddy (:8080)
  |     - Verifies Authorization: Bearer <shared-token>
  |     - Reverse-proxies to llama-swap on internal Compose network
  |
  +-- llama-swap (ghcr.io/mostlygeek/llama-swap:cuda)
  |     - Bundles llama-swap + CUDA llama-server (llama.cpp)
  |     - Model storage: /var/lib/llama-models (host bind mount)
  |     - Exclusive chat group (TTL auto-unload) + resident embed group
  |
  +-- nvidia_gpu_exporter (:9835)
        - Exposes VRAM, GPU utilization, temperature, and power for Prometheus
```

## Layer Responsibilities

### 1. Inference Host Layer (`dev/inference-host/rtx4070/`)

The Ubuntu workstation already has NVIDIA Driver 580 / CUDA 13.0, Docker, and
NVIDIA Container Toolkit (`nvidia-ctk` / `nvidia-container-runtime`) installed.
Running the inference stack via Docker Compose keeps the host clean and
reproducible:

- **`llama-swap` + `llama-server` (`ghcr.io/mostlygeek/llama-swap:cuda`)**:
  - Uses CUDA with Flash Attention (`-fa on`) and quantized KV cache
    (`-ctk q8_0 -ctv q8_0`) so 9B-14B Q4_K_M models can serve 16k-32k context
    comfortably within 12 GiB VRAM.
  - Separates models into groups:
    - `chat` group (exclusive swap, TTL 1800-3600s): primary chat/coding model
      and fast lightweight model.
    - `embed` group (co-resident, no swap): compact multilingual embedding model
      for RAG workloads so embedding calls never evict the active chat model.
  - Because the current Ubuntu root filesystem is on a 4 TB HDD (`sda2`), chat
    model TTL is kept relatively long (30-60 minutes) to minimize cold-load
    delays until the OS is migrated to the 4 TB NVMe SSD (`nvme0n1`).
  - Disable `ollama.service` when `llama-swap` is active to prevent VRAM
    contention.
- **Auth Proxy (`caddy`)**:
  - Binds `0.0.0.0:8080` and forwards to `llama-swap` on the private Compose
    network only when `Authorization: Bearer <INFERENCE_API_KEY>` matches.
- **GPU Telemetry (`nvidia_gpu_exporter`)**:
  - Binds `0.0.0.0:9835` to expose Prometheus metrics for RTX 4070 VRAM,
    utilization, temperature, and power draw.
- **Host Firewall (`ufw`)**:
  - Restrict inbound `8080/tcp` and `9835/tcp` to the four Talos cluster node
    IPs (`192.168.11.3`, `192.168.11.10`, `192.168.11.11`, `192.168.11.12`).
  - Assign `192.168.11.16` a static DHCP reservation on the LAN router.

### 2. Cluster Bridge Layer (`ai-system`)

- Define selector-less `Service` + `EndpointSlice` pairs in `ai-system`:
  - `llm-rtx4070` (`192.168.11.16:8080`)
  - `gpu-exporter-rtx4070` (`192.168.11.16:9835`)
- Representing external endpoints as Kubernetes Services keeps DNS naming,
  Prometheus `ServiceMonitor` scraping, Cilium/Hubble visibility, and future
  multi-GPU expansion consistent with in-cluster workloads.

### 3. LLM Gateway Layer (`k8s/control-plane/services/ai/litellm/`)

Placed under `k8s/control-plane/services/ai/` as a Flux-managed platform
service (`Kustomization/litellm-service`):

- **LiteLLM Proxy**:
  - Provides a single OpenAI-compatible API (`/v1/chat/completions`,
    `/v1/embeddings`, `/v1/models`) and admin UI (`/ui`).
  - Maps stable logical model names (`local/chat-main`, `local/chat-fast`,
    `local/embed`) to the `llm-rtx4070` Service so clients are decoupled from
    specific GGUF filenames and backend engines.
  - Supports optional cloud fallback models when the local host is down for
    maintenance.
  - Exposes Prometheus metrics on a dedicated port (`PROMETHEUS_METRICS_PORT:
    4001`) scraped via `ServiceMonitor`.
- **Database (`litellm-postgres`)**:
  - Dedicated internal PostgreSQL 17 `StatefulSet` (`ceph-block`, `5Gi`) in
    `ai-system` to store virtual API keys, budgets, teams/projects, and spend
    logs while keeping `control-plane/services/` free of user workload
    `Cluster` CRs (matching Harbor and Crossview).
- **Secrets (`Vault` + `ExternalSecrets`)**:
  - Vault path: `litellm/config` (synced via `ClusterSecretStore/vault`)
    holding `master-key`, `salt-key`, `db-password`, and `rtx4070-api-key`.

### 4. External Exposure & Access (`Cloudflare Tunnel + Access`)

- Public hostname: `https://llm.kanadome.com`
- Cloudflare Tunnel ingress rule:
  - `llm.kanadome.com` -> `http://litellm.ai-system.svc.cluster.local:4000`
- Cloudflare Access application policies on `llm.kanadome.com`:
  - **Human access** (Admin UI `/ui`): standard interactive login policy.
  - **Programmatic API access** (IDE, CLI, scripts): Service Auth policy using
    `CF-Access-Client-Id` and `CF-Access-Client-Secret` headers, combined with
    LiteLLM Virtual API Keys (`Authorization: Bearer sk-...`).
- Cluster-internal callers (`home-cloud` apps, future Go Platform API) call
  `http://litellm.ai-system.svc.cluster.local:4000` directly without leaving the
  cluster.

## Operational Integration

- Add `llm.kanadome.com` to `EXPECTED_INGRESS` in
  `dev/scripts/ops/cloudflare-inventory.py`.
- Add `ai-system` readiness and `https://llm.kanadome.com` reachability checks
  to `dev/scripts/ops/status-check.sh`.
- Add static GitOps policy coverage under `tests/policy/` verifying:
  - `k8s/control-plane/services/ai/litellm` layout and Flux `Kustomization`;
  - Vault-backed `ExternalSecret` usage (no committed plaintext secrets);
  - `Service` + `EndpointSlice` bridge target and CNPG storage class.

## Staged Rollout Plan

1. **Phase 0 (Design)**: Record this architecture in `docs/design/ai/`.
2. **Phase 1 (Ubuntu Inference Host)**: Add `dev/inference-host/rtx4070/`
   Docker Compose stack (`llama-swap`, `caddy`, `nvidia_gpu_exporter`), download
   initial GGUF models to `/var/lib/llama-models`, configure UFW, and verify
   inference + metrics from the host and cluster nodes.
3. **Phase 2 (Kubernetes GitOps)**: Deploy `k8s/control-plane/services/ai/litellm/`
   (CNPG DB, ExternalSecret, EndpointSlices, LiteLLM Proxy, ServiceMonitors),
   add policy tests, and validate with `dev/scripts/ci/gitops-preflight.sh`.
4. **Phase 3 (Cloudflare Exposure & Ops)**: Configure Cloudflare Tunnel ingress,
   DNS, and Cloudflare Access (interactive + Service Token), update
   `cloudflare-inventory.py` and `status-check.sh`, and run end-to-end API
   verification.
5. **Phase 4 (Future Extensions)**:
   - Optional Open WebUI under `k8s/resources/apps/production/`
     (`https://chat.kanadome.com`);
   - Optional LAN-only Cilium LB (`https://llm.lan.kanadome.com`) for tools that
     cannot attach custom Cloudflare Access headers;
   - Connect future Go Platform API and RAG stores (`pgvector` / Marmot).

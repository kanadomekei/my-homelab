# Design Notes

This directory records active design work for the future platform. It is split
by topic so the current architecture discussion stays separate from the
operational docs in `../runbooks/` and `../reference/`.

## Sections

| Path | Purpose |
| --- | --- |
| `platform/` | Overall product vision, tenant/account direction, AI-native operations, and future Platform API boundaries. |
| `repository/` | Repository layout and ownership boundaries. |
| `compute/` | ComputeInstance, VM lifecycle, VM backup/restore, Kairos, NixOS, and App VM ideas. |
| `database/` | DatabaseInstance, DatabaseBranch, multi-engine runtime, preview lifecycle, and DB developer experience. |
| `ai/` | Local GPU inference host, LLM Gateway, observability, and future RAG/AI platform integration. |

## Current Notes

- `ai/local-llm-inference.md`: self-contained local LLM service (llama-swap,
  Open WebUI, SearXNG) on the RTX 4070 PC, reached over Tailscale.
- `ai/inference-host-nvme-migration.md`: moving that PC from HDD to NVMe.

- `platform/home-cloud-platform-vision.md`: target multi-tenant, AI-native
  developer platform architecture before detailed Platform API design.
- `platform/portal-ui-spec.md`: Portal layout, navigation, table, form,
  secret display, approval, and component design rules.
- `repository/repository-layout-migration.md`: repository layout migration to
  `platform/`, `k8s/`, `dev/`, top-level `docs/`, and `tests/`.
- `compute/computeinstance-next-phase.md`: ComputeInstance disk lifecycle,
  backup, restore, and UI/API design.
- `compute/vm-future-directions.md`: deferred Kairos, bootable-container,
  NixOS, and App VM design and validation plan.
- `database/database-branch-mvp.md`: CloudNativePG, schema-only
  DatabaseBranch, optional Atlas lint, and TTL cleanup design for the first database
  branching MVP.
- `database/database-multi-engine.md`: staged plan for keeping CloudNativePG as
  `postgres-cloudnativepg` while exposing Percona Server for MySQL as the
  `mysql-percona` runtime.
- `database/databasebranch-preview-integration.md`: deferred GitHub Actions,
  GitOps PR, and future Portal/Platform API boundary for preview
  DatabaseBranch creation.

Once a design becomes stable, keep the current shape here or promote it into a
future first-class architecture document. Operational docs
live next to this directory, under `../`.

# Infrastructure

Cluster-wide substrate lives here: networking, storage, security, backup,
observability, serverless, and virtualization operators.

Resources in this layer should be treated as shared infrastructure. A broken
change here can affect many workloads.

Do not place concrete VM, database, app, or tenant requests here. Those belong
under `platform/gitops/resources`.

See `../../docs/architecture/gitops-architecture.md` for the full layer model and placement
rules.

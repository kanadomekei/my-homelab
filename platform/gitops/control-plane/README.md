# Control Plane

Self-service and PaaS layer resources live here: Crossplane, Crossplane
packages, platform APIs, catalogs, platform UIs, and platform operators.

Do not place concrete workload instances here. Put actual VM, database, app, or
virtual cluster requests under `platform/gitops/resources`.

The target structure for this layer is:

```text
control-plane/   # Crossplane, Kratix, and provider/function runtime
services/        # compute, database, and virtual-cluster services
ui/              # platform UI and inspection tools
```

See `../../../docs/architecture/gitops-architecture.md` for the full layer model and placement
rules.

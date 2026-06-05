# Roadmap

## Highest Priority

1. Complete SOPS + age secret-management hygiene.
2. Keep Velero restore tests current as storage migration work changes.
3. Keep the current PVC-backed Rook/Ceph PoC non-production and move the next
   PoC to disposable physical storage or a separate cluster.
4. Add alerting for node, storage, backup, Flux, and Argo CD failures.
5. Build out the plain Talos bootstrap plan before any destructive reinstall.
6. Keep runbooks current after each platform change.

## Next Platform Work

1. Keep `home-server/docs/inventory/cozystack-dependencies.md` current before
   any storage migration.
2. Continue Rook/Ceph validation from `home-server/gitops/storage/rook-ceph-poc/`
   without treating the PVC-backed PoC as production storage.
3. Keep the future Rook/Ceph target under
   `home-server/gitops/storage/rook-ceph-target/` suspended until OSD devices or
   partitions are explicitly approved.
4. Keep `home-server/scripts/ceph-cutover-gate.sh` current and use it before
   any default StorageClass or LINSTOR retirement change.
5. Narrow Beyla instrumentation scope by namespace, label, or annotation if
   metric cardinality grows.
6. Expand Argo CD-managed application manifests under `apps/` without adding
   new Cozystack-specific abstractions.
7. Validate `home-server/clusters/plain-talos/` in a disposable cluster before
   any destructive rebuild.
8. Decide whether to move storage replication to the `10.0.0.0/24` 2.5Gbps
   private network.

## Deferred VM / Kairos Work

VM work is intentionally paused while non-VM platform work continues.

1. Harden the `Prune Kairos images` GitHub Actions workflow so image cleanup is
   operated from Actions instead of ad hoc Garage commands.
2. Keep the workflow split into an explicit dry-run path and an apply path.
   The dry-run should list expired catalog entries, matching Garage objects,
   and orphan-looking objects for review without deleting anything.
3. Only the apply path should delete Garage objects, and it should leave stable
   images with `retention.deleteAfter: never` untouched.

## Kata / Cloud Hypervisor Trial Plan

Do not start this until backup restore has been verified.

1. Build or select a Talos `v1.12.6` installer image that keeps the existing
   Cozystack extensions and adds `kata-containers`.
2. Upgrade one worker node only.
3. Verify the `kata-containers` extension and containerd runtime handler.
4. Create a `RuntimeClass`.
5. Run a small test Pod with `runtimeClassName`.
6. Expand to the second worker, then decide whether the control-plane node also
   needs the runtime.

This requires node reboot. Do not replace the current Cozystack Talos image with
a plain Talos image because DRBD/ZFS extensions are required for storage.

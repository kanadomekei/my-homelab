# Roadmap

## Highest Priority

1. Complete SOPS + age secret-management hygiene.
2. Run a Velero restore test.
3. Add alerting for node, storage, backup, Flux, and Argo CD failures.
4. Keep runbooks current after each platform change.

## Next Platform Work

1. Narrow Beyla instrumentation scope by namespace, label, or annotation if
   metric cardinality grows.
2. Expand Argo CD-managed Cozystack application manifests under `apps/`.
3. Prepare Kata Containers + Cloud Hypervisor as a staged worker-only trial.
4. Decide whether to move storage replication to the `10.0.0.0/24` 2.5Gbps
   private network.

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

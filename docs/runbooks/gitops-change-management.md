# Changing Something

1. Create a branch and make the change.
2. Run `nix develop -c scripts/ci/gitops-preflight.sh`.
3. For Cilium, Rook/Ceph, Vault, KubeVirt or Velero, also run it with `live`. It
   shows the difference of every unit to the cluster. Of a Helm chart it shows only the
   changed values, not the objects that the chart creates.
4. Open a PR and merge it when CI passes.
5. Check the result with `flux get kustomizations` and `status-check.sh daily`.

Flux looks at `main` every minute. To apply at once:

```bash
flux reconcile source git flux-system
flux reconcile kustomization <unit>
```

To see what a unit would change:

```bash
kubectl kustomize k8s/<layer>/<component> | kubectl diff -f -
```

## Adding A Component

1. Create `k8s/<layer>/<component>` with a `kustomization.yaml`.
2. Add its unit to `k8s/clusters/plain-talos/units/<layer>.yaml` with `dependsOn` for
   every unit whose CRDs, Secrets or storage it needs.
3. Set `wait: true` if another unit depends on it.
4. If it holds data, add `deletionPolicy: Orphan`, set `prune: disabled` on its
   namespace and HelmRelease, and add it to a Velero schedule and to
   `scripts/ci/validate-gitops-policy.py`.

## Renaming Or Moving

Changing only a unit's `path` is safe. **Renaming a unit deletes its objects**
unless the old one has `deletionPolicy: Orphan`, so:

1. Merge `deletionPolicy: Orphan` on the old unit, and wait until it is live.
2. To move objects out of the root unit, also set `prune: false` on it.
3. Merge the new unit. Check that the objects carry its name in the label
   `kustomize.toolkit.fluxcd.io/name`.
4. Delete the old unit, and turn pruning back on.

## Removing A Component

Objects with `prune: disabled` and objects of units with `deletionPolicy: Orphan`
stay in the cluster. Look for data first, then delete them by hand. This lists
everything whose unit is gone:

```bash
units=$(kubectl -n flux-system get kustomizations.kustomize.toolkit.fluxcd.io -o json |
  jq -r '[.items[].metadata.name] | join(",")')
kubectl api-resources --verbs=list -o name | xargs -P8 -I{} kubectl get {} -A \
  --ignore-not-found --show-kind --no-headers \
  -l "kustomize.toolkit.fluxcd.io/name,kustomize.toolkit.fluxcd.io/name notin ($units)"
```

## Pausing Flux

```bash
flux -n <namespace> suspend helmrelease <name>
flux -n <namespace> resume helmrelease <name>
```

Suspend only during maintenance. A suspended unit is reported by the status check.

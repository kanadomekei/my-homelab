# Crossplane

Crossplane is installed by Flux in the `crossplane-system` namespace.

## Status

```bash
kubectl get helmrelease -n crossplane-system crossplane
kubectl get pods -n crossplane-system
kubectl get crd | grep crossplane
```

## Providers

Crossplane core is installed without any cloud provider credentials. Add providers
only after deciding the target API and secret-management model.

Example provider install:

```yaml
apiVersion: pkg.crossplane.io/v1
kind: Provider
metadata:
  name: provider-kubernetes
spec:
  package: xpkg.crossplane.io/crossplane-contrib/provider-kubernetes:VERSION
```

Provider credentials should be committed only as SOPS-encrypted Secrets.

## Ownership

- Flux owns the Crossplane Helm installation.
- Crossplane providers and compositions can be managed by Flux unless they are
  application-specific. Application-specific Crossplane resources may be managed
  by Argo CD under the Cozystack app boundary.

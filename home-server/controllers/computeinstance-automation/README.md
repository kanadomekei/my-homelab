# ComputeInstance Automation Controllers

This module is the controller-runtime migration path for the current
shell-based ComputeInstance backup automation.

Current scope:

- compile and test a controller-runtime manager;
- model the `ComputeInstanceBackupSchedule` reconciliation contract in Go;
- generate the same controller-owned CronJob shape as the shell schedule
  controller;
- model the `ComputeInstanceRestore` reconciliation contract in Go;
- generate the same restore runner Job shape as the shell restore controller,
  including stopped-restore safety validation;
- keep the shell controllers deployed until the Go controller has parity and a
  container image/publish path.

Run tests:

```sh
go test ./...
```

Publish a candidate controller image:

```sh
nix develop -c home-server/scripts/build/computeinstance-automation-image-publish.sh
```

The helper uses `ko` and writes the digest-pinned image reference to
`.local/images/computeinstance-automation-image.txt`. It publishes to
`harbor.lan.kanadome.com/platform/computeinstance-automation` by default.
Override `HARBOR_REGISTRY`, `HARBOR_PROJECT`, or
`COMPUTEINSTANCE_AUTOMATION_IMAGE_REPO` before publishing to a different Harbor
project. If the local Docker config is not already logged in, set
`HARBOR_USERNAME` and `HARBOR_PASSWORD`.

The GitOps package still deploys the shell controllers from
`home-server/gitops/platform/services/compute/backup-automation`.
It also includes a disabled `computeinstance-automation-controller-candidate`
Deployment for the Go manager. Keep that Deployment at `replicas: 0` until the
image is digest-pinned and a live parity run is planned.

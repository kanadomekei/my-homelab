# ComputeInstance Automation Controllers

This module is the controller-runtime migration path for the current
shell-based ComputeInstance backup automation.

Current scope:

- compile and test a controller-runtime manager;
- model the `ComputeInstanceBackup` reconciliation contract in Go;
- generate the same backup runner Job shape as the shell backup controller;
- model the `ComputeInstanceBackupSchedule` reconciliation contract in Go;
- generate the same controller-owned CronJob shape as the shell schedule
  controller;
- model the `ComputeInstanceRestore` reconciliation contract in Go;
- generate the same restore runner Job shape as the shell restore controller,
  including stopped-restore safety validation;
- run the Go controller as the production controller while keeping the shell
  Deployments scaled to zero for rollback.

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

The GitOps package still keeps the shell controller Deployments from
`home-server/gitops/platform/services/compute/backup-automation`, but they are
scaled to `replicas: 0`. The active production controller is
`computeinstance-automation-controller-candidate` with a digest-pinned Harbor
image. Roll back by scaling the Go Deployment to zero and the relevant shell
Deployment back to one replica.

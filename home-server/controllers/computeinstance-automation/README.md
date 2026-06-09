# ComputeInstance Automation Controllers

This module is the controller-runtime migration path for the current
shell-based ComputeInstance backup automation.

Current scope:

- compile and test a controller-runtime manager;
- model the `ComputeInstanceBackupSchedule` reconciliation contract in Go;
- generate the same controller-owned CronJob shape as the shell schedule
  controller;
- keep the shell controllers deployed until the Go controller has parity and a
  container image/publish path.

Run tests:

```sh
go test ./...
```

The GitOps package still deploys the shell controllers from
`home-server/gitops/platform/services/compute/backup-automation`.

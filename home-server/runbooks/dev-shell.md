# Development Shell

This repository uses a Nix flake to provide the CLIs needed for day-to-day
GitOps, cluster operations, secret editing, and Kairos image work.

## Enter The Shell

From the repository root:

```bash
nix develop
```

If `nix develop` fails with `experimental Nix feature 'nix-command' is
disabled`, enable flakes:

```bash
sudo mkdir -p /etc/nix/nix.conf.d
printf 'experimental-features = nix-command flakes\n' | \
  sudo tee /etc/nix/nix.conf.d/home-cozystack.conf
sudo systemctl restart nix-daemon
```

If it fails with `Permission denied` for
`/nix/var/nix/daemon-socket/socket`, add your user to the `nix-users` group:

```bash
sudo usermod -aG nix-users "$USER"
```

Then log out and log back in, or reboot the machine. Group membership is not
updated for already-running terminal sessions.

If you use `direnv`:

```bash
direnv allow
```

The `.envrc` file runs `use flake`, so entering the repository directory will
load the same shell automatically.

## Included Tools

Core tools:

```text
git
gh
jq
yq
curl
wget
openssh
rsync
ripgrep
python with PyYAML
```

Kubernetes and GitOps:

```text
kubectl
kustomize
helm
flux
argocd
```

Secrets:

```text
sops
age
```

Kairos image build and object storage:

```text
docker client
qemu-img
aws
```

Extra cluster tools are included when available in the selected `nixpkgs`:

```text
cloudflared
kubectx
kubectl-neat
kubeconform
stern
tailscale
talosctl
velero
virtctl
```

## Local Environment Defaults

The shell automatically sets these when the files exist:

```text
KUBECONFIG=$PWD/kubeconfig
TALOSCONFIG=$PWD/talosconfig
SOPS_AGE_KEY_FILE=$HOME/.config/sops/age/keys.txt
```

These files remain local secrets and must not be committed.

## Docker Note

The Nix shell installs the Docker client only. Kairos image builds still need a
working Docker daemon on the host because AuroraBoot runs with:

```text
docker run --privileged ...
```

On Linux, make sure your user can access `/var/run/docker.sock`. On macOS, run
Docker Desktop or another compatible Docker daemon before using the image build
workflow locally.

## Update Tool Versions

Update the flake lock:

```bash
nix flake update
```

Then test:

```bash
nix develop -c kubectl version --client
nix develop -c sops --version
nix develop -c qemu-img --version
nix develop -c aws --version
```

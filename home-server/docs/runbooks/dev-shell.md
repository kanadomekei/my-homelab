# Development Shell

This repository uses a Nix flake to provide the CLIs needed for day-to-day
plain Kubernetes cluster operations.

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
  sudo tee /etc/nix/nix.conf.d/home-platform.conf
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
atlas
```

Kubernetes:

```text
kubectl
kustomize
helm
talosctl
flux
```

Cloudflare:

```text
cloudflared
wrangler
```

Extra cluster tools are included when available in the selected `nixpkgs`:

```text
kubectx
kubectl-neat
kubeconform
stern
```

Operations tools are included when available in the selected `nixpkgs`:

```text
velero
cilium
ceph
sops
age
vcluster
virtctl
```

## Local Environment Defaults

The shell automatically sets these when the files exist:

```text
KUBECONFIG=$PWD/.local/plain-talos-rebuild/kube/kubeconfig
TALOSCONFIG=$PWD/.local/plain-talos-rebuild/talosconfig
```

If those rebuild-local files are absent, the shell falls back to
`$PWD/kubeconfig` and `$PWD/talosconfig`.

These files remain local secrets and must not be committed.

## Update Tool Versions

Update the flake lock:

```bash
nix flake update
```

Then test:

```bash
nix develop -c kubectl version --client
nix develop -c talosctl version --client
nix develop -c flux --version
nix develop -c cloudflared --version
nix develop -c wrangler --version
nix develop -c velero version --client-only
nix develop -c cilium version --client
nix develop -c ceph --version
nix develop -c sops --version
nix develop -c age --version
nix develop -c vcluster --version
nix develop -c virtctl version --client
nix develop -c atlas version
```

## Cloudflare CLI Access

Use `wrangler` for Cloudflare API checks and `cloudflared` for Tunnel
operations.

Interactive login:

```bash
nix develop -c wrangler login
nix develop -c wrangler whoami
```

Token-based login for automation:

```bash
export CLOUDFLARE_API_TOKEN=...
nix develop -c wrangler whoami
```

For `kanadome.com`, the token should be scoped narrowly. Start with:

```text
Zone:Read
DNS:Edit
Cloudflare Tunnel:Edit
```

Add broader permissions only when a concrete workflow requires them.

# VM Tailscale SSH Runbook

Create an Ubuntu VM and expose SSH only inside the Tailscale tailnet.

## Create

Run from the Linux server:

```bash
cd /home/kanadome/my-cozystack
SSH_PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)" \
  ./home-server/scripts/create-vm-tailscale.sh
```

Common overrides:

```bash
VM_NAME=ubuntu-dev-01 \
DISK_SIZE=50Gi \
INSTANCE_TYPE=u1.medium \
SSH_PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)" \
  ./home-server/scripts/create-vm-tailscale.sh
```

The script creates:

- `VMDisk` named `<vm-name>-root`
- `VMInstance` named `<vm-name>`
- `Service` named `<vm-name>-tailscale` with `loadBalancerClass: tailscale`

## Check

```bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl get vmdisk,vminstance,vm,vmi,svc -n tenant-root
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl get pods -n tailscale
```

## SSH

From a Tailscale-connected device:

```bash
ssh ubuntu@ubuntu-ssh-01.taild5011b.ts.net
```

If the hostname was changed with `TAILSCALE_HOSTNAME`, use that name instead.

## Delete

```bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl delete svc -n tenant-root ubuntu-ssh-01-tailscale
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl delete vminstance -n tenant-root ubuntu-ssh-01
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl delete vmdisk -n tenant-root ubuntu-ssh-01-root
```

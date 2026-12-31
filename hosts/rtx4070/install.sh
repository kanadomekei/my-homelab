#!/usr/bin/env bash
# Register the Quadlet files with systemd and start the services.
set -euo pipefail
cd "$(dirname "$0")"
units="$HOME/.config/containers/systemd"
mkdir -p "$units" "$HOME/.config/systemd/user"
./sync-secrets.sh
ln -sfn "$PWD/quadlet" "$units/rtx4070"
# Quadlet units wait for this helper, which ships with Podman.
ln -sfn "$(readlink -f "$HOME/.local/opt/podman")/share/systemd/user/podman-user-wait-network-online.service" \
	"$HOME/.config/systemd/user/podman-user-wait-network-online.service"
systemctl --user link "$PWD"/systemd/{open-webui,etcd,vault,offsite}-backup.{service,timer}
systemctl --user link "$PWD/systemd/llm-engine.service"
systemctl --user daemon-reload
systemctl --user enable --now llm-engine
systemctl --user start llama-swap searxng nvidia-gpu-exporter open-webui
systemctl --user enable --now open-webui-backup.timer etcd-backup.timer vault-backup.timer offsite-backup.timer

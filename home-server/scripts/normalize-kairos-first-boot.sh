#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

HOST="${HOST:-}"
SSH_USER="${SSH_USER:-kairos}"
SSH_KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
SSH_OPTS="${SSH_OPTS:-}"

[[ -n "$HOST" ]] || fail "HOST is required, for example kairos-internal-01.taild5011b.ts.net"
[[ "$HOST" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$ ]] || fail "HOST must be a DNS name"
[[ -f "$SSH_KEY" ]] || fail "SSH_KEY not found: $SSH_KEY"
command -v ssh >/dev/null || fail "ssh is required"
command -v ssh-keygen >/dev/null || fail "ssh-keygen is required"

ssh_cmd=(ssh -i "$SSH_KEY")
if [[ -n "$SSH_OPTS" ]]; then
  # shellcheck disable=SC2206
  extra_opts=($SSH_OPTS)
  ssh_cmd+=("${extra_opts[@]}")
fi
ssh_cmd+=("${SSH_USER}@${HOST}")

state="$("${ssh_cmd[@]}" 'sudo kairos-agent state | sed -n "s/^boot: //p"')"

case "$state" in
  active_boot)
    echo "${HOST} is already active_boot."
    ;;
  recovery_boot)
    echo "${HOST} is recovery_boot; selecting cos boot entry and rebooting."
    "${ssh_cmd[@]}" 'sudo kairos-agent bootentry --select cos && sudo reboot' || true
    ssh-keygen -f "$HOME/.ssh/known_hosts" -R "$HOST" >/dev/null 2>&1 || true
    cat <<EOF
Reboot requested.

Wait for Tailscale SSH to return, then verify:

  ssh -i ${SSH_KEY} ${SSH_USER}@${HOST} \\
    'sudo kairos-agent state | sed -n "/^boot:/p;/kairos:/,/^[^ ]/p"'

Expected:

  boot: active_boot
EOF
    ;;
  *)
    fail "Unexpected Kairos boot state: ${state:-unknown}"
    ;;
esac

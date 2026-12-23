#!/usr/bin/env bash
# Run with sudo. "undo" as the first argument reverts everything.
set -euo pipefail
P=/nix/store/9ncaq6r3bxhrm2ygmm1448a358awngvr-podman-6.2.1
PROFILE=/etc/apparmor.d/podman-nix
GEN=/etc/systemd/user-generators/podman-user-generator
if [[ ${1:-} == undo ]]; then
  [[ -e $PROFILE ]] && { apparmor_parser -R "$PROFILE" || true; rm "$PROFILE"; }
  [[ -L $GEN ]] && rm "$GEN"
  echo "undone"; exit 0
fi
[[ -x $P/bin/.podman-wrapped && -x $P/libexec/podman/quadlet ]]
# 1. Let exactly this Podman build create user namespaces, like Ubuntu's own
#    /etc/apparmor.d/podman does for /usr/bin/podman.
cat > "$PROFILE" <<EOF
abi <abi/4.0>,
include <tunables/global>

profile podman-nix $P/bin/.podman-wrapped flags=(unconfined) {
  userns,
}
EOF
apparmor_parser -r "$PROFILE"
# 2. Make systemd use this version's Quadlet for user services. The same name in
#    /etc overrides the 4.9.3 generator in /usr/lib.
mkdir -p /etc/systemd/user-generators
ln -sfn "$P/libexec/podman/quadlet" "$GEN"
echo "done"

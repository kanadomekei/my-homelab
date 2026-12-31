#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
pxe_root="${PXE_ROOT:-/home/kanadome/plain-talos-pxe}"
generated_root="${GENERATED_TALOS_ROOT:-${repo_root}/.local/plain-talos-rebuild/rendered}"

declare -a configs=(
	"talos-70c40-controlplane.yaml"
	"talos-1bf2c-controlplane.yaml"
	"talos-e39bb-controlplane.yaml"
)

mkdir -p "${pxe_root}"

install -m 0644 "${repo_root}/talos/pxe/boot.ipxe" "${pxe_root}/boot.ipxe"

for config in "${configs[@]}"; do
	src="${generated_root}/${config/-controlplane/}"
	dst="${pxe_root}/${config}"
	test -f "${src}" || {
		echo "missing generated Talos config: ${src}; run talos/render.sh" >&2
		exit 1
	}
	install -m 0600 "${src}" "${dst}"
	if command -v talosctl >/dev/null 2>&1; then
		talosctl validate --config "${dst}" --mode metal
	fi
done

for asset in ipxe.efi vmlinuz-amd64 initramfs-amd64.xz; do
	if [[ ! -f "${pxe_root}/${asset}" ]]; then
		echo "missing PXE asset: ${pxe_root}/${asset}" >&2
		exit 1
	fi
done

echo "PXE root is ready: ${pxe_root}"
echo "Serve it with: python3 -m http.server 8090 --bind 0.0.0.0 --directory ${pxe_root}"

#!/usr/bin/env bash
set -euo pipefail

pxe_root="${PXE_ROOT:-/home/kanadome/plain-talos-pxe}"
port="${PXE_HTTP_PORT:-8090}"
dnsmasq_container="${PXE_DNSMASQ_CONTAINER:-dnsmasq}"

"$(dirname "${BASH_SOURCE[0]}")/sync-pxe-root.sh"

systemctl --user stop plain-talos-pxe-http.service 2>/dev/null || true
systemd-run --user \
	--unit=plain-talos-pxe-http \
	--collect \
	--working-directory="${pxe_root}" \
	/usr/bin/python3 -m http.server "${port}" --bind 0.0.0.0 --directory "${pxe_root}"

if docker inspect "${dnsmasq_container}" >/dev/null 2>&1; then
	docker start "${dnsmasq_container}" >/dev/null
else
	echo "dnsmasq container not found: ${dnsmasq_container}" >&2
	echo "Create or restore a proxy DHCP/TFTP container before PXE booting." >&2
	exit 1
fi

sleep 1

ss -ltnp | rg ":${port}\\b"
ss -lunp | rg ':(67|69)\b'

for path in boot.ipxe talos-70c40-controlplane.yaml talos-1bf2c-controlplane.yaml talos-e39bb-controlplane.yaml; do
	code="$(curl -sS -o /dev/null -w '%{http_code}' "http://192.168.11.16:${port}/${path}")"
	echo "${code} ${path}"
	test "${code}" = 200
done

echo "PXE services are ready."

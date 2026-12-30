#!/usr/bin/env bash
set -euo pipefail

rendered="${1:?usage: validate-plain-cluster-bootstrap.sh RENDERED_YAML}"

forbidden=(
	'apps\.cozystack\.io'
	'cozystack\.io'
	'tenant-root'
	'svc\.cozy\.local'
	'cozy\.local'
	'linstor\.csi\.linbit\.com'
	'storageClassName: replicated'
	'storageClassName: local'
	'storageClass: replicated'
	'storageClass: local'
)

failed=false
for pattern in "${forbidden[@]}"; do
	match_file="$(mktemp)"
	if grep -En "$pattern" "$rendered" >"$match_file"; then
		echo "[FAIL] forbidden pattern found: $pattern"
		cat "$match_file"
		failed=true
	else
		echo "[PASS] forbidden pattern absent: $pattern"
	fi
	rm -f "$match_file"
done

echo
if grep -Eq 'name: ceph-block' "$rendered"; then
	echo "[PASS] ceph-block target value is rendered"
else
	echo "[FAIL] ceph-block target value is not rendered"
	failed=true
fi

if [[ "$failed" == true ]]; then
	exit 1
fi

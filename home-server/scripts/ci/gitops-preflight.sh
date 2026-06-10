#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
MODE="${1:-offline}"
RENDERED="${RENDERED:-/tmp/plain-talos-rendered.yaml}"
KUSTOMIZATION="${FLUX_KUSTOMIZATION:-flux-system}"
NAMESPACE="${FLUX_NAMESPACE:-flux-system}"
KUBERNETES_VERSION="${KUBERNETES_VERSION:-1.34.0}"

usage() {
	cat <<EOF
Usage: $0 [offline|live]

offline  Run repository-only validation suitable for CI and PR review.
live     Run offline validation plus server dry-run, flux diff, and live secret checks.
EOF
}

section() {
	printf '\n== %s ==\n' "$1"
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		printf '[FAIL] %s is required\n' "$1" >&2
		exit 2
	fi
}

case "$MODE" in
offline | live) ;;
-h | --help)
	usage
	exit 0
	;;
*)
	usage >&2
	exit 2
	;;
esac

cd "$ROOT_DIR"

require_command git
require_command go
require_command kubectl
require_command kubeconform
require_command pytest
require_command python
require_command shfmt
require_command shellcheck

if [[ "$MODE" == "live" ]]; then
	require_command flux
fi

section "Render"
kubectl kustomize home-server/clusters/plain-talos >"$RENDERED"
printf '[PASS] rendered %s\n' "$RENDERED"

section "Repository checks"
git diff --check
python home-server/scripts/ci/validate-gitops-policy.py "$RENDERED"
pycache_dir="$(mktemp -d)"
find home-server/scripts -type f -name '*.py' -print0 |
	PYTHONPYCACHEPREFIX="$pycache_dir" xargs -0 python -m py_compile
rm -rf "$pycache_dir"
python home-server/scripts/ci/restore-drill-status.py --offline
python home-server/scripts/ci/vault-material-status.py --ci
pytest home-server/tests
(
	cd home-server/controllers/computeinstance-automation
	go test ./...
)
(
	cd home-server/controllers/database-branch
	go test ./...
)
shfmt -d home-server/scripts
find home-server/scripts -type f -name '*.sh' -print0 | xargs -0 shellcheck
printf '[PASS] repository checks passed\n'

section "Schema checks"
kubeconform \
	-summary \
	-ignore-missing-schemas \
	-kubernetes-version "$KUBERNETES_VERSION" \
	"$RENDERED"
home-server/scripts/ci/validate-plain-cluster-bootstrap.sh
printf '[PASS] schema and bootstrap checks passed\n'

if [[ "$MODE" == "offline" ]]; then
	printf '\n[PASS] GitOps offline preflight completed\n'
	exit 0
fi

section "Server dry-run"
dry_run_err="$(mktemp)"
if ! kubectl apply --dry-run=server -f "$RENDERED" >/dev/null 2>"$dry_run_err"; then
	cat "$dry_run_err" >&2
	rm -f "$dry_run_err"
	exit 1
fi
grep -v 'last-applied-configuration annotation' "$dry_run_err" >&2 || true
rm -f "$dry_run_err"
printf '[PASS] server dry-run completed\n'

section "Live secret dependency checks"
while IFS= read -r line; do
	[[ -n "$line" ]] || continue
	namespace="${line%% *}"
	name="${line#* }"
	kubectl -n "$namespace" wait "externalsecret/$name" \
		--for=condition=Ready \
		--timeout=2m
done < <(
	python - "$RENDERED" <<'PY'
import sys
from pathlib import Path

import yaml

for document in yaml.safe_load_all(Path(sys.argv[1]).read_text()):
    if not document or document.get("kind") != "ExternalSecret":
        continue
    metadata = document.get("metadata", {})
    print(metadata.get("namespace", "default"), metadata.get("name"))
PY
)
printf '[PASS] ExternalSecrets are Ready\n'

section "Flux diff"
diff_output="$(mktemp)"
set +e
flux -n "$NAMESPACE" diff kustomization "$KUSTOMIZATION" \
	--path ./home-server/clusters/plain-talos 2>&1 | tee "$diff_output"
diff_status="${PIPESTATUS[0]}"
set -e

if [[ "$diff_status" -eq 0 ]]; then
	printf '[PASS] flux diff completed with no live changes\n'
elif grep -q 'identified at least one change' "$diff_output"; then
	printf '[PASS] flux diff completed with live changes to review\n'
else
	rm -f "$diff_output"
	printf '[FAIL] flux diff failed\n' >&2
	exit "$diff_status"
fi
rm -f "$diff_output"

printf '\n[PASS] GitOps live preflight completed\n'

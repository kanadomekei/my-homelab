#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
MODE="${1:-offline}"
RENDER_DIR="$(mktemp -d)"
RENDERED="${RENDER_DIR}/flux-system.yaml"
CRD_SCHEMAS="https://raw.githubusercontent.com/datreeio/CRDs-catalog/b2fda0af6c83ddb67f0f3190d0170c5daac622e6"
trap 'rm -rf "$RENDER_DIR"' EXIT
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
require_command gitleaks
require_command go
require_command helm
require_command kubectl
require_command kubeconform
require_command pytest
require_command python
require_command shfmt
require_command shellcheck

if [[ "$MODE" == "live" ]]; then
	require_command flux
fi

check_manifests() {
	python dev/scripts/ci/render-gitops.py "$RENDER_DIR" --helm --kube-version "$KUBERNETES_VERSION"
	local all_rendered="${RENDER_DIR}/all" file
	for file in "$RENDER_DIR"/*.yaml; do
		case "$file" in */helm-*) continue ;; esac
		printf -- '---\n'
		cat "$file"
	done >"$all_rendered"
	python dev/scripts/ci/validate-gitops-policy.py "$all_rendered"
	dev/scripts/ci/validate-plain-cluster-bootstrap.sh "$all_rendered"
	kubeconform \
		-summary \
		-ignore-missing-schemas \
		-skip CustomResourceDefinition \
		-n 16 \
		-kubernetes-version "$KUBERNETES_VERSION" \
		-schema-location default \
		-schema-location "${CRD_SCHEMAS}/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json" \
		"$RENDER_DIR"/*.yaml
}

check_python() {
	python dev/scripts/ci/restore-drill-status.py --offline
	python dev/scripts/ci/vault-material-status.py --ci
	pytest tests
}

check_go() {
	local controller
	for controller in platform/controllers/*/; do
		(cd "$controller" && go test ./...)
	done
}

check_files() {
	git diff --check
	local shell_files
	mapfile -t shell_files < <(git grep -lIE '^#!.*\b(ba)?sh$' | sort)
	shfmt -d "${shell_files[@]}"
	shellcheck -S warning "${shell_files[@]}"
	# Scan the tracked files only: .local holds real secrets on purpose.
	git checkout-index -a --prefix="${RENDER_DIR}/tree/"
	gitleaks dir --no-banner --redact "${RENDER_DIR}/tree"
}

# The checks do not depend on each other, so they run at the same time.
checks=(manifests python go files)
pids=()
for check in "${checks[@]}"; do
	"check_${check}" >"${RENDER_DIR}/${check}.log" 2>&1 &
	pids+=("$!")
done
failed=()
for index in "${!checks[@]}"; do
	wait "${pids[$index]}" || failed+=("${checks[$index]}")
	section "Check: ${checks[$index]}"
	cat "${RENDER_DIR}/${checks[$index]}.log"
done
if ((${#failed[@]})); then
	printf '\n[FAIL] failed checks: %s\n' "${failed[*]}" >&2
	exit 1
fi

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
	--path ./k8s/clusters/plain-talos 2>&1 | tee "$diff_output"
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

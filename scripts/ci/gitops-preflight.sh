#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MODE="${1:-offline}"
RENDER_DIR="$(mktemp -d)"
RENDERED="${RENDER_DIR}/flux-system.yaml"
CRD_SCHEMAS="https://raw.githubusercontent.com/datreeio/CRDs-catalog/b2fda0af6c83ddb67f0f3190d0170c5daac622e6"
trap 'rm -rf "$RENDER_DIR"' EXIT
NAMESPACE="${FLUX_NAMESPACE:-flux-system}"
# shellcheck source=../../talos/versions.env
source "$ROOT_DIR/talos/versions.env"

usage() {
	cat <<EOF
Usage: $0 [offline|live]

offline  Run repository-only validation suitable for CI and PR review.
live     Also compare every Flux unit with the cluster and check the Secrets from Vault.
         Of a Helm chart it compares the HelmRelease, not the objects the chart creates.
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
require_command helm
require_command kubectl
require_command kubeconform
require_command pytest
require_command python
require_command shfmt
require_command shellcheck
require_command talosctl

if [[ "$MODE" == "live" ]]; then
	require_command flux
fi

check_manifests() {
	python scripts/ci/render-gitops.py "$RENDER_DIR" --helm --kube-version "$KUBERNETES_VERSION"
	local all_rendered="${RENDER_DIR}/all" file
	for file in "$RENDER_DIR"/*.yaml; do
		case "$file" in */helm-*) continue ;; esac
		printf -- '---\n'
		cat "$file"
	done >"$all_rendered"
	python scripts/ci/validate-gitops-policy.py "$all_rendered"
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
	python scripts/ci/restore-drill-status.py --offline
	python scripts/ci/vault-material-status.py --ci
	pytest tests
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

# Throwaway secrets: this proves that the files in talos/ make valid node configs.
check_talos() {
	mkdir "${RENDER_DIR}/talos"
	talosctl gen secrets -o "${RENDER_DIR}/talos/secrets.yaml"
	TALOS_SECRETS="${RENDER_DIR}/talos/secrets.yaml" talos/render.sh "${RENDER_DIR}/talos"
}

# The checks do not depend on each other, so they run at the same time.
checks=(manifests python files talos)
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

# "name path" of every Flux unit, the root included.
units="$(
	python - "$RENDERED" <<'PY'
import sys
from pathlib import Path

import yaml

for document in yaml.safe_load_all(Path(sys.argv[1]).read_text()):
    if document and document["kind"] == "Kustomization":
        print(document["metadata"]["name"], document["spec"]["path"])
PY
)"
[[ -n "$units" ]] || { printf '[FAIL] no Flux units found\n' >&2 && exit 1; }

# Flux does a server dry-run of every object and prints what would change. It exits
# with 1 both for a change and for an error, so the text tells them apart.
diff_unit() {
	local name="$1" path="$2" log="${RENDER_DIR}/diff-$1.log"
	if ! kubectl -n "$NAMESPACE" get "kustomizations.kustomize.toolkit.fluxcd.io/$name" -o name \
		--ignore-not-found >"$log" 2>&1; then
		echo error >"$log.result"
	elif [[ ! -s "$log" ]]; then
		echo new >"$log.result"
	elif flux -n "$NAMESPACE" diff kustomization "$name" --path "$path" --progress-bar=false >"$log" 2>&1; then
		echo same >"$log.result"
	elif grep -q 'identified at least one change' "$log"; then
		echo changed >"$log.result"
	else
		echo error >"$log.result"
	fi
}
export -f diff_unit
export NAMESPACE RENDER_DIR

section "Difference to the cluster"
xargs -P 4 -L 1 bash -c 'diff_unit "$1" "$2"' _ <<<"$units"
live_failed=false
while read -r name _; do
	log="${RENDER_DIR}/diff-${name}.log"
	case "$(cat "$log.result")" in
	same) printf '[PASS] %s: no change\n' "$name" ;;
	new) printf '[WARN] %s: not in the cluster yet, so it cannot be compared\n' "$name" ;;
	changed)
		printf '[PASS] %s: changes to review\n' "$name"
		cat "$log"
		;;
	*)
		printf '[FAIL] %s\n' "$name" >&2
		cat "$log" >&2
		live_failed=true
		;;
	esac
done <<<"$units"

section "Secrets from Vault"
secrets="$(
	python - "$RENDER_DIR" <<'PY'
import sys
from pathlib import Path

import yaml

for path in sorted(Path(sys.argv[1]).glob("*.yaml")):
    if path.name.startswith("helm-"):
        continue
    for document in yaml.safe_load_all(path.read_text()):
        if document and document["kind"] == "ExternalSecret":
            print(document["metadata"]["namespace"], document["metadata"]["name"])
PY
)"
[[ -n "$secrets" ]] || { printf '[FAIL] no ExternalSecrets found\n' >&2 && exit 1; }
while read -r namespace name; do
	if ! found="$(kubectl -n "$namespace" get externalsecret "$name" -o name --ignore-not-found)"; then
		live_failed=true
	elif [[ -z "$found" ]]; then
		printf '[WARN] %s/%s: not in the cluster yet\n' "$namespace" "$name"
	elif kubectl -n "$namespace" wait "externalsecret/$name" --for=condition=Ready --timeout=30s >/dev/null; then
		printf '[PASS] %s/%s is ready\n' "$namespace" "$name"
	else
		live_failed=true
	fi
done <<<"$secrets"

if [[ "$live_failed" == true ]]; then
	printf '\n[FAIL] GitOps live preflight failed\n' >&2
	exit 1
fi

printf '\n[PASS] GitOps live preflight completed\n'

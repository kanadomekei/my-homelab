#!/usr/bin/env bash
# Copy the tokens in .env into Podman secrets, and the engine's key into a file
# that llm-engine.sh and OpenCode read. Run again after changing .env,
# then restart the services.
set -euo pipefail
cd "$(dirname "$0")"
for pair in INFERENCE_API_KEY:inference-api-key ENGINE_API_KEY:engine-api-key WEBUI_SECRET_KEY:webui-secret-key SEARXNG_SECRET:searxng-secret; do
	value="$(grep "^${pair%%:*}=" .env | cut -d= -f2-)"
	[[ -n "$value" ]] || {
		echo "${pair%%:*} is missing in .env" >&2
		exit 1
	}
	printf %s "$value" | ./podman secret create --replace "${pair##*:}" - >/dev/null
	echo "stored ${pair##*:}"
done
(umask 077 && grep '^ENGINE_API_KEY=' .env | cut -d= -f2- | tr -d '\n' >"$HOME/.config/homelab-llm-engine.key")

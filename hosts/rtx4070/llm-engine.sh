#!/usr/bin/env bash
# Run the server of homelab-llm-engine for llm-engine.service. It uses its own
# copy of the repository, so that work in ~/prod does not reach the chat.
set -euo pipefail
cd "$HOME/.local/share/homelab-llm-engine"
ENGINE_API_KEY="$(<"$HOME/.config/homelab-llm-engine.key")"
export ENGINE_API_KEY
exec "$HOME/.pixi/bin/pixi" run --frozen serve --containers on

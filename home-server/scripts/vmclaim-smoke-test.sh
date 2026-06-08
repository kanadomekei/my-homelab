#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

printf '[WARN] vmclaim-smoke-test.sh is deprecated; use computeinstance-smoke-test.sh\n' >&2
exec "$SCRIPT_DIR/computeinstance-smoke-test.sh" "$@"

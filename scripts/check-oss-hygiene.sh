#!/usr/bin/env bash
set -euo pipefail
# Single source of truth: delegate to scripts/check.sh --lint-only
exec bash "$(dirname "$0")/check.sh" --lint-only "$@"

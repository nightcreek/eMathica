#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

exec swift test --package-path "$repo_root/02-Packages/Sampling" "$@"

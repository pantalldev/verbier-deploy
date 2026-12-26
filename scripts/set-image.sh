#!/usr/bin/env bash
# Usage: scripts/set-image.sh sha256:...   Points staging and production at one exact image.
set -euo pipefail
[[ "${1:-}" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "Give a full digest, like sha256:..." >&2; exit 1; }
cd "$(dirname "$0")/.."
for env in staging production; do
  file=corner-shop/$env/kustomization.yaml
  sed -E "s/^( +digest: ).*/\1$1/" "$file" > "$file.new" && mv "$file.new" "$file"
done

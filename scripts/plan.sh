#!/usr/bin/env bash
# Usage: scripts/plan.sh <main> <main with the pull request merged>
# Works out which environment a pull request releases to, and enforces the order: dev, then staging, then production.
set -euo pipefail
digest() { git show "$1:corner-shop/$2/kustomization.yaml" | sed -nE 's/^ +digest: (sha256:[0-9a-f]{64}).*/\1/p'; }
changed=()
for env in dev staging production; do [[ "$(digest "$1" $env)" == "$(digest "$2" $env)" ]] || changed+=("$env"); done
if [[ ${#changed[@]} -eq 0 ]]; then echo "env="; exit 0; fi
[[ ${#changed[@]} -eq 1 ]] || { echo "::error::A release can only change one environment, not: ${changed[*]}" >&2; exit 1; }
env=${changed[0]}
case $env in
  dev) echo "::error::Dev is updated automatically, not by pull request." >&2; exit 1 ;;
  staging) before=dev ;;
  production) before=staging ;;
esac
# The environment before may have moved on since, so look at everything it has run.
history=$(git log -p --format= "$1" -- "corner-shop/$before/kustomization.yaml")
grep -qE "^\+ +digest: $(digest "$2" "$env")( |$)" <<< "$history" || { echo "::error::$env can only get an image that has been in $before." >&2; exit 1; }
echo "env=$env"
echo "live=ghcr.io/pantalldev/corner-shop/app@$(digest "$1" "$env")"
echo "new=ghcr.io/pantalldev/corner-shop/app@$(digest "$2" "$env")"

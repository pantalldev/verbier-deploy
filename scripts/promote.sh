#!/usr/bin/env bash
# Usage: scripts/promote.sh staging|production
# Opens a pull request that copies one image from the environment before it: dev to staging, or staging to production.
set -euo pipefail
cd "$(dirname "$0")/.."
to=${1:-}
case "$to" in staging) from=dev ;; production) from=staging ;; *) echo "Usage: scripts/promote.sh staging|production" >&2; exit 1 ;; esac
[[ -z $(git status --porcelain) ]] || { echo "Commit or stash your changes first." >&2; exit 1; }
git fetch -q origin main
line() { git show "origin/main:corner-shop/$1/kustomization.yaml" | grep -E '^ +digest: '; }
new=$(line "$from")
[[ "$new" != "$(line "$to")" ]] || { echo "$to already runs the image in $from."; exit 0; }
commit=$(sed -E 's/.*# ([0-9a-f]+) .*/\1/' <<< "$new") title=$(sed -E 's/.*# [0-9a-f]+ //' <<< "$new")
name=$(tr "[:lower:]" "[:upper:]" <<< "${to:0:1}")${to:1}
start=$(git branch --show-current)
git switch -q -C "release/$to-$commit" origin/main
file=corner-shop/$to/kustomization.yaml
NEW="$new" awk '/^ +digest: / { print ENVIRON["NEW"]; next } { print }' "$file" > "$file.new" && mv "$file.new" "$file"
git commit -qam "$name: $title"
git push -q -u origin HEAD
gh pr create --title "$name: $title" --body "Moves the image from commit \`$commit\` from $from to $to."
git switch -q "$start"

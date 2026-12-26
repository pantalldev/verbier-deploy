#!/usr/bin/env bash
# Usage: scripts/rehearse.sh <live commit> <new commit>
# In a throwaway cluster: Argo CD deploys the live commit, then the new one, to staging and then production.
set -euo pipefail
live=$1 new=$2
say() { echo "$*"; echo "$*" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"; }
digest() { git show "$1:corner-shop/$2/kustomization.yaml" | sed -nE 's/^ +digest: //p'; }

# Waits until an environment has finished moving to a commit's image. Fails if the rollout is stopped.
settle() {
  local env=$1 want; want=$(digest "$2" "$env")
  for _ in $(seq 1 120); do
    read -r image phase generation seen < <(kubectl -n "$env" get rollout corner-shop -o jsonpath='{.spec.template.spec.containers[0].image} {.status.phase} {.metadata.generation} {.status.observedGeneration}' 2>/dev/null) || true
    if [[ "${image:-}" == *"@$want" && "${generation:-a}" == "${seen:-b}" ]]; then
      [[ "$phase" == Healthy ]] && return 0
      [[ "$phase" == Degraded ]] && return 1
    fi
    sleep 2
  done
  echo "Timed out waiting for $env" >&2
  kubectl -n argocd get applications >&2; kubectl -n "$env" get rollout,pods >&2
  exit 2
}
point() {
  kubectl -n argocd patch application "$1" --type merge -p "{\"spec\":{\"source\":{\"targetRevision\":\"$2\"}}}" > /dev/null
  kubectl -n argocd annotate application "$1" argocd.argoproj.io/refresh=hard --overwrite > /dev/null
}

kubectl apply -f argocd/project.yaml
for env in staging production; do sed "s/targetRevision: main/targetRevision: $live/" "argocd/$env.yaml" | kubectl apply -f -; done
for env in staging production; do settle "$env" "$live"; say "- $env is running the live image"; done
[[ "$live" == "$new" ]] && exit 0

for env in staging production; do
  point "$env" "$new"
  if settle "$env" "$new"; then say "- $env moved to the new image"; continue; fi
  say "- **$env stopped the rollout and went back to the live image**"
  kubectl -n "$env" logs -l job-name --tail 10 2>/dev/null | sed 's/^/    /' | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}" || true
  sleep 5
  serving=$(kubectl -n "$env" get pods -l app=corner-shop --field-selector status.phase=Running -o jsonpath='{range .items[*]}{.spec.containers[0].image}{"\n"}{end}' | sort | uniq -c)
  say "- Pods now running: $serving"
  exit 1
done

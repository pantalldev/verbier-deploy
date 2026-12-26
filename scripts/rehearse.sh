#!/usr/bin/env bash
# Usage: scripts/rehearse.sh <environment> <live commit> <new commit> [result.json]
# In a throwaway cluster: Argo CD deploys the environment as it is now, then as the new commit wants it.
set -euo pipefail
env=$1 live=$2 new=$3 out=${4:-/dev/null}
work=$(mktemp -d); touch "$work/timeline" "$work/tests"
outcome=unfinished restored=null sampler=
say() { echo "$*"; echo "$*" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"; }
digest() { git show "$1:corner-shop/$env/kustomization.yaml" | sed -nE 's/^ +digest: (sha256:[0-9a-f]{64}).*/\1/p'; }
was=$(digest "$live") want=$(digest "$new")
k() { kubectl -n "$env" "$@"; }

save() {
  [[ -z "$sampler" ]] || kill "$sampler" 2>/dev/null || true
  jq -n --arg env "$env" --arg outcome "$outcome" --argjson restored "$restored" --slurpfile tests "$work/tests" --slurpfile timeline "$work/timeline" \
    '{env: $env, outcome: $outcome, restored: $restored, tests: $tests, timeline: $timeline}' > "$out"
}
trap save EXIT

# Ready pods on each image, as {"live": 3, "next": 1, "other": 0}. Pods that are shutting down don't count.
pods() {
  k get pods -l app=corner-shop -o json | jq -c --arg was "$was" --arg want "$want" '
    [.items[] | select(.metadata.deletionTimestamp == null) | {image: .spec.containers[0].image, ready: (.status.containerStatuses[0].ready // false)}]
    | {live: map(select(.ready and (.image | endswith($was)))) | length, next: map(select(.ready and (.image | endswith($want)))) | length, total: length}'
}
# True when every pod is ready and on one image.
all_on() { [[ $(pods | jq --argjson n "$(k get rollout corner-shop -o jsonpath='{.spec.replicas}')" ".$1 == \$n and .total == \$n") == true ]]; }

# Waits until the rollout for an image has finished. Returns 1 if it was stopped.
settle() {
  local image phase generation seen
  for _ in $(seq 1 180); do
    read -r image phase generation seen < <(k get rollout corner-shop -o jsonpath='{.spec.template.spec.containers[0].image} {.status.phase} {.metadata.generation} {.status.observedGeneration}' 2>/dev/null) || true
    if [[ "${image:-}" == *"@$1" && "${generation:-a}" == "${seen:-b}" ]]; then
      [[ "$phase" == Healthy ]] && all_on "$2" && return 0
      [[ "$phase" == Degraded ]] && return 1
    fi
    sleep 1
  done
  echo "Timed out waiting for $env" >&2
  exit 2
}

kubectl apply -f argocd/project.yaml
sed "s/targetRevision: main/targetRevision: $live/" "argocd/$env.yaml" | kubectl apply -f -
settle "$was" live
say "- $env is running the current image"

begin=$(date +%s)
while true; do pods | jq -c --argjson t $(($(date +%s) - begin)) '{t: $t, live, next}' >> "$work/timeline" || true; sleep 1; done 2>/dev/null &
sampler=$!
sleep 2
kubectl -n argocd patch application "$env" --type merge -p "{\"spec\":{\"source\":{\"targetRevision\":\"$new\"}}}" > /dev/null
kubectl -n argocd annotate application "$env" argocd.argoproj.io/refresh=hard --overwrite > /dev/null

if settle "$want" next; then
  outcome=released
  say "- Every pod is on the new image"
else
  outcome=rolled_back restored=false
  for _ in $(seq 1 60); do all_on live && { restored=true; break; }; sleep 1; done
  say "- **The rollout was stopped.** Every pod back on the current image: $restored"
fi
sleep 2

# What each canary test saw. The step number in its name says how far the rollout had got.
steps=$(k get rollout corner-shop -o json | jq -c '.spec.strategy.canary.steps // []')
for run in $(k get analysisruns --sort-by=.metadata.creationTimestamp -o name); do
  json=$(k get "$run" -o json)
  job=$(jq -r '.status.metricResults[0].measurements[0].metadata["job-name"] // empty' <<< "$json")
  log=$([[ -z "$job" ]] || k logs "job/$job" 2>/dev/null || true)
  jq -c --argjson steps "$steps" --arg log "$log" '(.metadata.name | split("-") | last | tonumber) as $i | {weight: ($steps[$i - 1].setWeight // 0), passed: (.status.phase == "Successful"), log: $log}' <<< "$json" | tee -a "$work/tests"
done
[[ $outcome == released ]]

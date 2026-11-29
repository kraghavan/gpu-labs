#!/usr/bin/env bash
# E2: day-2 behaviours against the cluster left running by `02-e1-quickstart.sh <id> --keep`.
# Run as user `nvke` ON the VM:  03-e2-day2.sh
# Writes ~/runs/e2/{results.tsv,events.tsv,<test>.log,bodies/}.
# Order matters: non-destructive first; E2e (label) must finish before any node is replaced;
# E2a (etcd encryption rollout, irreversible) runs last.
set -uo pipefail

WORK=$HOME/work/nvke
export PATH=/usr/local/go/bin:$WORK/cli/bin:$PATH
API=http://localhost:8080
KC=$WORK/my-cluster.kubeconfig
OUT=$HOME/runs/e2; B=$OUT/bodies
mkdir -p "$OUT" "$B"
RES=$OUT/results.tsv; EVT=$OUT/events.tsv
[[ -f $RES ]] || printf 'test\tprediction\texpected\tobserved\tauto_verdict\n' > "$RES"
[[ -f $EVT ]] || printf 'epoch\tutc\ttest\tevent\n' > "$EVT"

ev()  { printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$(date -u +%T)" "$1" "$2" | tee -a "$EVT"; }
res() { printf '%s\t%s\t%s\t%s\t%s\n' "$@" | tee -a "$RES"; }
k()   { kubectl --kubeconfig "$KC" "$@"; }

tok() {  # fresh token every call: delete cache, let nvkectl mint one (10 min validity)
  rm -f ~/.cache/nvkectl/tokens.json
  nvkectl get clusters >/dev/null 2>&1
  jq -r --arg u "$API" '.[$u].token' ~/.cache/nvkectl/tokens.json
}
api() {  # api <METHOD> <path> <body-file-tag> [json] -> prints HTTP code; body saved to bodies/<tag>.json
  local m=$1 p=$2 tag=$3 d=${4:-}
  local args=(-s -o "$B/$tag.json" -w '%{http_code}' -X "$m" "$API$p" -H "Authorization: Bearer $(tok)")
  [[ -n $d ]] && args+=(-H 'Content-Type: application/json' --data "$d")
  curl "${args[@]}"
}
nodes_json() { curl -s "$API/api/nodes?nodePoolID=$POOL_ID" -H "Authorization: Bearer $(tok)"; }
workers() { nodes_json | jq -r '.nodes[] | [.id, .name, .conditions.provisioned.status, .conditions.kubernetesReady.status, (.conditions.markedForRecycling.status // "-")] | @tsv'; }

CLUSTER_ID=$(nvkectl get clusters | awk '$1=="my-cluster"{print $5}')
POOL_ID=$(nvkectl get nodepools --cluster my-cluster | awk '$1=="worker"{print $NF}')
echo "cluster=$CLUSTER_ID pool=$POOL_ID" | tee "$OUT/ids.txt"
[[ -n $CLUSTER_ID && -n $POOL_ID ]] || { echo "cluster or pool not found"; exit 1; }
k get nodes -o wide | tee "$OUT/nodes-start.txt"
workers | tee "$OUT/workers-start.tsv"

# ---------------------------------------------------------------- E2g
e2g() {
  ev E2g start
  local out rc
  for p in 'maxSurge: 1' 'recycleBudget: 1' 'kubernetesVersion: 1.36.3'; do
    out=$(nvkectl patch nodepool worker -c my-cluster -p "$p" 2>&1); rc=$?
    echo "--- patch '$p' rc=$rc"; echo "$out"
    res E2g P1.5d "reject '$p'" "rc=$rc: $(head -1 <<<"$out")" "$([[ $rc -ne 0 ]] && echo PASS || echo FAIL)"
  done
  out=$(nvkectl patch nodepool worker -c my-cluster -p 'desiredNodeCount: 1' 2>&1); rc=$?
  echo "--- control: desiredNodeCount rc=$rc"; echo "$out"
  res E2g control "accept desiredNodeCount" "rc=$rc: $(head -1 <<<"$out")" "$([[ $rc -eq 0 ]] && echo PASS || echo FAIL)"
  ev E2g end
}

# ---------------------------------------------------------------- E2b
e2b() {
  ev E2b start
  local src=$WORK/cli/examples/nico-mock-cluster.yaml d=$OUT/specs; mkdir -p "$d"
  # renamed copies so a duplicate-name error cannot mask the field under test
  mk() { sed "s/my-cluster/$1/g" "$src" > "$d/$1.yaml"; }
  cp "$src" "$d/dup.yaml"
  mk e2b-surge;  sed -i 's/^controlPlaneConfig:$/controlPlaneConfig:\n  maxSurge: 2/' "$d/e2b-surge.yaml"
  mk e2b-vippod; printf 'network:\n  podCIDR: 172.31.0.0/16\n' >> "$d/e2b-vippod.yaml"
  mk e2b-vipsvc; printf 'network:\n  serviceCIDR: 172.31.0.0/16\n' >> "$d/e2b-vipsvc.yaml"
  mk e2b-smallpod; printf 'network:\n  podCIDR: 10.200.0.0/23\n' >> "$d/e2b-smallpod.yaml"
  sed -i 's/desiredNodeCount: 1/desiredNodeCount: 3/' "$d/e2b-smallpod.yaml"
  local before after name out rc code
  before=$(nvkectl get clusters | tail -n +2 | wc -l)
  for f in dup e2b-surge e2b-vippod e2b-vipsvc e2b-smallpod; do
    name=$(awk '/^name:/{print $2; exit}' "$d/$f.yaml")
    code=$(python3 -c 'import sys,yaml,json; print(json.dumps(yaml.safe_load(open(sys.argv[1]))))' "$d/$f.yaml" > "$d/$f.json" \
           && curl -s -o "$B/E2b-$f.json" -w '%{http_code}' -X POST "$API/api/clusters" \
                -H "Authorization: Bearer $(tok)" -H 'Content-Type: application/json' --data @"$d/$f.json")
    out=$(nvkectl create cluster -f "$d/$f.yaml" 2>&1); rc=$?   # also via CLI, as the docs show
    echo "--- $f: http=$code body=$(cat "$B/E2b-$f.json")"; echo "    nvkectl rc=$rc: $out"
    res E2b P1.3b "$f -> 400, nothing created" "http=$code msg=$(jq -r '.message // .' "$B/E2b-$f.json" 2>/dev/null | head -c 160)" \
        "$([[ $code == 400 ]] && echo PASS || echo FAIL)"
  done
  sleep 5; after=$(nvkectl get clusters | tail -n +2 | wc -l)
  nvkectl get clusters
  res E2b P1.3b "cluster count unchanged" "before=$before after=$after" "$([[ $before -eq $after ]] && echo PASS || echo FAIL)"
  res E2b P1.3c "unknown release accepted, fails later" "mock spec has no 'release' field (infra payload)" "NOT_TESTABLE"
  ev E2b end
}

# ---------------------------------------------------------------- E2e (start) / E2e (check)
W0FILE=$OUT/w0.txt   # persisted: functions run in pipeline subshells
e2e_start() {
  local W0; W0=$(k get nodes -l tier=compute -o name | head -1 | cut -d/ -f2); echo "$W0" > "$W0FILE"
  echo "worker with tier=compute: $W0"
  [[ -n $W0 ]] || { res E2e P1.5b "label present at start" "no node has tier=compute" FAIL; return; }
  k label node "$W0" tier-; ev E2e "removed tier label from $W0"
}
e2e_check() {
  local W0; W0=$(cat "$W0FILE" 2>/dev/null); [[ -n $W0 ]] || return
  local v; v=$(k get node "$W0" -o jsonpath='{.metadata.labels.tier}' 2>&1)
  ev E2e "check label on $W0: '${v}'"
  res E2e P1.5b "label not re-applied after >=10 min" "tier='${v}'" "$([[ -z $v ]] && echo PASS || echo FAIL)"
}

# ---------------------------------------------------------------- E2f + E2c
e2f_e2c() {
  ev E2f "scale worker pool to 2"
  nvkectl patch nodepool worker -c my-cluster -p 'desiredNodeCount: 2'
  local deadline=$(( $(date +%s) + 1200 ))
  until [[ $(k get nodes --no-headers 2>/dev/null | awk '$3!~/control-plane/ && $2=="Ready"' | wc -l) -ge 2 ]]; do
    [[ $(date +%s) -ge $deadline ]] && { res E2f setup "2 workers Ready" "timeout" FAIL; return; }; sleep 5
  done
  ev E2f "2 workers Ready"; k get nodes
  ev E2f "scale worker pool down to 1"
  nvkectl patch nodepool worker -c my-cluster -p 'desiredNodeCount: 1'
  sleep 300
  local n; n=$(k get nodes --no-headers | awk '$3!~/control-plane/' | wc -l)
  ev E2f "workers after 5 min at desired=1: $n"; k get nodes
  res E2f P1.5c "no Ready worker removed after lowering count" "workers=$n after 300s" "$([[ $n -ge 2 ]] && echo PASS || echo FAIL)"

  # E2c on the newer worker (not W0)
  ev E2c start
  local W0; W0=$(cat "$W0FILE" 2>/dev/null)
  local W1 W1ID; W1=$(k get nodes --no-headers --sort-by=.metadata.creationTimestamp | awk '$3!~/control-plane/{n=$1} END{print n}')
  [[ $W1 == "$W0" ]] && { res E2c P1.4 "second worker differs from W0" "W1==W0" FAIL; return; }
  W1ID=$(nodes_json | jq -r --arg n "$W1" '.nodes[] | select(.name==$n) | .id')
  echo "drain target: $W1 ($W1ID)"
  k create deployment pdb-test --image=registry.k8s.io/pause:3.10 --replicas=1
  k patch deployment pdb-test -p "{\"spec\":{\"template\":{\"spec\":{\"nodeSelector\":{\"kubernetes.io/hostname\":\"$W1\"}}}}}"
  k create poddisruptionbudget pdb-test --selector=app=pdb-test --min-available=1
  k rollout status deployment/pdb-test --timeout=300s || { res E2c P1.4 "pdb pod Running" "not running" FAIL; return; }
  sleep 5
  local POD; POD=$(k get pods -l app=pdb-test --field-selector=status.phase=Running -o name | head -1 | cut -d/ -f2)
  k get pods -o wide -l app=pdb-test
  local t0 code; t0=$(date +%s); code=$(api DELETE "/api/nodes/$W1ID" E2c-delete)
  ev E2c "DELETE node $W1 -> http $code"
  local t_cordon="" t_gone="" now
  while :; do
    now=$(date +%s)
    [[ -z $t_cordon && $(k get node "$W1" -o jsonpath='{.spec.unschedulable}' 2>/dev/null) == true ]] && { t_cordon=$now; ev E2c "node cordoned (+$((now-t0))s)"; }
    if ! k get pod "$POD" >/dev/null 2>&1; then t_gone=$now; ev E2c "pod $POD gone (+$((now-t0))s)"; break; fi
    [[ $((now-t0)) -gt 600 ]] && { ev E2c "pod still present after 600s"; break; }
    sleep 2
  done
  local dt="n/a"; [[ -n $t_gone && -n $t_cordon ]] && dt=$((t_gone - t_cordon))
  res E2c P1.4 "PDB pod force-deleted ~100s after evictions start (+/-15s)" \
      "http=$code cordon=+$(( ${t_cordon:-$t0} - t0 ))s gone=+$(( ${t_gone:-$now} - t0 ))s cordon->gone=${dt}s" \
      "$([[ $dt != n/a && $dt -ge 85 && $dt -le 115 ]] && echo PASS || echo CHECK)"
  # replacement behaviour: pool now 1 node at desired=1 -> no replacement expected
  sleep 120; ev E2c "workers 120s after delete: $(k get nodes --no-headers | awk '$3!~/control-plane/' | wc -l)"
  k delete pdb pdb-test; k delete deployment pdb-test
  ev E2c end
}

# ---------------------------------------------------------------- E2d
e2d() {
  ev E2d start
  local c
  c=$(api PATCH "/api/nodePools/$POOL_ID" E2d-budget '{"recycleBudget": 1}'); ev E2d "recycleBudget=1 -> http $c"
  c=$(api PATCH "/api/nodePools/$POOL_ID" E2d-version '{"kubernetesVersion": "1.36.3"}'); ev E2d "kubernetesVersion=1.36.3 -> http $c"
  local t0=$(date +%s) marked="" cond=""
  local names_before; names_before=$(k get nodes --no-headers | awk '$3!~/control-plane/{print $1}' | sort | tr '\n' ' ')
  while [[ $(( $(date +%s) - t0 )) -lt 900 ]]; do
    if [[ -z $marked ]] && workers | awk -F'\t' '$5=="True"' | grep -q .; then marked=$(date +%s); ev E2d "markedForRecycling=True (+$((marked-t0))s)"; fi
    if [[ -z $cond ]] && k get nodes -o json | jq -e '.items[].status.conditions[]? | select(.type=="nvke.nvidia.com/NeedsRecycle" and .status=="True")' >/dev/null; then
      cond=$(date +%s); ev E2d "node condition NeedsRecycle=True (+$((cond-t0))s)"; fi
    sleep 10
  done
  local names_after cordoned
  names_after=$(k get nodes --no-headers | awk '$3!~/control-plane/{print $1}' | sort | tr '\n' ' ')
  cordoned=$(k get nodes -o json | jq -r '[.items[] | select(.spec.unschedulable==true) | .metadata.name] | join(",")')
  workers | tee "$OUT/workers-e2d.tsv"
  res E2d P1.5 "marked, never drained/deleted within 15 min" \
      "marked=$([[ -n $marked ]] && echo "+$((marked-t0))s" || echo no) cond=$([[ -n $cond ]] && echo yes || echo no) before=[$names_before] after=[$names_after] cordoned=[$cordoned]" \
      "$([[ -n $marked && "$names_before" == "$names_after" && -z $cordoned ]] && echo PASS || echo CHECK)"
  api PATCH "/api/nodePools/$POOL_ID" E2d-revert '{"recycleBudget": 0, "kubernetesVersion": "1.36.4"}' >/dev/null
  ev E2d end
}

# ---------------------------------------------------------------- E2a (last: irreversible)
e2a() {
  ev E2a start
  local c1 c2
  c1=$(api PATCH "/api/clusters/$CLUSTER_ID" E2a-first '{"enableEtcdEncryption": true}')
  c2=$(api PATCH "/api/clusters/$CLUSTER_ID" E2a-second '{"enableCPNodeRecycling": true}')
  ev E2a "first PATCH http=$c1, second PATCH http=$c2"
  nvkectl get clusters
  res E2a P1.3 "second PATCH during operation -> 409 naming the operation" \
      "first=$c1 second=$c2 msg=$(jq -r '.message // .' "$B/E2a-second.json" 2>/dev/null | head -c 160)" \
      "$([[ $c2 == 409 ]] && echo PASS || echo FAIL)"
  ev E2a end
}

# ---------------------------------------------------------------- run
ONLY=${1:-all}
run() { [[ $ONLY == all || $ONLY == "$1" ]] && "$1" 2>&1 | tee "$OUT/$1.log"; }
run e2g
run e2b
if [[ $ONLY == all ]]; then
  e2e_start 2>&1 | tee "$OUT/e2e.log"; T_LABEL=$(date +%s)
  e2f_e2c 2>&1 | tee "$OUT/e2f_e2c.log"
  while [[ $(( $(date +%s) - T_LABEL )) -lt 600 ]]; do sleep 10; done   # E2e needs >= 10 min
  e2e_check 2>&1 | tee -a "$OUT/e2e.log"
fi
run e2d
run e2a
echo "E2 complete"; column -t -s $'\t' "$RES"

#!/usr/bin/env bash
# E1: NVKE quickstart-local, end to end, following docs/get-started/quickstart-local.md literally.
# Run as user `nvke` ON the VM:  02-e1-quickstart.sh <run-id> [--keep]
#   --keep  leave the workload cluster and management plane running (for E2); skip clean-up.
# Writes ~/runs/<run-id>/{stages.tsv,timeline.tsv,meta.txt,*.log}.
# Stops at the first failing stage. It never applies fixes; fixes are made by hand and logged in the post.
set -uo pipefail

RUN_ID=${1:?usage: 02-e1-quickstart.sh <run-id> [--keep]}
KEEP=${2:-}
SHA=9b78436703480fc0de09705a0bcb99e8cc4040ce
REPO=https://github.com/dsx-ai-factory/nvke.git
OUT=$HOME/runs/$RUN_ID
WORK=$HOME/work
export PATH=/usr/local/go/bin:$HOME/go/bin:$WORK/nvke/cli/bin:$PATH

mkdir -p "$OUT"
STAGES=$OUT/stages.tsv; TIMELINE=$OUT/timeline.tsv
printf 'stage\tstart_epoch\tend_epoch\tseconds\trc\n' > "$STAGES"
printf 'epoch\tevent\tdetail\n' > "$TIMELINE"
ev() { printf '%s\t%s\t%s\n' "$(date +%s)" "$1" "${2:-}" >> "$TIMELINE"; }

stage() {  # stage <name> <command...>
  local name=$1; shift
  local t0 t1 rc
  t0=$(date +%s); echo "=== [$(date -u +%T)] $name"
  ( "$@" ) > "$OUT/$name.log" 2>&1; rc=$?
  t1=$(date +%s)
  printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$t0" "$t1" $((t1-t0)) "$rc" >> "$STAGES"
  echo "    rc=$rc  $((t1-t0))s"
  if [[ $rc -ne 0 ]]; then
    echo "STOPPED at stage '$name' (rc=$rc). Last 30 lines of $OUT/$name.log:"; tail -30 "$OUT/$name.log"
    ev stopped "$name rc=$rc"; exit "$rc"
  fi
}

poll() {  # poll <timeout-s> <interval-s> <command...> : rerun until success
  local deadline=$(( $(date +%s) + $1 )) iv=$2; shift 2
  until "$@"; do [[ $(date +%s) -ge $deadline ]] && return 124; sleep "$iv"; done
}

{
  echo "run_id: $RUN_ID"; echo "nvke_sha: $SHA"; echo "started_utc: $(date -u +%FT%TZ)"
  echo "host: $(hostname) $(nproc) cpu $(free -g | awk '/^Mem:/{print $2}')G"
  echo "docker_images_before: $(docker image ls -q | wc -l)"
  echo "go_modcache_before_mb: $(du -sm "$(go env GOMODCACHE)" 2>/dev/null | cut -f1 || echo 0)"
} > "$OUT/meta.txt"
ev run_start "$RUN_ID"

[[ -e $WORK ]] && { echo "$WORK exists; clean up the previous run first"; exit 2; }
mkdir -p "$WORK"; cd "$WORK"

# --- Prepare the machine
s_clone()   { git init -q nvke && cd nvke && git remote add origin "$REPO" && git fetch -q --depth 1 origin "$SHA" && git checkout -q FETCH_HEAD && git log -1 --format='%H %cs'; }
s_inotify() { sysctl fs.inotify.max_user_instances; sudo sysctl -w fs.inotify.max_user_instances=1024; }
s_hostup()  { cd nvke && make -C controller host-up; }
s_cli()     { cd nvke && make -C cli build && cli/bin/nvkectl config view; }
stage 01-clone   s_clone
stage 02-inotify s_inotify
stage 03-host-up s_hostup
stage 04-cli-build s_cli

# --- Get the CAPNICo source
s_capnico() {
  cd nvke
  local dir; dir="$(go mod download -json github.com/dsx-ai-factory/cluster-api-provider-nico | jq -r .Dir)"
  echo "CAPNICO_MODULE_DIR=$dir"
  mkdir ../nvke-quickstart-capnico && cp -R "$dir/." ../nvke-quickstart-capnico/ && chmod -R u+w ../nvke-quickstart-capnico
  test -f ../nvke-quickstart-capnico/chart/Chart.yaml
}
stage 05-capnico s_capnico

# --- Start the management cluster
s_tiltcfg() {
  cd nvke
  cat > controller/tilt_config.json <<'EOF'
{
  "providers": ["capi_core", "bgp-containers", "nico"],
  "nico_sim_backends": ["container"],
  "capnico_source_dir": "../../nvke-quickstart-capnico"
}
EOF
  cp controller/.env.tilt.example controller/.env.tilt
  sed -i -e 's/^DGXC_TENANT_USER=$/DGXC_TENANT_USER=example-user/' \
         -e 's/^\(DGXC_TENANT_PASSWORD\|CNPG_SUPERUSER_PASSWORD\|CNPG_CLOUD_PASSWORD\|CNPG_TEMPORAL_PASSWORD\)=$/\1=example-password/' \
         controller/.env.tilt
  for v in DGXC_TENANT_USER DGXC_TENANT_PASSWORD CNPG_SUPERUSER_PASSWORD CNPG_CLOUD_PASSWORD CNPG_TEMPORAL_PASSWORD; do
    grep -q "^$v=..*" controller/.env.tilt || { echo "$v still empty or missing"; return 1; }
  done
  echo ok
}
s_capdup() { cd nvke && make -C controller capd-up; }
stage 06-tilt-config s_tiltcfg
stage 07-capd-up s_capdup

ev tilt_start
( cd "$WORK/nvke/controller" && nohup tilt up --stream > "$OUT/tilt.log" 2>&1 & echo $! > "$WORK/tilt.pid" )
s_tiltwait() {
  cd nvke/controller
  sleep 20
  tilt wait --for=condition=Ready uiresource --all --timeout=60m; rc=$?
  tilt get uiresources 2>&1
  return $rc
}
stage 08-tilt-ready s_tiltwait

# --- Create a workload cluster
s_site() {
  cd nvke
  kubectl config view --raw --minify --context kind-controller-capi > local-mgmt.kubeconfig && chmod 600 local-mgmt.kubeconfig
  nvkectl config set-site --name local --url http://localhost:8080 --kubeconfig "$PWD/local-mgmt.kubeconfig"
}
s_providers() { poll 900 10 bash -c 'nvkectl get providers | tee /dev/stderr | grep -E "^nico\b.*\bCONFIGURED\b" | grep -v NOT-CONFIGURED'; }
stage 09-set-site s_site
stage 10-providers s_providers

s_create() { cd nvke && nvkectl create cluster -f cli/examples/nico-mock-cluster.yaml; }
ev create_request
stage 11-create s_create

s_provisioned() {
  local deadline=$(( $(date +%s) + 2700 )) st
  while :; do
    st=$(nvkectl get clusters 2>&1 | awk '$1=="my-cluster"{print $4}')
    echo "$(date -u +%T) status=$st"
    case "$st" in
      Provisioned) ev provisioned; return 0;;
      ProvisioningFailed|*Failed*) ev provisioning_failed "$st"; return 1;;
    esac
    [[ $(date +%s) -ge $deadline ]] && return 124
    sleep 5
  done
}
stage 12-provisioned s_provisioned

s_kubeconfig() { cd nvke && nvkectl get kubeconfig my-cluster --output-file my-cluster.kubeconfig; }
stage 13-kubeconfig s_kubeconfig

s_nodes() {
  cd nvke
  local deadline=$(( $(date +%s) + 2700 )) out total ready first_seen=""
  while :; do
    out=$(kubectl --kubeconfig my-cluster.kubeconfig get nodes --no-headers 2>&1)
    total=$(grep -c . <<<"$out"); ready=$(awk '$2=="Ready"' <<<"$out" | wc -l)
    [[ -z $first_seen && $total -ge 1 && $out != *rror* ]] && { first_seen=1; ev nodes_visible "$total"; }
    echo "$(date -u +%T) nodes=$total ready=$ready"
    if [[ $total -ge 2 && $ready -eq $total ]]; then ev all_nodes_ready "$total"; echo "$out"; return 0; fi
    [[ $(date +%s) -ge $deadline ]] && { echo "$out"; return 124; }
    sleep 5
  done
}
stage 14-nodes-ready s_nodes
ev run_ready

# Gap between Provisioned and all nodes Ready (P1.1)
awk -F'\t' '$2=="provisioned"{p=$1} $2=="all_nodes_ready"{r=$1} $2=="run_start"{s=$1}
  END{printf "provisioned_to_ready_s: %d\nrun_start_to_ready_s: %d\n", r-p, r-s}' "$TIMELINE" | tee -a "$OUT/meta.txt"

if [[ "$KEEP" == "--keep" ]]; then echo "KEEP set: leaving cluster and Tilt running"; ev kept; exit 0; fi

# --- Clean up (keeps Docker images and the Go module cache: that is what makes the next run "warm")
s_cleanup() {
  cd nvke
  nvkectl delete cluster my-cluster
  poll 1200 10 bash -c '! nvkectl get clusters 2>/dev/null | grep -q "^my-cluster\b"'
  kill "$(cat "$WORK/tilt.pid")" 2>/dev/null; sleep 5; pkill -f "tilt up" || true
  make -C controller kind-down
  make -C controller bgp-containers-down
  docker rm -f registry-mirror registry-k8s-mirror || true
  docker network rm kind || true
  rm -f /tmp/cwe-nico-sim ~/.cache/cwe-nico-sim
  rm -f ~/.config/nvkectl/config.yaml   # fresh VM: 'local' is the only site
}
stage 15-cleanup s_cleanup
cd "$HOME" && rm -rf "$WORK"
echo "docker_images_after: $(docker image ls -q | wc -l)" >> "$OUT/meta.txt"
ev run_end
echo "E1 run $RUN_ID complete"

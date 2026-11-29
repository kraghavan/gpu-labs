#!/usr/bin/env bash
# Tear down the quickstart left running by `02-e1-quickstart.sh <id> --keep` (after E2).
# Follows the "Clean up" section of docs/get-started/quickstart-local.md. Run as `nvke` ON the VM.
# Keeps Docker images (E3 clears build caches itself). Logs to ~/runs/teardown.log.
set -uo pipefail
WORK=$HOME/work/nvke
export PATH=/usr/local/go/bin:$WORK/cli/bin:$PATH
exec > >(tee "$HOME/runs/teardown.log") 2>&1
cd "$WORK" || { echo "no $WORK"; exit 1; }
date -u +%T
nvkectl delete cluster my-cluster
for i in $(seq 1 120); do nvkectl get clusters 2>/dev/null | grep -q '^my-cluster\b' || break; sleep 10; done
nvkectl get clusters
tmux kill-session -t e1r3 2>/dev/null; pkill -x tilt || true
make -C controller kind-down
make -C controller bgp-containers-down
docker rm -f registry-mirror registry-k8s-mirror || true
docker network rm kind || true
rm -f /tmp/cwe-nico-sim ~/.cache/cwe-nico-sim ~/.config/nvkectl/config.yaml
cd "$HOME" && rm -rf "$HOME/work"
echo "--- left running:"; docker ps --format '{{.Names}}'; kind get clusters
date -u +%T; echo "teardown complete"

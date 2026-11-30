#!/usr/bin/env bash
# E3: NVKR local build, twice, from the same pinned commit, then compare.
# Run as user `nvke` ON the VM, AFTER E2 and after the NVKE quickstart is torn down:
#   05-e3-nvkr-build.sh
# Follows nvkr docs/quickstart.md: `bash scripts/nvkr-quickstart.sh` (with --install-go, the
# documented flag for non-interactive shells). Build B runs after clearing Docker build cache,
# unused Docker volumes, the Go build cache and any NVKR cache, so it is a clean (no-cache) build.
# Writes ~/runs/e3/{A,B}/ and ~/runs/e3/compare.txt.
set -uo pipefail
SHA=30c7e9eff4c6af5924fd401552bb86f1f394ff47
REPO=https://github.com/dsx-ai-factory/nvkr.git
OUT=$HOME/runs/e3; mkdir -p "$OUT"

build() {  # build <A|B>
  local id=$1; local dir=$HOME/e3/$id o=$OUT/$id; mkdir -p "$o"
  rm -rf "$dir"; mkdir -p "$dir"; cd "$dir"
  git init -q nvkr && cd nvkr && git remote add origin "$REPO" && git fetch -q --depth 1 origin "$SHA" && git checkout -q FETCH_HEAD
  { echo "nvkr_sha: $(git rev-parse HEAD)"; echo "go_version_file: $(cat .go-version)"; echo "start_utc: $(date -u +%FT%TZ)"
    echo "docker_build_cache: $(docker system df --format '{{.Type}} {{.Size}}' | grep -i 'build cache')"; } > "$o/meta.txt"
  local t0=$(date +%s)
  unset GIT_CONFIG_COUNT
  bash scripts/nvkr-quickstart.sh --install-go < /dev/null > "$o/build.log" 2>&1; local rc=$?
  local t1=$(date +%s)
  echo "rc: $rc" >> "$o/meta.txt"; echo "seconds: $((t1-t0))" >> "$o/meta.txt"
  grep -E "status:|observed outputs:" "$o/build.log" | tail -2 | tee -a "$o/meta.txt"
  [[ $rc -eq 0 ]] || { echo "build $id failed rc=$rc"; tail -30 "$o/build.log"; return $rc; }
  # build directory = the one containing lifecycle.json, newest
  local bd; bd=$(find "$dir/nvkr" -name lifecycle.json -printf '%T@ %h\n' 2>/dev/null | sort -n | tail -1 | cut -d' ' -f2-)
  echo "build_dir: $bd" >> "$o/meta.txt"
  [[ -n $bd ]] || { echo "no lifecycle.json found"; return 1; }
  cp "$bd/lifecycle.json" "$o/"
  ( cd "$bd" && find . -type f \( -path '*/out/*' -o -path './packages/*' \) -exec sha256sum {} + | sort -k2 ) > "$o/sha256.txt"
  ( cd "$bd" && find . -type f \( -path '*/out/*' -o -path './packages/*' \) -exec du -b {} + | sort -k2 ) > "$o/sizes.txt"
  ( cd "$bd" && for s in */sbom/*.cdx.json; do [[ -f $s ]] && printf '%s\t%s components\n' "$s" "$(jq '.components | length' "$s")"; done ) > "$o/sboms.txt"
  ( cd "$bd" && find . -type f \( -name '*.sig' -o -name '*.bundle' -o -name '*.sigstore*' -o -name '*attestation*' -o -name '*.intoto*' \) ) > "$o/signature-files.txt"
  jq '[paths(scalars) as $p | {k: ($p|map(tostring)|join(".")), v: getpath($p)} | select(.k|test("(?i)sign"))]' "$o/lifecycle.json" > "$o/lifecycle-sign-fields.json" 2>/dev/null
  echo "build $id ok in $((t1-t0))s"
}

clean_caches() {
  {
    echo "--- before"; docker system df
    docker builder prune -af
    docker buildx ls
    for b in $(docker buildx ls --format '{{.Name}}' 2>/dev/null | grep -v '^default$'); do docker buildx prune -af --builder "$b" || true; done
    docker volume prune -af
    go clean -cache 2>/dev/null; /usr/local/go/bin/go clean -cache 2>/dev/null
    rm -rf ~/.cache/nvkr* ~/.cache/go-build
    echo "--- after"; docker system df
  } > "$OUT/clean-caches.log" 2>&1
}

echo "=== [$(date -u +%T)] build A"; build A || exit 1
echo "=== [$(date -u +%T)] clean caches"; clean_caches
echo "=== [$(date -u +%T)] build B"; build B || exit 1

{
  echo "== timing"; grep seconds "$OUT"/A/meta.txt "$OUT"/B/meta.txt
  echo; echo "== payload sha256 diff (A vs B; empty = identical)"
  diff <(awk '{print $2, $1}' "$OUT/A/sha256.txt") <(awk '{print $2, $1}' "$OUT/B/sha256.txt") && echo "(identical)"
  echo; echo "== lifecycle.json digests diff"
  diff <(jq -S '[paths(scalars) as $p | select(($p|map(tostring)|join("."))|test("(?i)digest")) | {($p|map(tostring)|join(".")): getpath($p)}]' "$OUT/A/lifecycle.json") \
       <(jq -S '[paths(scalars) as $p | select(($p|map(tostring)|join("."))|test("(?i)digest")) | {($p|map(tostring)|join(".")): getpath($p)}]' "$OUT/B/lifecycle.json") && echo "(identical)"
  echo; echo "== signature-like files"; wc -l "$OUT"/A/signature-files.txt "$OUT"/B/signature-files.txt
  echo; echo "== sboms (A)"; cat "$OUT/A/sboms.txt"
} | tee "$OUT/compare.txt"
echo "E3 complete"

# Results

NVKE commit `9b78436` (2026-11-26), NVKR commit `30c7e9e` (2026-11-24),
`quickstart-local` path with mock-NICo. Single Vultr VM, see
[README](./README.md#environment). Predictions in
[`predictions.md`](./predictions.md) were committed before the first run
(`a5728fb`); each is scored below, misses included.

Environment note: `predictions.md` says Vultr's image was 22.04 "despite the
console showing 24.04". More precisely: after a console *Change OS* to 24.04,
the console reported 24.04 but the VM still booted 22.04 (cloud-init log:
`26.1-0ubuntu1~22.04.1`). I can't tell whether the reinstall never ran or
something else happened, so I upgraded in place
(raw upgrade logs kept locally, not committed).

Scope reminder: mock-NICo nodes are Docker containers. Nothing here says
anything about real hardware, GPUs, NICo, or production behaviour.

## E1 — quickstart end to end

Three runs of [`02-e1-quickstart.sh`](./scripts/02-e1-quickstart.sh),
which follows `docs/get-started/quickstart-local.md` step by step.
"Warm" means Docker images, BuildKit cache and Go module cache from the
previous run were kept; the documented clean-up ran in between.

| Stage (seconds) | Run 1 (cold) | Run 2 (warm) | Run 3 (warm) |
|---|---|---|---|
| clone + inotify + host-up | 3 | 2 | 2 |
| build `nvkectl` | 24 | 7 | 1 |
| CAPNICo source | 1 | 1 | 0 |
| `make -C controller capd-up` | 288 | 147 | 138 |
| `tilt up` → all resources ready | 1,313 | 185 | 180 |
| `nvkectl create cluster` → `Provisioned` | 226 | 221 | 221 |
| `Provisioned` → all nodes `Ready` | 31 | 25 | 26 |
| **start → all nodes `Ready`** | **1,886** | **588** | **568** |
| documented clean-up | 78 | 79 | (kept for E2) |

Raw data: `runs/e1-run*/stages.tsv`, `timeline.tsv`, `fixes.tsv`.

### What broke

**Run 1, Tilt stage: Vultr's host firewall.** The `capnico-credentials`
Tilt resource probes mock-NICo from a pod inside the kind cluster at
`http://172.18.0.1:18080/healthz`. It timed out after 10 s, Tilt marked
the resource failed, and `nvke-controller` sat in `waiting-for-dep`.
mock-NICo was up (the host itself got `{"status":"ok"}`). Cause: Vultr's
Ubuntu image ships `ufw` active with `Default: deny (incoming)` and only
22/tcp allowed, so pod-to-host traffic was dropped silently. Fix, logged
in `runs/e1-run1-cold/fixes.tsv`:

```
ufw allow in from 172.16.0.0/12   # what was run: broad, see below
tilt trigger capnico-credentials
```

The controller was green 46 s later. Runs 2 and 3 needed no fixes.

That rule is broader than needed: `172.16.0.0/12` is the whole 172.16–172.31
private range, on every port, not just the Docker/kind bridges. It exposes
nothing to the public internet, but on a VM attached to a private network it
would also admit other hosts in that range. A narrower rule would allow only
the kind network (probably kind's default `172.18.0.0/16`, given the probe's
gateway `172.18.0.1`; the subnet wasn't recorded) on port 18080, e.g.
`ufw allow in from 172.18.0.0/16 to any port 18080 proto tcp`. **Not tested**;
other host-side services (BGP peer, registry mirrors) may need their own rules.
This is an environment issue, not an NVKE bug; the quickstart's
prerequisites just don't mention host firewalls.

**Not a failure, but worth knowing:**
- Run 1's `host-up` took 0 s because preflight had already loaded
  `tpm_vtpm_proxy` (`ensure-vtpm-proxy: /dev/vtpmx already present`).
- The documented clean-up leaves a BuildKit container
  (`buildx_buildkit_nvke-oci-archive0`) running.
- `nvkectl get providers` reports `nico CONFIGURED` with
  `NO-IDENTITY … create one to observe credential health`; the quickstart
  doesn't mention it and nothing depended on it.
- Run 3's first start was aborted about 30 s in (my error, not NVKE's),
  cleaned up, and restarted with `--keep`. Its `capd-up` may have been
  slightly warmer as a result.

### Predictions

| ID | Prediction | Result | Notes |
|---|---|---|---|
| P1.1 | `Provisioned` before all nodes `Ready` | **Pass** | Gap > 0 in all three runs (31, 25, 26 s). |
| P1.1b | That gap is at least 2 minutes | **Miss** | Median 26 s. The docs say "usually a few minutes"; on mock-NICo it is well under one. |
| P1.2 | First run needs a fix not in the doc, on a machine meeting every documented prerequisite | **Pass, with a caveat** | The fix was for Vultr's default firewall, not NVKE. By the pre-registered rule it counts. |
| P1.2b | If so, the cause is tooling versions | **Miss** | The cause was the host firewall. |
| P1.8 | Cold run at least 2× slower than warm median | **Pass on raw numbers, can't be settled stall-free** | 1,886 s vs 578 s = 3.3×. But run 1's Tilt stage (1,313 s) includes the firewall stall, and I didn't record when the probe first failed. The fix went in 21 min after Tilt started and the controller was ready 46 s later. Bounds: if a stall-free cold Tilt were as fast as a warm one (~183 s), run 1 would be ~758 s (1.3×); if none of the 1,313 s was stall, 3.3×. The true stall-free ratio is somewhere in between, so this prediction isn't really settled. |

### Observations

- **NVKE's own provisioning time doesn't change between runs**: 226, 221
  and 221 s from create to `Provisioned`. The cold/warm gap comes entirely
  from setup (image pulls, builds), not from NVKE.
- **The quickstart runs an unlisted Kubernetes patch version:**
  `supported-platforms.md` pins supported Kubernetes at 1.36.3; the
  quickstart builds and runs 1.36.4 (nodes report `v1.36.4`). This is
  deliberate: `cli/examples/nico-mock-cluster.yaml` says the version must
  match the node image `capd-up` builds. It's still worth a line in the
  docs, since a reader comparing the two pages will notice.
- **The old name "Forge" is still in the code path:** the quickstart's
  CAPNICo credentials secret sets `apiName="forge"`.
- **Go pin mismatch:** NVKE's `supported-platforms.md` says NVKR pins Go
  1.27.2 in `.go-version`; NVKR's `.go-version` at `30c7e9e` says 1.27.4.
- `nvkectl create cluster` prints a trace ID with each request. That
  suggests request tracing is wired through; I didn't check where the
  trace goes (that's Post 2's job).

## E2 — day-2 behaviours

[`03-e2-day2.sh`](./scripts/03-e2-day2.sh) against run 3's cluster
(1 control-plane node, `worker` pool with 1 node), 23:32–23:58 UTC.
Status codes come from raw `curl` calls to the API; the matching
`nvkectl` command was also run. Raw data: `runs/e2-day2/` (`results.tsv`,
`events.tsv`, response bodies in `bodies/`, specs in `specs/`).

| ID | Test | Result | What happened |
|---|---|---|---|
| P1.5d | `nvkectl patch nodepool` accepts only `desiredNodeCount` | **Pass** | `maxSurge`, `recycleBudget`, `kubernetesVersion` all rejected with `validating patch: json: unknown field …`; `desiredNodeCount` accepted. The rejection happens in the CLI before any request is sent. |
| P1.3b | Invalid specs return 400 and create nothing | **Pass** (5/5) | The prediction lists four cases; the VIP case was tested twice (inside pod CIDR, inside service CIDR), hence five. See messages below. Cluster count was 1 before and after. |
| P1.3c | Unknown release name accepted, fails later | **Not testable** | The mock-NICo spec passes machine templates through `infra` and has no `release` field. |
| P1.5c | Lowering `desiredNodeCount` removes only pending nodes | **Pass (half tested)** | Scaled 1→2 (second worker `Ready` in 55 s), then back to 1: still 2 workers 300 s later, so running nodes are not removed. The other half, that *pending* nodes are removed, wasn't tested: mock nodes become `Ready` too fast to catch one pending. |
| P1.4 | PDB-protected pod force-deleted ~100 s after evictions start (±15 s) | **Pass** | `DELETE /api/nodes/<id>` → 202; node cordoned at +4 s; pod (PDB `minAvailable: 1`, 1 replica) gone at +103 s: **99 s from cordon to delete** (2 s polling, so ±2 s). With the pool back at its desired count, no replacement was created (still 1 worker 120 s later). |
| P1.5b | Hand-removed node label not re-applied | **Pass** | Removed `tier=compute` from the original worker at 23:32:48; still absent at 23:42:53. |
| P1.5 | Auto mode marks but never drains or deletes | **Pass** | `recycleBudget: 1` + pool `kubernetesVersion: 1.36.3` (both 200). Setting the pool to 1.36.3 was deliberate, to make the running 1.36.4 node outdated; note that the API accepted a pool version *below* the node's, and below the control plane's 1.36.4. `markedForRecycling=True` and node condition `nvke.nvidia.com/NeedsRecycle=True` within 10 s; same node, not cordoned, not deleted after 15 min. |
| P1.3 | Second PATCH during an operation returns 409 naming it | **Pass** | `enableEtcdEncryption: true` → 200, status `Updating`; immediate `enableCPNodeRecycling: true` → **409** `cluster update rejected: etcd_encryption in progress since 2026-11-29T23:57:54Z (enabling etcd encryption)`. |

Validation messages (P1.3b), verbatim:

| Spec | HTTP | Message |
|---|---|---|
| duplicate name | 400 | `A cluster already exists with the name "my-cluster"` |
| `controlPlaneConfig.maxSurge: 2` | 400 | `maxSurge should be max 1 for cluster-level control plane config` |
| `podCIDR` containing the VIP | 400 | `controlPlaneVIP "172.31.2.1" overlaps network.podCIDR "172.31.0.0/16"` |
| `serviceCIDR` containing the VIP | 400 | `controlPlaneVIP "172.31.2.1" overlaps network.serviceCIDR "172.31.0.0/16"` |
| `/23` pod CIDR, 3 workers | 400 | `network.podCIDR "10.200.0.0/23" provides 2 /24 node blocks, but 5 are required for 4 desired nodes plus 1 surge/headroom; choose a larger pod CIDR` |

### Observations

- **The pod-CIDR check reserves one node block of headroom when no surge
  is set.** The spec set no `maxSurge` anywhere (defaults only). The API
  docs say "a /24 per desired node plus surge"; the error says "4 desired
  nodes plus 1 surge/headroom" (3 workers + 1 control-plane node, plus 1).
- **The 100 s timer matched within a second.** The script starts the clock
  at cordon (`spec.unschedulable`), which comes just before evictions
  begin, so the true eviction-to-delete time is a little under 99 s.
- Every invalid spec was a renamed copy of the working example, so no
  error could come from a name clash. Each message names the field under
  test.

### Unplanned observations after E2 (not pre-registered)

- **The etcd-encryption rollout didn't progress in 10 minutes.** After
  E2a's `enableEtcdEncryption: true`, the cluster sat at `Updating` with
  `etcdEncrypted: false` and the same single control-plane node from
  23:57:54 to at least 00:08:03 (`runs/e2-day2/etcd-rollout-observation.tsv`).
  This cluster had one control-plane node, `maxSurge: 0` and
  `enableCPNodeRecycling: false`. The docs say that with recycling off,
  "nodes that need replacement are reported as pending and wait for you",
  so this looks like documented behaviour, not a hang. I didn't test it
  further.
- **DELETE isn't blocked by an in-progress update.** Unlike PATCH (409),
  `nvkectl delete cluster` during that `Updating` state was accepted, and
  the cluster was gone within one 10-second poll
  (from the teardown log, kept locally, not committed).

## E3 — NVKR local build

[`05-e3-nvkr-build.sh`](./scripts/05-e3-nvkr-build.sh): NVKR's documented
`bash scripts/nvkr-quickstart.sh --install-go`, twice, from NVKR commit
`30c7e9e`, each in a fresh clone. Before build B, Docker build cache
(12.26 GB → 0 B), unused volumes, the Go build cache and NVKR caches were
cleared. Pulled base images were **not** removed. Raw data:
`runs/e3-nvkr-build/`.

| | Build A | Build B (caches cleared) |
|---|---|---|
| wall time | 204 s | 191 s |
| result | `status: complete`, `observed outputs: 3` | same |
| `nvkectl` binary | `0d433602…` | **identical** |
| source chart `nvke-controller-0.23.0.tgz` | `141622cb…` | **identical** |
| controller image `oci.tar` | `162edd40…` | **different** (`44b05757…`) |
| `lifecycle.json` observed digests | controller `d425a6d6…`, chart `d669fd06…`, nvkectl `195b9612…` | controller and image-bound chart differ; nvkectl identical |

SBOMs (CycloneDX): controller 168 components, `nvkectl` 94, chart 1.

**Why the controller image differs.** Layer by layer, the first 13
layers (base image) are identical. The last 5 differ, at the same sizes
(one is 4,336 vs 4,337 bytes). Every differing layer carries **build-time
timestamps on directories** it creates (`usr/local/bin/`,
`opt/spiffe/bin/`, `licenses/`, `profiles/`); e.g. `licenses/` is
`2026-11-30 00:17:57` in A vs `00:21:57` in B. The `controller` binary
also keeps its build-time mtime (`00:17:54` in A). Every other file in
those five layers is clamped to `1970-01-01` (listed in build A). The image config's
`created` is pinned (`2026-10-29T01:07:19Z`) in both. The extracted
`controller` binary is **byte-identical** (`b3be889b…`), as are the
`LICENSE`/`NOTICE` files in the smallest differing layer. So the payloads
compared reproduce, and the digest difference traces to archive metadata,
principally directory timestamps. Not every file in every layer was compared,
so this doesn't prove the whole image is identical apart from timestamps.
The image-bound chart differs as a knock-on effect, since it embeds the
image digest.

NVKR doesn't claim reproducible builds ("Supported verification does not
establish exact-byte reproduction"), so this is an observation, not a
defect. BuildKit's `rewrite-timestamp=true` with `SOURCE_DATE_EPOCH` is
the usual fix for this pattern; I haven't tested it here.

| ID | Prediction | Result | Notes |
|---|---|---|---|
| P1.6 | Two clean builds give different image digests | **Pass, narrowly** | The controller image and image-bound chart differ; `nvkectl` and the source chart are byte-identical. Root cause: unclamped directory and binary mtimes in the final image layers. The binary inside is identical. |
| P1.6b | The local build output is unsigned | **Pass** | 3 observed outputs, none a signature; no signing fields in `lifecycle.json`. `sign/release` appears only in the printed hosted-pipeline graph. The 12 "signature-like" filenames my script found are NVKE source files with "attestation" in their names (TPM tests, a DB migration), not signatures. |

## Scorecard

| | Pass | Miss | Not testable |
|---|---|---|---|
| E1 | P1.1, P1.2 (caveat), P1.8 (caveat) | P1.1b, P1.2b | |
| E2 | P1.3, P1.3b, P1.4, P1.5, P1.5b, P1.5c (half tested), P1.5d | | P1.3c |
| E3 | P1.6 (narrowly), P1.6b | | |
| **Total** | **12** | **2** | **1** |

P1.8 passes by its pre-registered rule (raw wall times) but isn't settled
once the firewall stall is accounted for (see E1). Counting it as
inconclusive instead gives 11 pass, 2 miss, 1 inconclusive, 1 not testable.

Both misses are in E1 and both are about the environment rather than
NVKE: the `Provisioned`→`Ready` gap on mock-NICo is ~26 s, not minutes,
and the first-run failure was a host firewall, not tool versions.

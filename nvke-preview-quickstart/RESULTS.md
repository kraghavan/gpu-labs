# Results

NVKE commit `9b78436` (2026-11-26), NVKR commit `30c7e9e` (2026-11-24),
`quickstart-local` path with mock-NICo. Single Vultr VM, see
[README](./README.md#environment). Predictions in
[`predictions.md`](./predictions.md) were committed before the first run
(`a5728fb`); each is scored below, misses included.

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
ufw allow in from 172.16.0.0/12   # Docker/kind bridges only; nothing new exposed publicly
tilt trigger capnico-credentials
```

The controller was green 46 s later. Runs 2 and 3 needed no fixes.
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
| P1.8 | Cold run at least 2× slower than warm median | **Pass on raw numbers, can't be settled stall-free** | 1,886 s vs 578 s = 3.3×. The firewall stall took up to ~15 min of run 1's Tilt stage; its exact start wasn't recorded, so the ratio without the stall can't be computed and could be below 2×. |

### Observations

- **NVKE's own provisioning time doesn't change between runs**: 226, 221
  and 221 s from create to `Provisioned`. The cold/warm gap comes entirely
  from setup (image pulls, builds), not from NVKE.
- **Version mismatch in the docs (verified):** `supported-platforms.md`
  pins supported Kubernetes at 1.36.3; the quickstart builds and runs
  1.36.4 (`cli/examples/nico-mock-cluster.yaml`, nodes report `v1.36.4`).
- **The old name "Forge" is still in the code path:** the quickstart's
  CAPNICo credentials secret sets `apiName="forge"`.
- **Go pin mismatch:** NVKE's `supported-platforms.md` says NVKR pins Go
  1.27.2 in `.go-version`; NVKR's `.go-version` at `30c7e9e` says 1.27.4.
- `nvkectl create cluster` prints a trace ID per request, so the
  controller emits traces from the CLI's requests.

## E2 — day-2 behaviours

_Pending._

## E3 — NVKR local build

_Pending._

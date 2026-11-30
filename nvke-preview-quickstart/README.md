# NVKE preview — quickstart and day-2 behaviours

Scripts behind [the blog post](https://kraghavan.ca) testing NVIDIA
Kubernetes Engine (NVKE) and NVIDIA Kubernetes Recipes (NVKR), public
preview announced 2026-11-10, on a rented Vultr CPU VM. Deliberately
scoped to the `quickstart-local` path: mock-NICo starts each workload
"node" as a Docker container, so there are no GPUs and no real NICo
hardware anywhere in this setup, and nothing here is a performance or
production claim. NVIDIA does not recommend the preview for production.

Upstream pinned at NVKE commit `9b78436` (2026-11-26). Predictions were
committed to [`predictions.md`](./predictions.md) before the first run and
are reported against, including misses.

## Layout

```
scripts/
  00-preflight.sh       # VM gate: OS, CPU/RAM/disk, tpm_vtpm_proxy, inotify, ports
  01-bootstrap.sh       # tools at upstream's pinned versions; creates a non-root `nvke` user
  02-e1-quickstart.sh   # E1: docs/get-started/quickstart-local.md step by step, timed per stage;
                        #     stops at the first failure and never auto-fixes
  03-e2-day2.sh         # E2: validation 400s, PATCH 409, PDB drain timing, auto mode, scaling
  04-teardown-quickstart.sh  # documented clean-up after E2
  05-e3-nvkr-build.sh   # E3: NVKR quickstart build twice (second with caches cleared), compare digests
  aux-etcd-rollout-watch.sh   # unplanned: polled the etcd-encryption rollout after E2a
  aux-chain-teardown-e3.sh    # ran teardown then E3 unattended on the VM
predictions.md          # pre-registered predictions, frozen before any run
runs/                   # per-run stages.tsv, timeline.tsv, fixes.tsv, results, API bodies, hashes
                        # (raw .log files are kept locally, not committed; .gitignore)
RESULTS.md              # full results (after E2/E3)
```

## Environment

Vultr `vx1-g-8c-32g` (8 dedicated vCPU, AMD EPYC, 32 GB), 256 GB block
storage, Ubuntu 24.04.5 (in-place upgrade: Vultr's image booted 22.04
while its console said 24.04). Go 1.27.4, kind v0.32.0, kubectl v1.36.0,
Helm v4.2.4, Tilt v0.37.9, Docker 29.10.1.

## Results summary

15 pre-registered predictions: **12 pass, 2 miss, 1 not testable** on the
mock path. One pass (P1.8, cold vs warm speed) holds only by its raw-numbers
rule; it isn't settled once a firewall stall is accounted for. Full detail, including every miss, in [`RESULTS.md`](./RESULTS.md).

**E1, quickstart end to end (3 runs):**

| | Run 1 (cold) | Run 2 (warm) | Run 3 (warm) |
|---|---|---|---|
| `capd-up` | 288 s | 147 s | 138 s |
| Tilt, all resources ready | 1,313 s | 185 s | 180 s |
| create → `Provisioned` | 226 s | 221 s | 221 s |
| `Provisioned` → all nodes `Ready` | 31 s | 25 s | 26 s |
| **start → all nodes `Ready`** | **1,886 s** | **588 s** | **568 s** |

- **One manual fix, run 1:** Vultr's Ubuntu image ships `ufw` at
  default-deny, which silently dropped kind pods' traffic to mock-NICo on
  the host. Fixed with `ufw allow in from 172.16.0.0/12` (broader than needed;
  see RESULTS for a narrower, untested rule). Not an NVKE bug;
  the quickstart just doesn't mention host firewalls.
- NVKE's own provisioning time is flat across runs (226/221/221 s); the
  cold/warm gap is all image pulls and builds.
- **Misses:** the `Provisioned`→`Ready` gap was ~26 s, not the ≥2 min
  predicted; the first-run failure was a firewall, not tool versions.

**E2, day-2 API behaviours: every testable prediction passed.** Invalid
specs return 400 with field-specific messages; a second PATCH during an
etcd-encryption rollout returns 409 naming the operation; a
PDB-protected pod was force-deleted 99 s after cordon (docs: 100 s);
auto mode marks nodes `NeedsRecycle` in 10 s and never drains them;
`nvkectl patch nodepool` takes only `desiredNodeCount`.

**E3, NVKR local build twice:** `nvkectl` and the source Helm chart are
byte-identical across clean builds. The controller image digest differs,
but only because directory and binary mtimes in its final layers aren't
clamped; the `controller` binary inside is identical. The local build
is unsigned, as documented.

**Docs mismatches confirmed:** supported Kubernetes is pinned at 1.36.3,
but the quickstart runs 1.36.4; NVKE's docs say NVKR pins Go 1.27.2, but
NVKR's `.go-version` says 1.27.4; the old name "Forge" remains in the
quickstart's CAPNICo secret (`apiName="forge"`).

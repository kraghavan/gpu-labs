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
predictions.md          # pre-registered predictions, frozen before any run
runs/                   # raw per-run logs: stages.tsv, timeline.tsv, fixes.tsv, tilt.log.gz
RESULTS.md              # full results (after E2/E3)
```

## Environment

Vultr `vx1-g-8c-32g` (8 dedicated vCPU, AMD EPYC, 32 GB), 256 GB block
storage, Ubuntu 24.04.5 (in-place upgrade: Vultr's image booted 22.04
while its console said 24.04). Go 1.27.4, kind v0.32.0, kubectl v1.36.0,
Helm v4.2.4, Tilt v0.37.9, Docker 29.10.1.

## Results summary (in progress)

E1, quickstart end to end:

| | Run 1 (cold) | Run 2 (warm) |
|---|---|---|
| `capd-up` | 288 s | 147 s |
| Tilt, all resources ready | 1,313 s | 185 s |
| create → `Provisioned` | 226 s | 221 s |
| `Provisioned` → all nodes `Ready` | 31 s | 25 s |
| **start → all nodes `Ready`** | **1,886 s** | **588 s** |

- **One manual fix, run 1:** Vultr's Ubuntu image ships `ufw` at
  default-deny, which silently dropped kind pods' traffic to mock-NICo on
  the host (`capnico-credentials` probe timed out). Fixed with
  `ufw allow in from 172.16.0.0/12`. Not an NVKE bug; the quickstart just
  doesn't mention host firewalls.
- NVKE's own provisioning time is flat across runs (226 s vs 221 s); the
  cold/warm gap is all image pulls and builds.
- Docs pin supported Kubernetes at 1.36.3; the quickstart builds 1.36.4.

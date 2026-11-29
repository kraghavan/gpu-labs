# NVKE / NVKR hands-on experiments

Hands-on tests of NVIDIA Kubernetes Engine (NVKE) and NVIDIA Kubernetes Recipes
(NVKR), public preview (announced 2026-11-10). Both are preview software; NVIDIA
does not recommend them for production, and nothing here is a production claim.

Write-ups: [kraghavan.ca](https://kraghavan.ca)

## Environment

- Non-GPU cloud VM, Ubuntu 24.04, >=10 vCPU / 24 GiB RAM / 100 GiB disk
- Path: `quickstart-local` (mock-NICo, Tilt, kind). No real GPUs or NICo hardware.
- Upstream repos pinned by commit SHA in each run's `meta.txt`

## Layout

| Path | What |
|---|---|
| `harness/preflight.sh` | Phase 0 gate, run on the VM. Any FAIL = stop. |
| `predictions.md` | Pre-registered predictions, committed before any run |
| `runs/<timestamp>-<experiment>/` | Raw logs, timings, and command output per run |

## Experiments (Post 1)

| ID | Test |
|---|---|
| E1 | Quickstart end to end, 3 runs (cold + warm), wall time per stage |
| E2 | Day-2 behaviours: concurrent PATCH, validation errors, PDB drain, auto mode, node pools |
| E3 | NVKR local build twice, compare digests |

Results are reported against the predictions, including misses.

# Pre-registered predictions, Post 1

Status: FROZEN 2026-11-29, committed before any experiment runs; never edited after.
Outcomes are reported against these in the post, including misses.

Environment: Vultr vx1-g-8c-32g (8 dedicated vCPU AMD EPYC, 32 GB), Ubuntu 24.04
(in-place upgrade from 22.04; Vultr's image was 22.04 despite the console showing 24.04),
NVKE `quickstart-local` path (mock-NICo, Tilt, kind). Upstream commit SHAs recorded per run.

Confidence: High = would be surprised if wrong; Medium = coin-flip-plus; Low = a guess.

## E1: quickstart bring-up (3 runs: 1 cold, 2 warm)

| ID | Prediction | Confidence | Pass / fail rule |
|---|---|---|---|
| P1.1 | The workload cluster reports `Provisioned` before all its nodes are `Ready` | High | Pass if gap > 0 s in all 3 runs |
| P1.1b | That gap is at least 2 minutes | Medium | Pass if median gap >= 120 s |
| P1.2 | The first run does not complete by following the docs literally, on a machine that meets every documented prerequisite | Medium | Pass if at least one manual fix not in the quickstart doc is needed. Failures from prerequisites we did not meet are logged separately and do not count. |
| P1.2b | If P1.2 holds, the cause is tooling versions (Helm, Tilt, kind, Go) rather than NVKE itself | Low | Classified from the error output |
| P1.8 | Cold run is at least 2x slower end to end than the warm-run median | Medium | Compare wall times |

## E2: day-2 behaviours

| ID | Prediction | Confidence | Pass / fail rule |
|---|---|---|---|
| P1.3 | A second PATCH while an operation is running returns HTTP 409 | High | Status code |
| P1.3b | Each documented validation error (duplicate name, VIP inside pod/service CIDR, small pod CIDR, maxSurge > 1) returns 400 and creates nothing | High | All four return 400, no new resources |
| P1.3c | An unknown release name is accepted (2xx) and fails later during provisioning | Medium | 2xx at create, then an error status |
| P1.4 | Pods protected by a restrictive PodDisruptionBudget are force-deleted during drain at about 100 s | High | Pass if within 100 s +/- 15 s |
| P1.5 | Auto mode with recycleBudget > 0 marks nodes `NeedsRecycle` but never drains or deletes them | High | No node deleted within 15 min of marking |
| P1.5b | A hand-removed node label is not re-applied | High | Label still absent after 10 min |
| P1.5c | Lowering desiredNodeCount removes only pending nodes | High | No Ready node removed |
| P1.5d | `nvkectl patch nodepool` accepts only desiredNodeCount | High | Other flags rejected or absent |

## E3: NVKR local build

| ID | Prediction | Confidence | Pass / fail rule |
|---|---|---|---|
| P1.6 | Two clean (no-cache) local builds from the same commit produce different image digests | Low | Digest comparison. Note: NVKR does not claim reproducible builds, so a mismatch is an observation, not a defect. |
| P1.6b | The local build output is unsigned | High | Signature verification fails or no signature present |

## Dropped from the plan

- Old P1.7 ("docs have another inconsistency"): near-certain, so it tests nothing. Inconsistencies we hit are reported as findings instead.

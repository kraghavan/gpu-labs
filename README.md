# gpu-labs

Scripts behind the GPU/inference experiments on
[kraghavan.ca](https://kraghavan.ca) — the "LLM Inference from First
Principles" series. Each subfolder maps to one post: hardware used, models
tested, what the scripts actually measure, and (where relevant) what broke
along the way and how it got fixed.

These are real scripts that ran on rented GPUs, not sanitized demos — if
something looks rough, it probably is, and the corresponding blog post
usually explains why. If you spot something that could be done better,
open an issue or a PR.

## Posts

- [`deterministic-inference/`](./deterministic-inference) —
  why `temperature=0` doesn't buy reproducibility, traced to batch-dependent
  kernel reduction order; vLLM's `VLLM_BATCH_INVARIANT=1` measured on
  `Qwen/Qwen3-1.7B` with a rented Lambda Cloud A10.
- [`vllm-v030-fast-start-watermark/`](./vllm-v030-fast-start-watermark) —
  vLLM v0.30.0's Fast Start (weight-cache daemon + CUDA IPC restart) and
  text watermarking (Gumbel-max), measured on a Lambda Cloud A100 at two
  model sizes.
- [`pd-ratio-coordinator-validation/`](./pd-ratio-coordinator-validation) —
  validating a from-scratch Kubernetes operator ([pd-ratio-coordinator](https://github.com/kraghavan/pd-ratio-coordinator))
  against real Prometheus metrics, real load, and real `kubectl scale`
  actions, deliberately scoped to skip real P/D disaggregation — the
  operator never inspects KV-transfer correctness, only metrics and
  replica counts.
- [`nvke-preview-quickstart/`](./nvke-preview-quickstart) —
  NVIDIA Kubernetes Engine (NVKE) public preview, run through its
  mock-NICo quickstart on a Vultr CPU VM: timed cold/warm bring-up,
  day-2 API behaviours against pre-registered predictions. No GPUs and
  no real NICo hardware by design — the mock's nodes are containers.
- [`judge-verdict-survival/`](./judge-verdict-survival) —
  Part 2 of the determinism series: extends the batch-invariance mechanism
  to a second engine (SGLang) and asks whether the resulting token-level
  drift ever flips a pairwise LLM-judge verdict. Measured on `Qwen/Qwen3-8B`
  (generation) and `Qwen/Qwen3-14B` (judge) on a rented Lambda Cloud H100,
  with an independent second-trial reproducibility check (0/96 mismatches).

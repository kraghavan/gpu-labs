# Deterministic inference — batch invariance in vLLM

Scripts behind ["What Is Deterministic Inference, Really?"](https://kraghavan.ca) —
tracing why `temperature=0` doesn't buy you reproducibility down to
floating-point reduction order, then measuring vLLM's `VLLM_BATCH_INVARIANT=1`
flag on a rented Lambda Cloud A10 (compute capability 8.6).

Model: `Qwen/Qwen3-1.7B` (open, no HF token needed). vLLM 0.34.0.

**Measured result:** with the flag off, the target prompt's greedy output is
identical to the batch-1 baseline only at batch size 1 — it diverges from
batch size 2 onward (first-diff token index 13) and stays diverged through
batch 32. With the flag on, output is identical across every tested batch
size (1–32). Throughput on a fixed 64-prompt workload drops from 5079.7 tok/s
to 3077.6 tok/s with the flag on — a 39.4% cost for the determinism.

## Layout

```
scripts/
  determinism_demo.py   # CPU-only: non-associativity, reduction-order spread, argmax flip (no GPU needed)
  gpu_experiment.py      # the vLLM batch-invariance experiment — run twice (flag unset, then =1)
  render_diagram4.py     # renders the results chart from the two runs' printed output
logs/                    # raw stdout from both passes (kept locally, not committed; see .gitignore)
```

## Running it

```bash
pip install vllm  # >= v0.26
python gpu_experiment.py --inspect          # optional: confirm the target prompt is a close race
python gpu_experiment.py                     # pass 1: default kernels
VLLM_BATCH_INVARIANT=1 python gpu_experiment.py   # pass 2: batch-invariant kernels
```

Needs an NVIDIA GPU of compute capability >= 8.0 (A10, A40, A100, L4/L40, H100
all qualify).

If you spot something that could be done better, open an issue or a PR.

# Reproducing this experiment

Exact environment, commands, and validation steps for "Deterministic
Inference, Part 2: Does the Judge Verdict Survive?"

## Hardware

- 1x NVIDIA H100 80GB HBM3, rented from Lambda Cloud (`1x H100 (80 GB SXM5)`, $4.89/hr at time of rental).
- Driver 580.105.08, compute capability 9.0.
- 26 vCPUs, 221 GiB RAM, 2.7 TiB disk.

## OS / toolchain

- Ubuntu 24.04.5 LTS (Lambda Stack image).
- `nvcc` 12.8.93 (CUDA 12.8), system-level.

## Software (two isolated venvs -- installed separately to avoid dependency conflicts)

**`venv-vllm`** (`python3 -m venv ~/venv-vllm && pip install vllm`):
- `torch` 2.14.0+cu130
- `vllm` 0.35.0
- `transformers` 5.25.1

**`venv-sglang`** (`python3 -m venv ~/venv-sglang && pip install "sglang[all]"`):
- `torch` 2.15.0+cu132
- `sglang` 1.0.1
- `transformers` 5.19.0

**Note on the torch mismatch:** pip resolved two genuinely different torch/CUDA
builds for the two engines (2.14.0+cu130 vs. 2.15.0+cu132), neither pinned by
us. This means a cross-engine comparison in this experiment is not purely
"vLLM vs. SGLang" -- it's "vLLM on torch 2.14/cu130" vs. "SGLang on torch
2.15/cu132," and those two things are bundled together, not separable with
this setup. This is the exact "silent hyperparameter" phenomenon the
[Silent Hyperparameter paper](https://arxiv.org/pdf/2605.19537) describes:
the inference backend (and everything it silently pulls in) is itself an
unreported variable in most eval setups. We're naming it here instead of
burying it.

## Models

- Generation/target model: `Qwen/Qwen3-8B` (dense -- required for SGLang's
  deterministic mode, which doesn't yet support MoE models).
- Judge model: `Qwen/Qwen3-14B`, held at one fixed config throughout (vLLM,
  greedy, batch size 1) -- never a variable in this experiment.

## Exact commands

```bash
# vLLM, default kernels
source ~/venv-vllm/bin/activate
python generate_candidates.py --engine vllm --determinism default --out-dir ~/logs

# vLLM, batch-invariant kernels
VLLM_BATCH_INVARIANT=1 python generate_candidates.py --engine vllm --determinism invariant --out-dir ~/logs

# SGLang, default kernels (attention backend left unset -> fa3 on Hopper by SGLang's own default)
source ~/venv-sglang/bin/activate
SGLANG_ENABLE_JIT_DEEPGEMM=0 python generate_candidates.py --engine sglang --determinism default --out-dir ~/logs

# SGLang, deterministic mode (FA3 + enable_deterministic_inference)
SGLANG_ENABLE_JIT_DEEPGEMM=0 python generate_candidates.py --engine sglang --determinism invariant --out-dir ~/logs

# Judge pass (vLLM, Qwen3-14B)
source ~/venv-vllm/bin/activate
python judge.py --out ~/logs/verdicts.json
```

`SGLANG_ENABLE_JIT_DEEPGEMM=0` is required on this box: SGLang's DeepGEMM JIT
path asserts `nvcc >= 12.9` at model-load time, and this box's `nvcc` is
12.8.93. Disabling DeepGEMM JIT sidesteps the assertion; SGLang falls back to
a different GEMM path. See "what broke" in the post for the full story.

Sampling: greedy (`temperature=0.0`) throughout, both engines. SGLang's
`random_seed=42` is the library default under `enable_deterministic_inference`
(only load-bearing for non-greedy sampling, kept for consistency). No seed is
needed on the vLLM side at `temperature=0`.

Batch construction (both engines): the target prompt sits at position 0 of
the batch; filler prompts (same 8-prompt list Part 1 used) fill out the rest.
Batch sizes tested: 1, 2, 4, 8, 16, 32. Chat template applied via
`tokenizer.apply_chat_template(..., enable_thinking=False)` to every prompt
in the batch, target and fillers alike.

## Reproducibility validation actually run in this session

- **Generation, trial 2:** every one of the 4 sweeps (96 total generation
  cells: 4 prompts x 2 engines x 2 determinism settings x 6 batch sizes) was
  re-run independently and compared token-for-token against trial 1.
  **Result: 0/96 mismatches.** The divergence this post reports is a
  deterministic function of (engine, determinism setting, batch size,
  model, hardware, software stack) -- not run-to-run GPU scheduling noise.
- **Judge pass, trial 2:** the full 96-pair judge pass (4 prompts x 24
  cells, each judged in both slot orders -- 192 raw judge invocations) was
  re-run independently and compared against trial 1.
  **Result: 0/96 mismatches.**

Raw trial-2 data lives in `logs/trial2/` and `logs/verdicts_trial2.json`
(gitignored, like all `logs/`) -- scripts are published, raw logs aren't,
same convention as Part 1.

## Known gaps (stated plainly, not papered over)

- Single target prompt set (4 prompts), not a large eval suite.
- One judge model, one generation model, one hardware SKU. Results are
  specific to this stack, not a general claim about all judges/engines.
- The torch-version mismatch between venvs noted above.

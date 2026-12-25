# judge-verdict-survival

Companion scripts for "Deterministic Inference, Part 2: Does the Judge Verdict
Survive?" on [kraghavan.ca](https://kraghavan.ca).

Part 1 ([deterministic-inference](../deterministic-inference)) showed that
vLLM's default kernels produce different tokens depending on batch size, and
that `VLLM_BATCH_INVARIANT=1` fixes that at a throughput cost. Part 2 asks
the practical follow-up: does that token-level drift ever change a real
decision an LLM judge makes?

## Design

- **Target/generation model:** Qwen3-8B (dense -- SGLang's deterministic mode
  only supports dense models as of SGLang 0.5.3, so this keeps both engines
  on validated ground).
- **Judge model:** a separate, larger dense model, held at one fixed config
  (single engine, greedy, batch=1) for every comparison. The judge is never
  a variable in this experiment.
- **Three axes on the generation side:** engine (vLLM, SGLang) x determinism
  (default kernels vs. deterministic/batch-invariant) x batch size (1, 2, 4,
  8, 16, 32).
- **Procedure, per prompt:**
  1. Generate a fixed anchor response once (vLLM, batch=1, default kernels --
     the one condition Part 1 already proved is reproducible everywhere).
  2. Generate a second response under each of the 24 cells above (2 engines
     x 2 determinism settings x 6 batch sizes).
  3. The judge compares anchor vs. cell-response, every cell, every prompt,
     with the same fixed prompt template each time.
- **Flip:** the judge's preferred response changes between cells that should
  be behaviorally identical (e.g. across batch sizes within one engine +
  determinism setting). Headline metric is flip count out of total
  comparisons, broken out by engine and by determinism on/off. Secondary:
  does flip likelihood track the first-diff-token-index data from Part 1?

Prompts live in `scripts/prompts.json` -- open-ended writing/reasoning
tasks where phrasing quality is a genuine judgment call, not factual-recall
prompts where any correct answer ties.

## Hardware

Requires Hopper (sm_90) or newer: SGLang's deterministic FA3 backend is a
beta build compiled from source and does not run on Ampere. vLLM's
batch-invariant kernels need compute capability >= 8.0, which Hopper also
clears, so one box covers both engines. See the root
[CLAUDE.md](../../CLAUDE.md) GPU-experiments section for the rental/install
guardrails this follows.

## Status

Run complete. Full environment, exact commands, and reproducibility
validation (every generation cell and every judge call independently
re-run and diffed bit-for-bit) are in [REPRODUCE.md](REPRODUCE.md).
`logs/` is local-only (gitignored), matching the `deterministic-inference`
convention -- scripts get published here, raw run logs don't.

## Headline results (measured)

- **vLLM's batch-invariant kernels and SGLang's FA3 + deterministic mode
  both held perfectly stable** across every batch size (1-32) for all 4
  prompts -- zero token-level divergence. Both engines' *default* kernels
  drifted at various batch sizes, same phenomenon Part 1 found in vLLM,
  now confirmed in a second engine.
- **Reproducibility:** every one of the 96 generation cells (4 prompts x 2
  engines x 2 determinism settings x 6 batch sizes) reproduced bit-for-bit
  identical on an independent re-run. Same for all 96 judge calls. The
  divergence is a deterministic function of the configuration, not
  run-to-run noise.
- **Judge position bias was a bigger confound than batch-size
  nondeterminism:** of the 96 judge pairs, 4 are the anchor compared
  against its own unmodified text (one per prompt, a sanity check, not a
  real test -- all 4 came back tie/tie as expected). Of the 92 real
  anchor-vs-cell comparisons, 25 (27%) flipped winner purely because the
  two responses swapped slots (A vs. B) -- not because of anything about
  the responses themselves. Filtering those out, the judge's remaining 67
  position-consistent verdicts genuinely tracked real token-level
  divergence for 2 of 4 prompts, and stayed "tie" even across divergent
  text for the other 2.
- Scripts in `scripts/`: `generate_candidates.py` (the sweep),
  `judge.py` (the pairwise judge pass, both slot orders), and
  `analyze_stability.py` (the token-level stability table, same
  methodology as Part 1's `stability_test()`).

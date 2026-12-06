"""
Batch-invariance experiment for the "What Is Deterministic Inference, Really?" post.

Runs on a single NVIDIA GPU with compute capability >= 8.0 (Lambda A10/A100/H100
all qualify). Uses an open model (Qwen3-1.7B), so no HF gating/token needed.

Run it TWICE and compare:

    # Pass 1: default (nondeterministic) kernels
    python gpu_experiment.py

    # Pass 2: batch-invariant kernels
    VLLM_BATCH_INVARIANT=1 python gpu_experiment.py

What it measures:
  (A) Stability: is the TARGET prompt's greedy output identical whether it runs
      alone or bundled with other requests (bigger effective batch)?
  (B) Throughput: tokens/sec on a fixed workload.

HONESTY RULES for whoever runs this:
  - Paste the ACTUAL printed numbers into the post's tables.
  - Do NOT invent or round-trip numbers you didn't observe.
  - Keep everything public: open model, public prompts, no work data.
"""
import os
import time
import argparse

from vllm import LLM, SamplingParams

MODEL = "Qwen/Qwen3-1.7B"

# A prompt where the next-token distribution is plausibly close. Check the
# top-2 logits first (see --inspect) and swap this if the gap is huge.
TARGET = "The deploy finished and the service came back"

# Diverse filler prompts (varied lengths perturb the batch shape, which is what
# shifts kernel reduction order).
FILLERS = [
    "Explain TCP congestion control in one paragraph.",
    "Write a limerick about Kubernetes.",
    "What is the capital of Australia, and why not Sydney?",
    "Summarize the CAP theorem for a new engineer.",
    "List three causes of GPU memory fragmentation.",
    "Describe how a bloom filter works.",
    "Why is DNS often blamed for outages?",
    "Give a one-line definition of idempotency.",
]

BATCH_SIZES = [1, 2, 4, 8, 16, 32]


def flag_state():
    return os.environ.get("VLLM_BATCH_INVARIANT", "unset")


def make_filler_list(n):
    out = []
    i = 0
    while len(out) < n:
        out.append(FILLERS[i % len(FILLERS)])
        i += 1
    return out


def stability_test(llm, sp):
    print(f"\n=== STABILITY TEST (VLLM_BATCH_INVARIANT={flag_state()}) ===")
    # Baseline: target alone.
    base = llm.generate([TARGET], sp)[0].outputs[0].token_ids
    base = list(base)
    print(f"baseline (batch=1) produced {len(base)} tokens")

    print(f"{'batch':>6} | {'identical to baseline?':>22} | first-diff-index")
    print("-" * 52)
    for b in BATCH_SIZES:
        prompts = [TARGET] + make_filler_list(b - 1)
        outs = llm.generate(prompts, sp)
        # target is index 0
        tgt = list(outs[0].outputs[0].token_ids)
        identical = tgt == base
        if identical:
            first_diff = "-"
        else:
            first_diff = next(
                (i for i in range(min(len(tgt), len(base))) if tgt[i] != base[i]),
                min(len(tgt), len(base)),
            )
        print(f"{b:>6} | {str(identical):>22} | {first_diff}")


def throughput_test(llm):
    print(f"\n=== THROUGHPUT TEST (VLLM_BATCH_INVARIANT={flag_state()}) ===")
    sp = SamplingParams(temperature=0.0, top_p=1.0, max_tokens=128, seed=0)
    workload = make_filler_list(64)
    t0 = time.perf_counter()
    outs = llm.generate(workload, sp)
    dt = time.perf_counter() - t0
    total_out = sum(len(o.outputs[0].token_ids) for o in outs)
    print(f"generated {total_out} tokens in {dt:.2f}s -> {total_out/dt:.1f} tok/s")


def inspect_topk(llm):
    """Optional: peek at the target's top next-token logits to confirm a close race."""
    sp = SamplingParams(temperature=0.0, max_tokens=1, logprobs=5)
    out = llm.generate([TARGET], sp)[0].outputs[0]
    print("\n=== TOP-5 NEXT TOKENS FOR TARGET ===")
    if out.logprobs:
        for tok_id, lp in out.logprobs[0].items():
            print(f"  token_id={tok_id} logprob={lp.logprob:.5f} {lp.decoded_token!r}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--inspect", action="store_true", help="print top-5 next tokens and exit")
    args = ap.parse_args()

    print(f"loading {MODEL} ... (VLLM_BATCH_INVARIANT={flag_state()})")
    llm = LLM(model=MODEL, dtype="bfloat16", enforce_eager=False)

    if args.inspect:
        inspect_topk(llm)
        return

    sp = SamplingParams(temperature=0.0, top_p=1.0, max_tokens=200, seed=0)
    stability_test(llm, sp)
    throughput_test(llm)


if __name__ == "__main__":
    main()

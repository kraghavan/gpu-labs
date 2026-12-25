"""
Candidate-generation harness for "Deterministic Inference, Part 2: Does the
Judge Verdict Survive?"

Reuses Part 1's batch-construction method (deterministic-inference/scripts/
gpu_experiment.py): the target prompt sits at position 0, filler prompts
fill out the rest of the batch, and we record the target's output at each
batch size. Part 2 adds a second axis (engine: vLLM vs SGLang) and runs the
sweep across all prompts in prompts.json instead of one target string.

Determinism is toggled differently per engine:
  - vLLM: via the VLLM_BATCH_INVARIANT=1 environment variable (set it
    yourself before running; this script asserts it matches --determinism
    so a forgotten env var can't silently mislabel a run).
  - SGLang: via Engine(attention_backend="fa3",
    enable_deterministic_inference=True) at construction time.

Run once per (engine, determinism) combo, in the matching venv:

    source ~/venv-vllm/bin/activate
    python generate_candidates.py --engine vllm --determinism default
    VLLM_BATCH_INVARIANT=1 python generate_candidates.py --engine vllm --determinism invariant

    source ~/venv-sglang/bin/activate
    SGLANG_ENABLE_JIT_DEEPGEMM=0 python generate_candidates.py --engine sglang --determinism default
    SGLANG_ENABLE_JIT_DEEPGEMM=0 python generate_candidates.py --engine sglang --determinism invariant

Each run writes logs/candidates_<engine>_<determinism>.json. The vLLM
default, batch=1 case is flagged is_anchor=True per prompt -- that's the
fixed reference response judge.py compares every other cell against (the
one condition Part 1 already proved is reproducible everywhere).

HONESTY RULES: paste the actual printed numbers/outputs, don't invent or
round-trip anything. If a cell errors out, record the error, don't skip it
silently.
"""
import os
import json
import argparse

MODEL = "Qwen/Qwen3-8B"
PROMPTS_FILE = os.path.join(os.path.dirname(__file__), "prompts.json")
BATCH_SIZES = [1, 2, 4, 8, 16, 32]
MAX_NEW_TOKENS = 150

# Same filler set as Part 1 -- varied lengths/topics perturb batch shape,
# which is what shifts kernel reduction order. Deliberately not drawn from
# this post's own target prompts, so no prompt ever fillers for itself.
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


def chat_format(tok, text):
    msg = [{"role": "user", "content": text}]
    return tok.apply_chat_template(
        msg, tokenize=False, add_generation_prompt=True, enable_thinking=False
    )


def make_filler_list(tok, n):
    out = []
    i = 0
    while len(out) < n:
        out.append(chat_format(tok, FILLERS[i % len(FILLERS)]))
        i += 1
    return out


def vllm_generate_batch(llm, sp, batch):
    outs = llm.generate(batch, sp)
    return outs[0].outputs[0].text, list(outs[0].outputs[0].token_ids)


def sglang_generate_batch(llm, sp, batch):
    outs = llm.generate(batch, sp)
    return outs[0]["text"], outs[0]["output_ids"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--engine", choices=["vllm", "sglang"], required=True)
    ap.add_argument("--determinism", choices=["default", "invariant"], required=True)
    ap.add_argument("--out-dir", default=os.path.join(os.path.dirname(__file__), "..", "logs"))
    args = ap.parse_args()

    if args.engine == "vllm":
        flag = os.environ.get("VLLM_BATCH_INVARIANT", "0")
        expected = "1" if args.determinism == "invariant" else "0"
        assert flag == expected, (
            f"VLLM_BATCH_INVARIANT={flag!r} doesn't match --determinism "
            f"{args.determinism!r}. Set the env var before running."
        )

    with open(PROMPTS_FILE) as f:
        prompts = json.load(f)

    from transformers import AutoTokenizer

    tok = AutoTokenizer.from_pretrained(MODEL)

    if args.engine == "vllm":
        from vllm import LLM, SamplingParams

        llm = LLM(model=MODEL)
        sp = SamplingParams(temperature=0.0, top_p=1.0, max_tokens=MAX_NEW_TOKENS)
        gen_fn = lambda batch: vllm_generate_batch(llm, sp, batch)
    else:
        import sglang as sgl

        kwargs = dict(model_path=MODEL, tp_size=1, random_seed=42, log_level="warning")
        if args.determinism == "invariant":
            kwargs.update(attention_backend="fa3", enable_deterministic_inference=True)
        llm = sgl.Engine(**kwargs)
        sp = {"temperature": 0.0, "max_new_tokens": MAX_NEW_TOKENS}
        gen_fn = lambda batch: sglang_generate_batch(llm, sp, batch)

    results = []
    for item in prompts:
        pid, ptext = item["id"], item["prompt"]
        target_fmt = chat_format(tok, ptext)
        for b in BATCH_SIZES:
            batch = [target_fmt] + make_filler_list(tok, b - 1)
            text, token_ids = gen_fn(batch)
            is_anchor = args.engine == "vllm" and args.determinism == "default" and b == 1
            results.append(
                {
                    "prompt_id": pid,
                    "prompt_text": ptext,
                    "engine": args.engine,
                    "determinism": args.determinism,
                    "batch_size": b,
                    "text": text,
                    "token_ids": token_ids,
                    "is_anchor": is_anchor,
                }
            )
            print(
                f"[{pid}] engine={args.engine} determinism={args.determinism} "
                f"batch={b} -> {len(token_ids)} tokens"
            )

    os.makedirs(args.out_dir, exist_ok=True)
    out_path = os.path.join(args.out_dir, f"candidates_{args.engine}_{args.determinism}.json")
    with open(out_path, "w") as f:
        json.dump(results, f, indent=2)
    print(f"wrote {out_path}")

    if args.engine == "sglang":
        llm.shutdown()


if __name__ == "__main__":
    main()

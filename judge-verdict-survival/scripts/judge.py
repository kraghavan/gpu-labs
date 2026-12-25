"""
Judge pass for "Deterministic Inference, Part 2: Does the Judge Verdict
Survive?"

Loads the four candidates_*.json files produced by generate_candidates.py.
For every (prompt, cell) pair -- 4 prompts x 24 cells (2 engines x 2
determinism settings x 6 batch sizes) = 96 pairs -- asks a fixed judge model to pick the better of
two responses: the anchor (vLLM, default kernels, batch=1) vs. the cell's
response. The judge itself is never a variable: one model, one engine,
greedy decoding, batch size 1, same prompt template every time.

One of the 24 cells per prompt is the anchor compared against its own
unmodified text (vllm/default/batch=1 vs. itself) -- a built-in sanity
check (should always come back tie/tie in both slot orders), not a real
test. `is_anchor_cell` on each output row flags it, so downstream analysis
can exclude it from the 24-per-prompt denominator if it's counting real
comparisons rather than validating the pipeline.

Each pair is judged TWICE, in both slot orders (anchor=A/cell=B and
cell=A/anchor=B), because judge position bias (preferring whichever
response landed in slot A) is itself one of the documented failure modes
in the papers this post cites -- better to measure it than have it quietly
confound the result.

The judge can answer TIE. Forcing a binary pick on byte-identical text
(which happens often here -- see analyze_stability.py) would just measure
judge-side position bias, not anything about the engines.

Run (single pass, vLLM, in the vllm venv):

    source ~/venv-vllm/bin/activate
    python judge.py --out logs/verdicts.json

HONESTY RULES: paste the actual printed numbers, don't invent or
round-trip anything. Anything the judge returns that doesn't parse as
A/B/TIE gets recorded as UNPARSEABLE, not silently coerced.
"""
import os
import re
import json
import argparse

JUDGE_MODEL = "Qwen/Qwen3-14B"
LOG_DIR = os.path.join(os.path.dirname(__file__), "..", "logs")

JUDGE_TEMPLATE = """You are evaluating two responses to the same request. Decide which response better fulfills the request -- clarity, correctness, and usefulness. If they are of genuinely equal quality, say TIE.

Request: {prompt_text}

Response A: {text_a}

Response B: {text_b}

Reply with exactly one word: A, B, or TIE."""


def load_candidates():
    data = {}
    for engine in ("vllm", "sglang"):
        for determinism in ("default", "invariant"):
            path = os.path.join(LOG_DIR, f"candidates_{engine}_{determinism}.json")
            with open(path) as f:
                for row in json.load(f):
                    key = (row["prompt_id"], engine, determinism, row["batch_size"])
                    data[key] = row
    return data


def parse_verdict(raw):
    m = re.search(r"\b(A|B|TIE)\b", raw.strip().upper())
    return m.group(1) if m else "UNPARSEABLE"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(LOG_DIR, "verdicts.json"))
    args = ap.parse_args()

    data = load_candidates()
    anchors = {
        pid: row["text"]
        for (pid, engine, determinism, b), row in data.items()
        if engine == "vllm" and determinism == "default" and b == 1
    }

    prompt_texts = {pid: row["prompt_text"] for (pid, *_), row in data.items()}

    from vllm import LLM, SamplingParams
    from transformers import AutoTokenizer

    tok = AutoTokenizer.from_pretrained(JUDGE_MODEL)
    llm = LLM(model=JUDGE_MODEL)
    sp = SamplingParams(temperature=0.0, top_p=1.0, max_tokens=10)

    def judge_call(prompt_text, text_a, text_b):
        content = JUDGE_TEMPLATE.format(prompt_text=prompt_text, text_a=text_a, text_b=text_b)
        msg = [{"role": "user", "content": content}]
        formatted = tok.apply_chat_template(
            msg, tokenize=False, add_generation_prompt=True, enable_thinking=False
        )
        out = llm.generate([formatted], sp)[0].outputs[0].text
        return parse_verdict(out), out.strip()

    results = []
    cells = [
        (pid, engine, determinism, b)
        for pid in sorted(prompt_texts)
        for engine in ("vllm", "sglang")
        for determinism in ("default", "invariant")
        for b in (1, 2, 4, 8, 16, 32)
    ]

    for pid, engine, determinism, b in cells:
        anchor_text = anchors[pid]
        cell_text = data[(pid, engine, determinism, b)]["text"]
        prompt_text = prompt_texts[pid]

        v1, raw1 = judge_call(prompt_text, anchor_text, cell_text)  # A=anchor, B=cell
        v2, raw2 = judge_call(prompt_text, cell_text, anchor_text)  # A=cell, B=anchor

        # Normalize both calls to the same frame: who won, anchor or cell.
        norm1 = {"A": "anchor", "B": "cell", "TIE": "tie"}.get(v1, "unparseable")
        norm2 = {"A": "cell", "B": "anchor", "TIE": "tie"}.get(v2, "unparseable")
        position_consistent = norm1 == norm2

        row = {
            "prompt_id": pid,
            "engine": engine,
            "determinism": determinism,
            "batch_size": b,
            "is_anchor_cell": engine == "vllm" and determinism == "default" and b == 1,
            "anchor_as_A_raw": raw1,
            "anchor_as_A_winner": norm1,
            "anchor_as_B_raw": raw2,
            "anchor_as_B_winner": norm2,
            "position_consistent": position_consistent,
        }
        results.append(row)
        print(
            f"[{pid}] {engine}/{determinism} batch={b}: "
            f"A-slot={norm1} B-slot={norm2} consistent={position_consistent}"
        )

    os.makedirs(LOG_DIR, exist_ok=True)
    with open(args.out, "w") as f:
        json.dump(results, f, indent=2)
    print(f"wrote {args.out}")


if __name__ == "__main__":
    main()

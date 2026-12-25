"""
Token-level stability analysis for the judge-verdict-survival run -- same
methodology as Part 1's stability_test() in deterministic-inference/scripts/
gpu_experiment.py, extended across both engines and all four prompts.

For each (engine, determinism, prompt), checks whether every batch size's
token output is identical to that cell's own batch=1 output. Also reports
each batch=1 output's first-diff-token-index against the global anchor
(vLLM, default kernels, batch=1).

Reads logs/candidates_*.json (produced by generate_candidates.py). Prints
only -- does not write any files.
"""
import json
import os

LOG_DIR = os.path.join(os.path.dirname(__file__), "..", "logs")


def load(engine, determinism):
    path = os.path.join(LOG_DIR, f"candidates_{engine}_{determinism}.json")
    with open(path) as f:
        return json.load(f)


def first_diff(a, b):
    n = min(len(a), len(b))
    for i in range(n):
        if a[i] != b[i]:
            return i
    return n if len(a) != len(b) else None


def main():
    cells = [(e, d) for e in ("vllm", "sglang") for d in ("default", "invariant")]
    data = {cd: load(*cd) for cd in cells}

    anchor_by_prompt = {}
    for row in data[("vllm", "default")]:
        if row["is_anchor"]:
            anchor_by_prompt[row["prompt_id"]] = row["token_ids"]

    prompt_ids = sorted({row["prompt_id"] for row in data[("vllm", "default")]})

    print("=== WITHIN-CELL STABILITY (vs that cell's own batch=1) ===")
    print(f"{'prompt':<18}{'engine':<8}{'determinism':<12}{'batch':>6}  {'identical?':>10}  first-diff")
    print("-" * 72)
    for prompt_id in prompt_ids:
        for engine, determinism in cells:
            rows = [r for r in data[(engine, determinism)] if r["prompt_id"] == prompt_id]
            rows.sort(key=lambda r: r["batch_size"])
            base = rows[0]["token_ids"]
            for r in rows:
                fd = first_diff(base, r["token_ids"])
                identical = fd is None
                print(
                    f"{prompt_id:<18}{engine:<8}{determinism:<12}{r['batch_size']:>6}  "
                    f"{str(identical):>10}  {'-' if identical else fd}"
                )

    print("\n=== EACH CELL'S BATCH=1 vs GLOBAL ANCHOR (vLLM default batch=1) ===")
    print(f"{'prompt':<18}{'engine':<8}{'determinism':<12}  {'identical?':>10}  first-diff")
    print("-" * 68)
    for prompt_id in prompt_ids:
        anchor = anchor_by_prompt[prompt_id]
        for engine, determinism in cells:
            if engine == "vllm" and determinism == "default":
                continue  # that *is* the anchor
            rows = [r for r in data[(engine, determinism)] if r["prompt_id"] == prompt_id and r["batch_size"] == 1]
            r = rows[0]
            fd = first_diff(anchor, r["token_ids"])
            identical = fd is None
            print(f"{prompt_id:<18}{engine:<8}{determinism:<12}  {str(identical):>10}  {'-' if identical else fd}")


if __name__ == "__main__":
    main()

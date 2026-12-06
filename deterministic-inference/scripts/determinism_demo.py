"""
Deterministic-inference foundation demos (CPU only, no GPU needed).
Produces real, reproducible output for the blog post's foundational sections.
"""
import math
import numpy as np

LINE = "-" * 68

def demo1_nonassociativity():
    print(LINE)
    print("DEMO 1: Floating point addition is not associative")
    print(LINE)
    a = (0.1 + 1e20) - 1e20
    b = 0.1 + (1e20 - 1e20)
    print(f"(0.1 + 1e20) - 1e20 = {a!r}")
    print(f"0.1 + (1e20 - 1e20) = {b!r}")
    print(f"Same three numbers, different grouping -> {a!r} vs {b!r}")
    print()


def demo2_reduction_order():
    print(LINE)
    print("DEMO 2: Summation ORDER changes the result (float32)")
    print(LINE)
    rng = np.random.default_rng(0)
    # mixed magnitudes: this is what makes order matter
    big = rng.uniform(1e6, 1e7, size=500).astype(np.float32)
    small = rng.uniform(1e-3, 1e-2, size=9500).astype(np.float32)
    x = np.concatenate([big, small])
    rng.shuffle(x)

    seq = np.float32(0.0)
    for v in x:
        seq = np.float32(seq + v)

    rev = np.float32(0.0)
    for v in x[::-1]:
        rev = np.float32(rev + v)

    pairwise = np.add.reduce(x, dtype=np.float32)          # numpy pairwise
    true = math.fsum(x.astype(np.float64))                  # exact-ish reference

    print(f"sequential  (float32): {seq!r}")
    print(f"reversed    (float32): {rev!r}")
    print(f"pairwise    (float32): {pairwise!r}")
    print(f"fsum        (float64): {true!r}")
    print(f"max spread among float32 orders: {max(seq,rev,pairwise)-min(seq,rev,pairwise):.6f}")
    print()


def demo3_argmax_flip():
    print(LINE)
    print("DEMO 3: Reduction order flips which token 'wins' (argmax)")
    print(LINE)
    # Two candidate tokens. Their TRUE logits are nearly tied.
    # Each logit is a dot product (a sum of many contributions), exactly the
    # kind of reduction a GPU splits differently depending on batch size.
    # We compute each logit two ways (two valid orderings) and watch the
    # winner change -- with NO change to the input numbers.
    def find_flip():
        for seed in range(100000):
            rng = np.random.default_rng(seed)
            n = 1024
            # Two DIFFERENT tokens (independent contribution patterns),
            # mixed magnitudes. We force their TRUE (float64) scores to be
            # essentially tied, so independent float32 rounding decides the
            # winner -- and the winner depends on summation order.
            ca64 = rng.standard_normal(n) * rng.uniform(1, 5e3, n)
            cb64 = rng.standard_normal(n) * rng.uniform(1, 5e3, n)
            # shift cb so fsum(cb) == fsum(ca): subtract the per-element gap
            cb64 = cb64 - (math.fsum(cb64) - math.fsum(ca64)) / n
            ca = ca64.astype(np.float32)
            cb = cb64.astype(np.float32)

            def seq_sum(c, order):
                s = np.float32(0.0)
                for v in c[order]:
                    s = np.float32(s + v)
                return s

            fwd = np.arange(n)
            rev = fwd[::-1]

            a_fwd, b_fwd = seq_sum(ca, fwd), seq_sum(cb, fwd)
            a_rev, b_rev = seq_sum(ca, rev), seq_sum(cb, rev)

            win_fwd = "A" if a_fwd > b_fwd else "B"
            win_rev = "A" if a_rev > b_rev else "B"
            if win_fwd != win_rev:
                return seed, (a_fwd, b_fwd, win_fwd), (a_rev, b_rev, win_rev)
        return None

    res = find_flip()
    if res is None:
        print("No flip found in search range (unexpected).")
        return
    seed, fwd, rev = res
    print(f"Reproducible with numpy default_rng(seed={seed}), n=1024 float32 contributions")
    print(f"forward-order sum:  logit_A={fwd[0]!r}  logit_B={fwd[1]!r}  -> winner {fwd[2]}")
    print(f"reversed-order sum: logit_A={rev[0]!r}  logit_B={rev[1]!r}  -> winner {rev[2]}")
    print("Same inputs. Only the summation order changed. The chosen token changed.")
    print()


if __name__ == "__main__":
    print(f"numpy {np.__version__}\n")
    demo1_nonassociativity()
    demo2_reduction_order()
    demo3_argmax_flip()

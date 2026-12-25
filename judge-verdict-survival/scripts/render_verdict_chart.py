"""
Renders the judge-verdict breakdown chart for "Deterministic Inference,
Part 2" from the ACTUAL verdicts.json counts (see analyze_stability.py and
the verdict-counting snippet in the post's drafting notes). No invented or
estimated values.

Excludes the anchor-vs-itself sanity-check comparison (one per prompt,
vLLM/default/batch=1 judged against its own text) from the 24 raw pairs per
prompt, since that comparison is guaranteed to be a tie and isn't a test of
anything -- 23 real comparisons per prompt, 92 total across 4 prompts.
"""
import os
import matplotlib.pyplot as plt

# --- measured data (from logs/verdicts.json, counted exactly, self-comparison excluded) ---
DATA = {
    "cap-tradeoff": {"tie": 21, "anchor": 0, "excluded": 2},
    "first-talk-advice": {"tie": 12, "anchor": 0, "excluded": 11},
    "stale-cache": {"tie": 5, "anchor": 6, "excluded": 12},
    "water-bottle": {"tie": 21, "anchor": 2, "excluded": 0},
}
TOTAL_PER_PROMPT = 23

# --- validated dark palette (dataviz skill, mode=dark, surface #191919) ---
SURFACE = "#191919"
INK_PRIMARY = "#efefef"
INK_SECONDARY = "#9c9c9c"
GRID = "#303030"
STATUS_GOOD = "#0aac23"       # tie -- verdict stable
STATUS_WARNING = "#fbb315"    # anchor wins -- real content-driven flip
NEUTRAL_EXCLUDED = "#9c9c9c"  # position-biased, excluded from signal (contrast 6.4:1 vs surface)

plt.rcParams.update({
    "figure.facecolor": SURFACE,
    "axes.facecolor": SURFACE,
    "text.color": INK_PRIMARY,
    "axes.edgecolor": GRID,
    "axes.labelcolor": INK_SECONDARY,
    "xtick.color": INK_SECONDARY,
    "ytick.color": INK_SECONDARY,
    "font.size": 12,
    "font.family": "DejaVu Sans",
})

prompts = list(DATA.keys())
tie_vals = [DATA[p]["tie"] for p in prompts]
anchor_vals = [DATA[p]["anchor"] for p in prompts]
excluded_vals = [DATA[p]["excluded"] for p in prompts]

fig, ax = plt.subplots(figsize=(8.5, 5))
fig.suptitle(
    "Judge verdict breakdown: anchor vs. cell, 23 real comparisons per prompt (measured)",
    color=INK_PRIMARY, fontsize=12, y=1.02,
)

y_pos = range(len(prompts))
bar_h = 0.55

left = [0] * len(prompts)
segments = [
    ("tie", tie_vals, STATUS_GOOD),
    ("anchor wins", anchor_vals, STATUS_WARNING),
    ("position-biased (excluded)", excluded_vals, NEUTRAL_EXCLUDED),
]

for label, vals, color in segments:
    bars = ax.barh(list(y_pos), vals, left=left, height=bar_h, color=color, label=label,
                    edgecolor=SURFACE, linewidth=2)
    for i, (v, l) in enumerate(zip(vals, left)):
        if v > 0:
            text_color = "#0b0b0b" if color == STATUS_WARNING else "#ffffff"
            ax.text(l + v / 2, i, str(v), ha="center", va="center",
                    color=text_color, fontsize=11, fontweight="bold")
    left = [l + v for l, v in zip(left, vals)]

ax.set_yticks(list(y_pos))
ax.set_yticklabels(prompts)
ax.set_xlim(0, TOTAL_PER_PROMPT)
ax.set_xlabel("comparisons (of 23)")
ax.invert_yaxis()
for spine in ["top", "right", "left"]:
    ax.spines[spine].set_visible(False)
ax.spines["bottom"].set_color(GRID)
ax.grid(axis="x", color=GRID, linewidth=0.8, zorder=0)
ax.set_axisbelow(True)

ax.legend(loc="upper center", bbox_to_anchor=(0.5, -0.12), ncol=3,
          frameon=False, labelcolor=INK_PRIMARY, fontsize=10)

out_path = "/Users/kraghavan/KarthikaRepo/AI/kraghavan.github.io/assets/images/deterministic-inference/diagram4-judge-verdict-breakdown.png"
os.makedirs(os.path.dirname(out_path), exist_ok=True)
fig.savefig(out_path, dpi=200, facecolor=SURFACE, bbox_inches="tight")
print("saved", out_path)

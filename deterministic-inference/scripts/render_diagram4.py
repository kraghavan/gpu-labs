"""
Renders DIAGRAM 4 for the "What Is Deterministic Inference, Really?" post from
the ACTUAL measured numbers in pass_default.log / pass_invariant.log. No
invented or estimated values -- every number here traces to those two log
files (see the stability/throughput extraction in the conversation).
"""
import matplotlib.pyplot as plt
import matplotlib.patches as mpatches

# --- measured data (from pass_default.log / pass_invariant.log) ---
BATCH_SIZES = [1, 2, 4, 8, 16, 32]
IDENTICAL_DEFAULT = [True, False, False, False, False, False]
IDENTICAL_INVARIANT = [True, True, True, True, True, True]

THROUGHPUT_OFF = 5079.7
THROUGHPUT_ON = 3077.6
DROP_PCT = (THROUGHPUT_OFF - THROUGHPUT_ON) / THROUGHPUT_OFF * 100

# --- validated dark palette (dataviz skill, mode=dark, surface #191919) ---
SURFACE = "#191919"
INK_PRIMARY = "#efefef"
INK_SECONDARY = "#9c9c9c"
GRID = "#303030"
STATUS_GOOD = "#0aac23"
STATUS_CRITICAL = "#dc3c3d"
CAT_BLUE = "#338ced"
CAT_ORANGE = "#e76624"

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

fig, (ax_stab, ax_tput) = plt.subplots(1, 2, figsize=(11, 4.6), gridspec_kw={"width_ratios": [1.3, 1]})
fig.suptitle("Batch-invariance experiment: Qwen3-1.7B on 1x A10 (measured)", color=INK_PRIMARY, fontsize=13, y=1.02)

# ---------------- Panel A: stability status grid ----------------
rows = [("default kernels", IDENTICAL_DEFAULT), ("batch-invariant", IDENTICAL_INVARIANT)]
ax_stab.set_xlim(-0.5, len(BATCH_SIZES) - 0.5)
ax_stab.set_ylim(-0.5, 1.5)
ax_stab.set_xticks(range(len(BATCH_SIZES)))
ax_stab.set_xticklabels([str(b) for b in BATCH_SIZES])
ax_stab.set_yticks([0, 1])
ax_stab.set_yticklabels([r[0] for r in rows])
ax_stab.set_xlabel("batch size")
ax_stab.set_title("Target prompt: output identical to batch-1 baseline?", color=INK_PRIMARY, fontsize=11)
ax_stab.invert_yaxis()
for spine in ax_stab.spines.values():
    spine.set_visible(False)

cell_w, cell_h = 0.86, 0.86
for row_idx, (_, values) in enumerate(rows):
    for col_idx, ident in enumerate(values):
        color = STATUS_GOOD if ident else STATUS_CRITICAL
        label = "same" if ident else "diff"
        rect = mpatches.FancyBboxPatch(
            (col_idx - cell_w / 2, row_idx - cell_h / 2), cell_w, cell_h,
            boxstyle="round,pad=0,rounding_size=0.08",
            linewidth=0, facecolor=color,
        )
        ax_stab.add_patch(rect)
        ax_stab.text(col_idx, row_idx, label, ha="center", va="center",
                     color="#ffffff", fontsize=12, fontweight="bold")

legend_handles = [
    mpatches.Patch(facecolor=STATUS_GOOD, label="identical"),
    mpatches.Patch(facecolor=STATUS_CRITICAL, label="diverged"),
]
ax_stab.legend(handles=legend_handles, loc="upper center", bbox_to_anchor=(0.5, -0.28),
               ncol=2, frameon=False, labelcolor=INK_PRIMARY, fontsize=10)

# ---------------- Panel B: throughput ----------------
configs = ["flag OFF", "flag ON"]
values = [THROUGHPUT_OFF, THROUGHPUT_ON]
colors = [CAT_BLUE, CAT_ORANGE]
bars = ax_tput.bar(configs, values, color=colors, width=0.55)
ax_tput.set_ylabel("tok/s")
ax_tput.set_title("Throughput (64-prompt fixed workload)", color=INK_PRIMARY, fontsize=11)
ax_tput.spines["top"].set_visible(False)
ax_tput.spines["right"].set_visible(False)
ax_tput.spines["left"].set_color(GRID)
ax_tput.spines["bottom"].set_color(GRID)
ax_tput.grid(axis="y", color=GRID, linewidth=0.8, zorder=0)
ax_tput.set_axisbelow(True)

for bar, val in zip(bars, values):
    ax_tput.text(bar.get_x() + bar.get_width() / 2, val + 80, f"{val:,.1f}",
                 ha="center", va="bottom", color=INK_PRIMARY, fontsize=10, fontweight="bold")

ax_tput.set_ylim(0, max(values) * 1.3)
ax_tput.text(0.5, max(values) * 1.18, f"-{DROP_PCT:.1f}%", ha="center", va="bottom",
             color=STATUS_CRITICAL, fontsize=12, fontweight="bold")

out_path = "/Users/kraghavan/KarthikaRepo/AI/kraghavan.github.io/assets/images/deterministic-inference/diagram4-batch-invariance-results.png"
import os
os.makedirs(os.path.dirname(out_path), exist_ok=True)
fig.savefig(out_path, dpi=200, facecolor=SURFACE, bbox_inches="tight")
print("saved", out_path)

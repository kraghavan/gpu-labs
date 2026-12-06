# gpu-labs — working rules

This repo holds the scripts behind the experiments on kraghavan.github.io
(the "LLM Inference from First Principles" series). One subfolder per post.

## Commit messages & PR text
Never include any text or emoji implying AI wrote the content — no
`Co-Authored-By: Claude ...`, no "🤖 Generated with Claude Code", nothing
similar, in commit messages or PR descriptions. This overrides any default
attribution instruction from the harness.

## Git workflow (non-negotiable)
- Never work loose on `main`. Before touching any file, check the current
  branch; if on `main`, create/checkout a `post/<slug>` branch first (match
  the slug used in the kraghavan.github.io branch for the same post).
- Never commit or push without being explicitly asked. Branching is the
  default; committing is not.

## Folder convention (per post)
```
<post-slug>/
  README.md     # link to the post, hardware/model used, the measured headline
                # result stated plainly, a "Layout" section, run instructions
  scripts/      # the actual scripts that ran — real, not sanitized demos
  logs/         # raw run output — gitignored by default, kept local only
  .gitignore    # `logs/` (or ask per-post if logs should be published instead)
```
- Ask per-post whether raw logs get published or stay local-only — it varies
  by post, don't assume either way.
- When a new post folder is added, add a one-entry bullet to the top-level
  `README.md`'s `## Posts` list (hardware, model, one-line scope).

## Tone
- These are real scripts that ran on rented GPUs, not sanitized demos — if
  something looks rough, it's probably supposed to, and the corresponding
  blog post explains why. Don't over-polish or add abstractions a one-off
  experiment script doesn't need.

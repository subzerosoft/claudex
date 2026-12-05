---
name: codex-review
description: Ask Codex CLI (astra, model gpt-6.2-astra) for an adversarial, independent code review of uncommitted changes, a branch diff, a commit, or a specific implementation. This is how astra is invoked for review work, and it is the DEFAULT route for the adversarial pass over any change that astra did NOT write — work implemented by opus (the default implementer), sonnet or haiku, sol, glm, neon, or Claude editing directly — use it proactively once such an implementation exists, not only when the user asks. It runs alongside the lead's own review, not instead of it. sol (the same command with the model set to gpt-6.2-sol) takes the pass when astra is busy, near a limit, or wrote the code; never send a codex model to review its own edits. Authorship is decided by which model actually made the edits, not by which skill was invoked. Also use when the user asks Claude to have Codex, astra or sol review work, audit a diff, find bugs or regressions, or compare an implementation against requirements. Claude still owns the verdict; this supplies the challenger perspective, not the decision.
---

# Codex Review

Use Codex as the adversarial reviewer once an implementation exists. astra attacks it by default, whoever else wrote it: opus (the usual case), sonnet or haiku, sol, glm, neon, or Claude editing directly. The lead (fable) also reviews the same change itself; astra's pass is the second, independent review, not a replacement for the lead's. Astra reviews from outside the context that produced the change, which is the point: the model that wrote the code is never its only reviewer.

The same rule picks the reviewer. It is astra unless astra wrote the code or is busy or near a limit; then it is sol (the same command with sol's model id, below); glm takes the pass when neither codex model can, unless glm wrote the code. A codex model never reviews a diff its own `codex exec` run produced. Judge authorship by which model actually made the edits, not by which skill was invoked: opus edits inside a codex-implementation run are opus's work, and a mixed diff is partitioned by author only when the reviewer wrote part of it — name the files or hunks the reviewer did not write as the scope on the prompt's first line, and send the rest to the other codex model; if the hunks cannot be separated, glm attacks the whole diff instead, or, if glm wrote part of it too, the lead reviews alone and says so. Send the reviewer in to find what is wrong, not to summarize what changed.

A quick check mid-task (does this function do what I think?) is Claude's own to make and needs no Codex run; this skill is the adversarial pass once an implementation has landed, which every implementation gets, trivial sweeps included. Do not delegate review just to avoid reading the code yourself, and do not let the reviewer's verdict stand on its own — Claude (fable, or opus as fallback) verifies the findings and owns the outcome. Treat Codex's output as evidence, not authority.

## Workflow

1. Identify the review target: uncommitted changes, base branch, commit SHA, PR checkout, or specific files.
2. Create a temporary artifact directory for the Codex report.
3. Run `codex review` with a focused review prompt whose first line names the scope (see below).
4. Read Codex's report and verify important claims against the code before presenting them.

Use one of these command shapes:

```bash
ARTIFACT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/codex-review.XXXXXX")"
REPORT="$ARTIFACT_DIR/report.md"
PROMPT="$ARTIFACT_DIR/prompt.md"

# Run from the repo root (`codex review` has no -C flag; a leading `codex -C ...` also falls outside
# the `Bash(codex review *)` allowlist and triggers a permission prompt).
#
# codex-cli 0.151+: a custom prompt and the scope flags (--uncommitted / --base / --commit) are
# mutually exclusive — combining them exits 2 before any review runs. The adversarial prompt is the
# point of this skill, so state the scope on the prompt's first line and pass no scope flag.
#
# Name the model on every call — never lean on the CLI default, which the Codex desktop app
# rewrites. `codex review` has no -m flag, and the review itself runs in a sub-session that takes
# `review_model` over `model` whenever the config sets one, so pass both, with the same id.
# astra, the default reviewer:
codex review -c model="gpt-6.2-astra" -c review_model="gpt-6.2-astra" -c model_reasoning_effort="xhigh" -c service_tier="priority" - < "$PROMPT" > "$REPORT"

# sol as the reviewer (astra busy, near a limit, or the author): the same command with sol's id.
codex review -c model="gpt-6.2-sol" -c review_model="gpt-6.2-sol" -c model_reasoning_effort="xhigh" -c service_tier="priority" - < "$PROMPT" > "$REPORT"

# Built-in review prompt only (no custom instructions): exactly one scope flag, no prompt argument.
codex review -c model="gpt-6.2-astra" -c review_model="gpt-6.2-astra" -c model_reasoning_effort="xhigh" -c service_tier="priority" --uncommitted > "$REPORT"
codex review -c model="gpt-6.2-astra" -c review_model="gpt-6.2-astra" -c model_reasoning_effort="xhigh" -c service_tier="priority" --base main > "$REPORT"
codex review -c model="gpt-6.2-astra" -c review_model="gpt-6.2-astra" -c model_reasoning_effort="xhigh" -c service_tier="priority" --commit <sha> > "$REPORT"
```

Say which model ran the pass when it was not astra.

Always pass `-c model_reasoning_effort=...`. Default to `"xhigh"`, but pick a different level when the task warrants it (ladder: low/medium/high/xhigh/max/ultra) — e.g. max for broad or high-stakes diffs. Name the model (as both `model` and `review_model`) and keep `-c service_tier="priority"` (fast mode) on every call too: nothing a delegated run needs may come from `~/.codex/config.toml`, which is my interactive state and gets rewritten by the Codex desktop app.

## Review Prompt

Ask Codex for an adversarial stance:

```text
Scope: <the uncommitted changes (staged, unstaged, untracked) | the current branch against <base> |
commit <sha>>. Run the matching git command first (`git status --short` and `git diff`,
`git diff <base>...HEAD`, or `git show <sha>`) so you review exactly that set of changes.

Review these changes adversarially. Assume something is wrong and find it: bugs, regressions,
missing tests, security issues, and requirement mismatches. Do not summarize what changed.

Prioritize findings over summary. For each finding include:
- severity
- file and line reference
- concrete failure mode
- suggested fix direction

Do not edit files. If there are no substantive findings, say so and name any residual test gaps.
```

Add task-specific context when useful: requirements, risky areas, expected behavior, relevant tests, or files Claude is unsure about.

## Reporting Back

Before relaying a Codex finding, inspect the cited code or diff enough to decide whether the finding is real. In the user-facing response, separate confirmed issues from Codex suggestions you did not verify. Classifier-lane exception: when the change is neon's (or glm's) classifier-lane work and Claude's classifier will not let you read the cited code, judge from the report alone, say so, and never present a report-only verdict as verified.

If Codex finds nothing, say that clearly and mention what review target it inspected.

If astra's run fails or hits a limit, rerun the pass on sol, then glm — skipping whichever of them wrote the code. If `codex` is not installed or no non-author reviewer is left, report the error and review the changes directly instead, saying that no independent pass ran — except classifier-lane work, which Claude may be unable to read: ask the user rather than shipping it unreviewed.

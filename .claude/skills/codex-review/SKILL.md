---
name: codex-review
description: Ask Codex CLI (sol, model gpt-6.1-sol) for an adversarial, independent code review of uncommitted changes, a branch diff, a commit, or a specific implementation. This is how sol is invoked for review work, and it is the DEFAULT route for the adversarial pass over any non-trivial change that sol did NOT write — work implemented by opus (the default implementer), glm-5.3, or Claude editing directly — use it proactively once such an implementation exists, not only when the user asks. It runs alongside the lead's own review, not instead of it. Do not use it on changes sol itself wrote (a codex exec run produced the diff) — the Claude lead reviews those, with glm-5.3 as the adversarial pass. Authorship is decided by which model actually made the edits, not by which skill was invoked, so opus edits inside a codex-implementation run still come here. Also use when the user asks Claude to have Codex or sol review work, audit a diff, find bugs or regressions, or compare an implementation against requirements. Claude still owns the verdict; this supplies the challenger perspective, not the decision.
---

# Codex Review

Use Codex as the adversarial reviewer once an implementation exists that sol did not write — by default, every opus implementation. The lead (fable) also reviews the same change itself; sol's pass is the second, independent review, not a replacement for the lead's. Sol reviews from outside the context that produced the change, which is the point: the model that wrote the code is never its only reviewer. The same rule excludes changes sol itself wrote — when a `codex exec` run produced the diff, the Claude lead (fable, or opus when it is the lead) reviews it in the main loop instead of sending it back here. Judge authorship by which model actually made the edits, not by which skill was invoked: opus edits inside a codex-implementation run are opus's work and belong here, and a mixed diff is partitioned by author — name the non-sol files or hunks as the scope on the prompt's first line; if the hunks cannot be separated, glm-5.3 attacks the whole diff instead, or, if glm wrote part of it too, the lead reviews alone and says so. Send sol in to find what is wrong, not to summarize what changed.

Prefer Claude's normal review process for small local checks. Do not delegate review just to avoid reading the code yourself, and do not let sol's verdict stand on its own — Claude (fable, or opus as fallback) verifies the findings and owns the outcome. Treat Codex's output as evidence, not authority.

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
# point of this skill, so state the scope on the prompt's first line and pass no scope flag:
codex review -c model_reasoning_effort="high" - < "$PROMPT" > "$REPORT"

# Built-in review prompt only (no custom instructions): exactly one scope flag, no prompt argument.
codex review -c model_reasoning_effort="high" --uncommitted > "$REPORT"
codex review -c model_reasoning_effort="high" --base main > "$REPORT"
codex review -c model_reasoning_effort="high" --commit <sha> > "$REPORT"
```

Always pass `-c model_reasoning_effort=...`. Default to `"high"`, but pick a different level when the task warrants it (ladder: low/medium/high/xhigh/max/ultra) — e.g. xhigh/max for broad or high-stakes diffs.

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

Before relaying a Codex finding, inspect the cited code or diff enough to decide whether the finding is real. In the user-facing response, separate confirmed issues from Codex suggestions you did not verify. Classifier-lane exception: when the change is glm-5.3's classifier-lane work and Claude's classifier will not let you read the cited code, judge from the report alone, say so, and never present a report-only verdict as verified.

If Codex finds nothing, say that clearly and mention what review target it inspected.

If `codex` is not installed or the command fails, report the error and review the changes directly instead, saying that no independent pass ran — except classifier-lane work, which Claude may be unable to read: ask the user rather than shipping it unreviewed.

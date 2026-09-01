---
name: codex-review
description: Ask Codex CLI (gpt-5.6-sol) for an adversarial, independent code review of uncommitted changes, a branch diff, a commit, or a specific implementation. This is how gpt-5.6-sol is invoked for review work, and it is the DEFAULT route for the adversarial pass over any non-trivial change — use proactively once an implementation exists, not only when the user asks. Also use when the user asks Claude to have Codex or gpt-5.6-sol review work, audit a diff, find bugs or regressions, or compare an implementation against requirements. Claude still owns the verdict; this supplies the challenger perspective, not the decision.
---

# Codex Review

Use Codex as the adversarial reviewer once an implementation exists. Sol reviews from outside the context that produced the change, which is the point: the model that wrote the code is never its only reviewer. Send it in to find what is wrong, not to summarize what changed.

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

Before relaying a Codex finding, inspect the cited code or diff enough to decide whether the finding is real. In the user-facing response, separate confirmed issues from Codex suggestions you did not verify.

If Codex finds nothing, say that clearly and mention what review target it inspected.

If `codex` is not installed or the command fails, report the error and offer to review the changes directly instead.

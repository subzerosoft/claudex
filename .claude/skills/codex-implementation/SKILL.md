---
name: codex-implementation
description: Ask Codex CLI (sol, model gpt-6.2-sol) to implement scoped code changes in the current repository, then have Claude inspect the resulting diff and verification. This is how sol is invoked for implementation work. It is NOT the default implementer — an opus subagent is; use this when opus and sonnet are limited out or unavailable (the implementation chain opus → sonnet → sol → glm), when the user asks Claude to have Codex or sol implement something, or when the change needs machine-level access outside the repo that sol is already authorized for. astra (gpt-6.2-astra) implements here only as an escalation, when opus is out and the task is beyond sonnet and sol.
---

# Codex Implementation

Use Codex as the implementation agent for bounded code changes, including writing and running tests. The role split: Claude (fable) specifies, plans, orchestrates, and reviews; opus normally implements, and sol steps in here after sonnet in the implementation chain (opus → sonnet → sol → glm). Claude remains responsible for scoping the task, reviewing the diff, running or checking verification, and explaining the final result.

Implementation defaults to an opus subagent (`model: 'opus'`), not here; come here when opus and sonnet are limited out (the implementation fallback chain in CLAUDE.md: opus → sonnet → sol → glm) or the user asks for sol, and say which model actually did the work. Fable edits directly only when delegation overhead would exceed the task. astra is the reviewer, not an implementer: escalate an implementation to it (swap the model in the command below to `-c model="gpt-6.2-astra"`) only when opus is out and the task is beyond sonnet and sol, and then sol reviews it. Do not let Codex commit, push, deploy, or edit global config unless the user explicitly asked for that.

## Workflow

1. Pin the current state with `git status --short` and note any user changes already present.
2. Define the implementation scope: files or behavior to change, files to avoid, constraints, and verification commands.
3. Create a temporary artifact directory for Codex's report.
4. Run `codex exec` with repo write access.
5. After Codex exits, inspect `git status` and `git diff`.
6. Run the cheapest reliable verification yourself when practical.
7. Report what Codex changed, what Claude verified, and any remaining risks.

Use this command shape:

```bash
ARTIFACT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/codex-implementation.XXXXXX")"
REPORT="$ARTIFACT_DIR/report.md"
PROMPT="$ARTIFACT_DIR/prompt.md"

# Write a self-contained prompt to $PROMPT, then run:
codex exec \
  -C "$PWD" \
  -c model="gpt-6.2-sol" \
  -c model_reasoning_effort="xhigh" \
  -c service_tier="priority" \
  --add-dir "$ARTIFACT_DIR" \
  -s workspace-write \
  -o "$REPORT" \
  "$(cat "$PROMPT")" < /dev/null
```

`< /dev/null` is load-bearing: like `opencode run`, `codex exec` reads stdin to EOF when stdin is not a
terminal ("Reading additional input from stdin...") and the Bash tool hands it a socket that never
closes, so without the redirect the run idles forever before contacting the model (observed
2026-09-15: zero CPU after minutes). Always pass it; background the call for long runs.

Always pass `-c model_reasoning_effort=...`. Default to `"xhigh"`, but pick a different level when the task warrants it (ladder: low/medium/high/xhigh/max/ultra) — e.g. medium for trivial mechanical patches, max for gnarly changes. Name the model and keep `-c service_tier="priority"` (fast mode) on every call too: nothing a delegated run needs may come from `~/.codex/config.toml`, which is my interactive state and gets rewritten by the Codex desktop app.

Use `-s workspace-write` by default. Use `-s danger-full-access` only when the implementation truly needs access outside the repo, app launch automation, simulator work, package manager global state, or other machine-level operations.

## Prompt Requirements

Tell Codex:

- The exact implementation goal and acceptance criteria.
- The repo path and current branch context if relevant.
- Which existing patterns, files, or tests to inspect first.
- Files or behavior that must not be changed.
- That it must preserve unrelated user changes.
- That it must not commit, push, deploy, or edit global config.
- Which verification commands to run, or to explain why they were skipped.
- To write a concise final report with files changed, verification, and unresolved questions.

Keep the task bounded. If the requested work bundles several substantial changes, split it into separate Codex runs or ask the user to choose the first scope.

## Example Prompt

```text
You are implementing a scoped change for Claude.

Repository: /absolute/path/to/repo
Artifact directory: /tmp/codex-implementation.xxxxxx

Goal:
- Add keyboard navigation to the command palette.

Acceptance criteria:
- ArrowUp and ArrowDown move the highlighted item.
- Enter selects the highlighted item.
- Escape closes the palette.
- Existing mouse behavior keeps working.

Constraints:
- Preserve unrelated user changes.
- Do not commit, push, deploy, or edit global config.
- Follow existing component and test patterns.

Verification:
- Run the focused component tests if available.
- Otherwise run the nearest relevant typecheck or test command and explain the choice.

Report:
- Files changed
- Behavioral summary
- Verification run and result
- Anything blocked or uncertain
```

## Review After Codex

Always inspect Codex's diff before telling the user the work is done. The Claude lead (fable, or opus when it is the lead) reviews it: read the diff against the acceptance criteria, check the verification it claims, and attack it yourself. The adversarial pass goes to the codex model that did not write it, through codex-review: astra attacks sol's edits, and sol attacks an astra escalation (the codex-review command with sol's model id). Never let a codex model review its own edits — that is the model grading its own work; if the other one is busy or near a limit, glm takes the pass. If opus finished what sol started, those edits are opus's: astra reviews the whole diff as usual. Revert only Codex-created mistakes when you are sure they are not user changes. If Codex leaves the repo in a worse state or changes unrelated files, stop and report the issue with the diff summary.

If `codex` is not installed or the command fails, report the error and drop to the highest implementer still available: an opus or sonnet subagent if either is still available, otherwise glm (or implement directly when the change is small). Say which model did the work.

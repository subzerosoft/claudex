---
name: codex-computer-use
description: Ask Codex CLI (sol, model gpt-6.2-sol) to run local app verification that needs computer use — browser automation, simulators, screenshots, app launching, or independent runtime inspection. This is how sol is invoked for computer-use work, and it is the DEFAULT route whenever a task requires computer use (testing an app or UI) — prefer sol over Claude driving the browser or simulator itself. Use proactively for app/UI testing, and when the user asks Claude to have Codex or sol test a flow, verify UI behavior, inspect a running app, capture screenshots, or report feedback on implemented behavior.
---

# Codex Computer Use

Use Codex as the default agent when the task needs real UI interaction, screenshots, simulator/browser/device state, or an independent runtime check outside Claude's current context. Computer-use testing routes to sol in preference to Claude driving the browser or simulator itself: sol handles the runtime interaction and reports back; Claude (fable) judges the evidence.

Do not use this for ordinary code reading, typechecking, linting, or tests Claude can run directly. Launching apps, simulators, or browsers to verify the requested work is fine without asking; ask first only if the run could disrupt the user's environment beyond that (closing their apps, changing system settings, acting on real accounts or data).

## Workflow

1. Create a temporary artifact directory.
2. Give Codex a self-contained prompt with the repo path, exact flow, constraints, artifact directory, and report format.
3. Run `codex exec` non-interactively.
4. Read Codex's report, inspect or reference screenshot paths, and summarize the result for the user.

Use this command shape:

```bash
ARTIFACT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/codex-computer-use.XXXXXX")"
REPORT="$ARTIFACT_DIR/report.md"
PROMPT="$ARTIFACT_DIR/prompt.md"

# Write a self-contained prompt to $PROMPT, then run:
codex exec \
  -C "$PWD" \
  -c model="gpt-6.2-sol" \
  -c model_reasoning_effort="xhigh" \
  -c service_tier="priority" \
  --add-dir "$ARTIFACT_DIR" \
  -s danger-full-access \
  -o "$REPORT" \
  "$(cat "$PROMPT")" < /dev/null
```

`< /dev/null` is load-bearing, exactly as in codex-implementation: `codex exec` reads stdin to EOF when
stdin is not a terminal, and the Bash tool hands it a socket that never closes, so without the
redirect the run idles forever before contacting the model. Always pass it; background the call for
long runs.

Always pass `-c model_reasoning_effort=...`. Default to `"xhigh"`, but pick a different level when the task warrants it (ladder: low/medium/high/xhigh/max/ultra) — e.g. medium for simple click-through checks. Name the model and keep `-c service_tier="priority"` (fast mode) on every call too: nothing a delegated run needs may come from `~/.codex/config.toml`, which is my interactive state and gets rewritten by the Codex desktop app.

Use `-s danger-full-access` for GUI automation, iOS simulators, desktop app launching, screenshots, or access outside the repo. For non-GUI checks that only need the repo and artifact directory, prefer `-s workspace-write`. Add `--skip-git-repo-check` when the working directory is not a git repository.

## Prompt Requirements

Tell Codex:

- The exact behavior to verify.
- The platform and app type, such as iOS, web, Electron, CLI, or desktop.
- Known launch commands, test credentials, seed data, deep links, or fixtures.
- Whether source edits are allowed. Default to no edits.
- Where screenshots, logs, and the final report should be saved.
- To return pass, fail, or blocked, plus steps performed, observed behavior, screenshot paths, and actionable feedback.

Keep the prompt specific enough that Codex does not need the surrounding Claude conversation.

The run's report is evidence for the lead to judge, not an implementation, so it gets no adversarial pass. Source edits are different: if the prompt allowed them and sol made any, those edits are an implementation sol wrote and get the normal review — astra attacks them through codex-review and the lead reviews them too.

## Fallback

If `codex` is not installed or sol is limited out, fall back to Claude driving the browser or simulator itself — an opus subagent by default, fable for a quick check — and say which model did the run.

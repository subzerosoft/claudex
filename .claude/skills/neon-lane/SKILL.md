---
name: neon-lane
description: How to run a task on neon (Google's Gemini 4 Neon) through the Antigravity CLI `agy`. neon is the DEFAULT route for any task about machine learning, AI models (training, fine-tuning, inference, evals, model internals) or cyber-security unless the user says otherwise, and for a task Claude's classifier blocks or fable/opus refuses and would otherwise drop to a weaker model. Load this before handing work to neon — the `agy -p` command shape, the model slug, the permission mode, reading the JSON result, quota, what Google's terms allow, and the fallbacks when neon is unavailable. The routing decision (when neon) lives in CLAUDE.md; this is the how.
---

# The neon lane

neon is Google's Gemini 4 Neon, reached only through the Antigravity CLI, `agy`. It takes two kinds
of work (the trigger is in `~/.claude/CLAUDE.md`):

- **The ML and security lane** — any task about machine learning, AI models or cyber-security,
  unless I say otherwise.
- **The classifier lane** — a task Claude's classifier blocks, or one fable/opus refuses and the
  session would hand to a weaker model. It goes to neon instead of that weaker model. A task that
  stopped because it needs my input or my authorisation has not been refused: ask me.

The lead still writes the spec and the plan and owns the verdict; neon does the work under them —
investigation, implementation, tests, diagnosis. If the session has already been moved to a weaker
model, that model is plumbing, as in CLAUDE.md's fallback rules: it writes the prompt, runs neon,
and relays neon's report and the review rather than forming a verdict.

Two rules outrank the lane. neon is Private N: prompts and the files it reads go to Google, so a
task that trips the private-lane trigger (personal data, real credentials, health, financial or
legal material) belongs to the private lane, whatever its subject. And driving a browser or
simulator stays sol's.

## Command shape

Pin the starting state first — `git status --short`, noting any changes already present — so that
what neon changed can be told apart afterwards. If files the task may touch are already modified,
run neon in a clean worktree or save their `git diff` first: status alone cannot separate my hunks
from neon's.

```bash
ARTIFACT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/neon-lane.XXXXXX")"
PROMPT="$ARTIFACT_DIR/prompt.md"
REPORT="$ARTIFACT_DIR/report.json"
LOG="$ARTIFACT_DIR/stderr.log"

# Write a self-contained prompt to $PROMPT, then run from the repo root (agy has no -C flag):
agy -p "$(cat "$PROMPT")" \
  --model gemini-4-neon-high \
  --mode auto \
  --settings '{"useG1Credits": false}' \
  --output-format json \
  --print-timeout 30m \
  < /dev/null > "$REPORT" 2> "$LOG"
```

Name everything on every call; nothing a delegated run needs may come from
`~/.gemini/antigravity-cli/settings.json`, which is my interactive state:

- `--model gemini-4-neon-high` — the slug carries the effort (`--effort` is not needed). high is
  the default unless I say otherwise; `-xhigh`, `-medium` and `-low` exist. Never substitute another
  model: if the slug is still rejected after the retries below, neon is unavailable.
- `--mode auto` — pinned so a run does not inherit my interactive mode. On my account auto mode is
  not offered: every run prints `warning: --mode auto is not available for this account; continuing
  in the default mode`, and in that mode nothing tried was refused — edits inside and outside the
  workspace and shell commands all ran, with or without `--sandbox`. So an implementation run has my
  full user access, and neon can read anything I can: the prompt's constraints and the review
  afterwards are the only guard. Give it a narrow task and name what it must not touch. Ask me for an isolated
  environment first when the work reads an untrusted repository or artifact — even to inspect it,
  since a file can carry instructions — or executes untrusted code or attack tooling. Do not pass
  `--dangerously-skip-permissions`.
- Two narrower modes, each seen once and not a guarantee: under `--mode plan` a run made no
  workspace edit (it wrote a plan under `~/.gemini/antigravity-cli/brain/` and stopped), so prefer
  it for an investigation and still check `git status` after; under `--mode accept-edits` a shell
  command was denied. When no edits is a hard requirement, give neon a copy it may spoil.
- `--settings '{"useG1Credits": false}'` — session-only. A delegated run must not spend my paid AI
  credits: once the included quota is gone it should fail, so the fallback below applies. Drop this
  flag only when I have said overage is fine. This holds for the subscription sign-in; if `agy` is
  ever switched to a Gemini API key, every run is billed per token and needs my say-so first.
- `--output-format json` — one JSON envelope on stdout; progress and notices go to stderr.
- `--print-timeout` — the only bound on a run (there is no max-turns flag). A run longer than the
  Bash tool's 10 minutes must be backgrounded, and its exit code kept: the report file exists from
  the moment the run starts, so its presence is not completion. Use the Bash tool's completion
  notice, or append `; echo $? > "$ARTIFACT_DIR/exit"` in a wrapper.
- `< /dev/null` — a run returned without it in testing; kept so every worker command has the same
  shape as `codex exec` and `opencode run`.

## Reading the result

`jq -r '.status, .error // empty, .response' "$REPORT"`. A run succeeded only when the exit code is
0, `status` is `SUCCESS` **and** `$LOG` carries no denial. An action refused by policy does not fail
the run: it still exits 0 with `status` `SUCCESS` — sometimes with an empty `response` — and the
only sign is a stderr line such as `no output produced — a tool required the "command" permission
that headless mode cannot prompt for, so it was auto-denied`. A run can also fail after it has
acted: an API error mid-run exits 3 with `status` `ERROR` and an `AGY_ERROR:` line on stderr, with
its edits already on disk. Then verify it like any implementer's work — `git status`, and the diff
of the files the task was meant to touch — except in the classifier lane, where the Review section
decides what the lead reads.

`conversation_id` in the envelope continues the same task with its context:
`agy -p "<follow-up>" --conversation <id>` plus the same flags. A cold run carries about 13–16k
input tokens of setup before the prompt.

## Prompt requirements

As for any implementer: the goal and acceptance criteria, the files and patterns to read first, what
must not change, that it must not commit, push, deploy or edit global config, the verification to
run, and a short final report (files changed, verification, open questions). For security work,
state the scope and the authorisation too: whose system it is and what is in bounds.

In the classifier lane, write the task in the abstract — goal, files, acceptance checks — without
pasting the material the classifier blocked; neon reads the repo itself.

## Review

neon never reviews its own work and is not a reviewer in this doctrine. Edits it makes are "anyone
but astra wrote it": astra attacks them through the codex-review skill (sol if astra is limited,
then glm) and the lead reviews them too. A run that only investigates and edits nothing is evidence
for the lead to judge, not an implementation. For classifier-lane work the lead reviews what the
classifier lets it read and otherwise judges from the reviewer's report, saying so; with no
reviewer left, ask me.

## When neon is unavailable

neon is out when `agy` is missing or signed out, the account fails Google's eligibility check, the
slug is rejected, or the included quota is spent. A missing `agy` is the shell's exit 127 with no
envelope at all; the others were seen as exit 1 with `status` `ERROR` and the reason in `error`
(quota exhaustion is expected to look the same but has not been seen). Relay the exit code and that
text, since the fix (signing in, verifying the account, the plan) is mine. A signed-out `agy -p` waits 60 s for a browser sign-in before it fails with
`"error":"authentication failed or timed out"`; an ineligible account fails at once with
`Eligibility check failed`. `invalid model selection` with a model list that lacks Neon was seen
intermittently on the day the plan was activated: retry up to three times before calling neon out.
When sign-in or quota is in doubt, `agy models` and `agy usage` answer at once (`agy models` exits
0 even when signed out, so read its output); they are diagnostics, not a required step. Say neon is
out, then:

- ML and security lane, not blocked → the ordinary implementation chain, opus first;
- classifier lane → glm (astra reviews); if glm cannot do it, ask me.

If a run died part-way, compare `git status` and the diff with the state pinned before the run:
what changed since is neon's work. Tell the successor what is there, and have those edits reviewed
as neon's.

Signing in is interactive (`agy` with no arguments) and is mine to do.

## Limits Google sets

Run only the unmodified `agy` binary. Google's Antigravity terms (section 6) allow calling the CLI
headless as a tool of another harness; they forbid using its sign-in token in any other client
(opencode plugins included), using the CLI as a raw model proxy, and sharing the account. Never do
any of the three.

## Workflows and parallel runs

Inside a Workflow or the Agent tool, the haiku wrapper from the worker-invocation skill runs the
same command, labelled `neon:<task>`. neon is Multitask Y; parallel runs that edit need
`isolation: 'worktree'`.

## What has and has not been run here

Run on `agy` 1.5.25 with my Google AI Pro account (2026-12-05), in a scratch workspace: the command
above on `gemini-4-neon-high` and `-xhigh`; an unknown slug (exit 1, `invalid model selection`, no
fallback to another model); every mode and permission behaviour described above; a refused command
exiting 0; an API error exiting 3 after its edit had landed; `--conversation` resuming with its
context; and a run with stdin left open. Signed out or ineligible, `agy -p`, `agy models` and
`agy usage` behave as described. `--settings` rejects an unknown key and accepts `useG1Credits`.

Also run end to end on a scratch repo: a small ML implementation through the command above (about
a minute), astra's review of it, and the accepted findings sent back with `--conversation` (about
seven minutes, so do not mistake a slow fix round for a hung one); and a no-edit investigation in
plan mode launched by a haiku wrapper through the Agent tool.

Not yet run: the classifier lane, and a wrapper inside a Workflow. Still from Google's docs, not
observed: that `useG1Credits` off stops a run at the quota, and what auto mode does on an account
that offers it. Correct this file when any of these is seen.

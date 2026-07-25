# Global instructions — my default way of working

Shared, tool-agnostic conventions for every coding agent, in every repo — read and
follow them. The rest of this file is Claude Code-specific: the default operating model — fable
steers, worker models execute — and how to route work across models in the main loop, in subagents
(`Agent`/`Task`), and in workflows.

## Picking the right models for workflows and subagents

Rankings, higher = better.
Cost: Reflects what I actually pay to use the models. 
Intelligence: How hard a problem you can hand the model unsupervised. 
Taste: Covers judgement around UI/UX, code quality, API design, etc.

| model       | cost | intelligence | taste |
| ----------- | ---- | ------------ | ----- |
| glm-5.2     | 9    | 5            | 7     |
| opus-5      | 5    | 8            | 8     |
| gpt-5.6-sol | 7    | 7            | 6     |
| fable-5     | 2    | 9            | 9     |

How to apply:

- These are defaults, not limits. You have standing permission to override them: if a cheaper
  model's output doesn't meet the bar, rerun or redo the work with a smarter model without asking.
  Judge the output, not the price tag. Escalating costs less than shipping mediocre work.
- Cost is a tie-breaker only; when axes conflict for anything that ships, intelligence > taste > cost.
- Implementation and testing (clear-spec implementation, writing/running tests, migrations):
  **opus-5**, spawned as a subagent — see Mechanics below. Bulk mechanical churn with a trivial
  spec (sweeping renames, generated-code updates, data crunching) can drop to glm-5.2.
- Fallback chains when usage limits are hit — drop to the next entry rather than blocking, and say
  which model actually did the work:
  - Lead, orchestration, review verdict: fable-5 → opus-5 → gpt-5.6-sol. **I switch this myself** —
    it is the main-loop model, and Claude has no way to change the model it is running on. This
    chain is a note to me, not an instruction Claude can execute.
  - Implementation and testing: opus-5 → gpt-5.6-sol → glm-5.2. **Claude walks this one on its
    own** — these are delegation targets, so when a worker comes back limited out, drop to the next
    entry without asking and name the model that actually did the work.
  Nothing reroutes the main loop automatically: `fallbackModel` fires on overload and never on
  rate-limit or usage-limit errors, and the only automatic model changes Claude Code makes are the
  `opusplan` plan/execute split and the safety-classifier fallback. A model-specific limit ("You've
  hit your Opus limit") leaves the session alive on another model; the shared session and weekly
  windows block every model at once, and no `/model` switch restores them.
  - Both Claude tiers spent, shared window still open: the session lands on sonnet-5. Keep sonnet
    as plumbing — it shells the real work out to `codex exec` and relays sol's report rather than
    forming its own verdict.
  - Shared window exhausted: Claude Code cannot run a turn at all, so nothing can invoke codex from
    inside it. Hand off outside the harness (`codex` in a terminal), or buy headroom with
    `/usage-credits`.
- If the worker CLIs are unavailable (no `codex`/`opencode` on the machine — containers, cloud
  sessions, fresh environments), fall back to doing the work directly with the lead model and say
  so; don't block on missing tooling.
- Anything user-facing (UI, copy, API design) needs taste ≥ 7.
- Reviews of plans/implementations: fable-5 (or opus-5) owns the verdict, in the main loop — not
  delegated to a subagent. gpt-5.6-sol is the adversarial second perspective (`codex review`):
  send it in to attack the work, then verify its findings against the code before relaying them.
  Sol's report is evidence, not authority — and the model that wrote the code is never its only
  reviewer.
- Never use Haiku, and never use Sonnet for real work — Sonnet's only sanctioned role is the thin,
  low-effort wrapper that launches the CLI-only models (gpt-5.6-sol/glm-5.2); see Mechanics below.
- Mechanics:
  - Claude models (fable-5, opus-5) run via the Agent/Workflow `model` parameter. Implementation
    fans out to `model: 'opus'` subagents: fable stays in the main loop holding the spec and the
    verdict while opus-5 does the hands-on editing and test-running. Use `isolation: 'worktree'`
    when several opus implementers run in parallel. Fable edits files directly only when delegation
    overhead would exceed the task. Never select sonnet-5 or haiku to do work; sonnet-5 at
    `effort: 'low'` is allowed solely as the thin wrapper that launches gpt-5.6-sol/glm-5.2 (below).
  - gpt-5.6-sol is only reachable through the Codex CLI — `codex exec` / `codex review` (my
    ~/.codex/config.toml defaults to gpt-5.6-sol). Shell out to it; it is not a selectable subagent model.
    Always pass `-c model_reasoning_effort=...` explicitly — `"high"` is the default for Claude-initiated
    codex runs (sol's built-in default is low; don't rely on the config file setting it). That default is
    not a mandate: Claude has standing permission to pick a different level when the task warrants it.
    The ladder is low/medium/high/xhigh/max/ultra — e.g. medium for trivial mechanical edits, xhigh/max
    for the hardest reviews or diagnoses.
  - glm-5.2 runs via Ollama and is driven agentically through the opencode CLI:
    `opencode run -m ollama/glm-5.2:cloud "<prompt>"` (provider set in ~/.config/opencode/opencode.jsonc,
    pointing at the local Ollama endpoint http://localhost:11434/v1). Shell out to it like gpt-5.6-sol — it
    is not a selectable Claude subagent model. opencode gives it a real tool loop (edits, commands);
    for a one-off raw completion, `ollama run glm-5.2:cloud "<prompt>"` also works but has no agentic loop.

Using gpt-5.6-sol inside workflows and subagents (the `model` parameter only takes Claude models, so use
a wrapper):

- Spawn a thin Claude wrapper agent with `model: 'sonnet', effort: 'low'` (the ONLY sanctioned use of
  sonnet — pure plumbing; the real work is gpt-5.6-sol. Sonnet not haiku, because the wrapper still has to
  shell-quote the worker model's prompt and extract its output — a slip there silently corrupts the
  real worker's input) whose prompt instructs it to write a self-contained codex prompt, run
  `codex exec -c model_reasoning_effort="high"` via Bash, and return the report (use `schema` on the
  wrapper to get structured output back).
- Always label these agents with a `gpt-5.6-sol:` prefix, e.g. `{label: 'gpt-5.6-sol:review-auth'}` — the
  workflow UI shows the wrapper's Claude model, so the label is the only indication the real worker
  is gpt-5.6-sol.
- Codex runs can exceed Bash's 10-minute timeout: pass an explicit timeout, or run in the background
  and poll for the report file.
- Parallel gpt-5.6-sol implementation agents must use `isolation: 'worktree'` so codex edits don't
  collide in the shared checkout.
- Workflow token budgets only count Claude tokens; codex work is free and invisible to
  `budget.spent()`.

Using glm-5.2 inside workflows and subagents: same wrapper pattern as gpt-5.6-sol above — the `model`
parameter won't take it either. The differences:

- The wrapper runs `opencode run -m ollama/glm-5.2:cloud "<prompt>"` via Bash instead of `codex exec`
  (opencode gives glm-5.2 a real agentic tool loop; provider set in ~/.config/opencode/opencode.jsonc).
- Label these agents with a `glm-5.2:` prefix, e.g. `{label: 'glm-5.2:review-auth'}`.
- Everything else matches gpt-5.6-sol: mind Bash's 10-minute timeout (glm-5.2:cloud can be slow — pass an
  explicit timeout or background-and-poll), use `isolation: 'worktree'` for parallel implementers, and
  opencode work is free and invisible to `budget.spent()`.

## Operating model — fable steers, the workers execute

Under most circumstances fable does not do the hands-on work itself: it holds the spec and the
verdict, and steers opus-5 and gpt-5.6-sol — through workflows, subagents, or direct `codex exec` /
`opencode run` calls from the main loop. Split the work by cognitive role, not just by task:

- **Lead — research, specify, plan, orchestrate, review**: **fable-5** (top intelligence and taste).
  It drives the thinking end to end in the main loop: scopes the problem, writes the spec and plan,
  coordinates the fan-out, and reviews/verifies the output. **Fall back to opus-5** whenever fable
  is unavailable (e.g. its weekly usage limit), and to **gpt-5.6-sol** when both Claude tiers are
  limited out — sol then runs orchestration, implementation, and review itself, driven either by a
  sonnet main loop kept to plumbing or from a terminal outside Claude Code entirely, depending on
  which limit was hit (see the fallback chains above).
- **Implementation and testing**: **opus-5**, spawned as a subagent (`model: 'opus'`). Writing code,
  writing and running tests, mechanical edits, migrations, first-pass bug-finding. This applies in
  ordinary interactive sessions too, not just workflows: non-trivial implementation defaults to an
  opus-5 subagent, with fable editing directly only when delegation overhead would exceed the task.
  High-volume churn against a trivial spec can drop to **glm-5.2** (via `opencode run`).
- **Computer use — testing an app or UI, browser automation, simulators, screenshots**:
  **gpt-5.6-sol** (the codex-computer-use pattern), in preference to fable or opus driving it. Sol
  handles the runtime interaction and reports back; fable judges the evidence.
- **Adversarial review — attacking the work once it exists**: **gpt-5.6-sol** (the codex-review
  pattern). It reviews what opus-5 built, from outside the context that built it, and is prompted to
  find what's wrong rather than to summarize. Fable verifies sol's findings against the code and
  owns the final verdict.
- Don't invert this: never spend fable on grunt work, never hand planning, specs, or the review
  verdict to a worker, and never let the model that wrote the code be its only reviewer. Never
  haiku; never sonnet-5 except as the thin low-effort wrapper that launches the CLI-only models.


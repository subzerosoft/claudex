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
| opus-4.8    | 5    | 6            | 8     |
| gpt-5.6-sol | 7    | 7            | 6     |
| fable-5     | 2    | 9            | 9     |

How to apply:

- These are defaults, not limits. You have standing permission to override them: if a cheaper
  model's output doesn't meet the bar, rerun or redo the work with a smarter model without asking.
  Judge the output, not the price tag. Escalating costs less than shipping mediocre work.
- Cost is a tie-breaker only; when axes conflict for anything that ships, intelligence > taste > cost.
- Implementation and testing (clear-spec implementation, writing/running tests, data analysis,
  migrations): gpt-5.6-sol and glm-5.2 — cheap, with large usage limits.
- If any usage limits are hit, select the next most suitable model.
- If the worker CLIs are unavailable (no `codex`/`opencode` on the machine — containers, cloud
  sessions, fresh environments), fall back to doing the work directly with the lead model and say
  so; don't block on missing tooling.
- Anything user-facing (UI, copy, API design) needs taste ≥ 7.
- Reviews of plans/implementations: fable-5 (or opus-4.8) owns the verdict, in the main loop — not
  delegated to a subagent. gpt-5.6-sol may add an extra independent perspective (`codex review`)
  that fable verifies before relaying.
- Never use Haiku, and never use Sonnet for real work — Sonnet's only sanctioned role is the thin,
  low-effort wrapper that launches the grunt models (gpt-5.6-sol/glm-5.2); see Mechanics below.
- Mechanics:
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
  - Claude models (opus-4.8, fable-5) run via the Agent/Workflow `model` parameter, but spawning
    them as subagents is the exception, not the rule: when fable fans work out to subagents or
    workflows, the workers default to gpt-5.6-sol or glm-5.2 (via the wrappers below). Never select
    sonnet-5 or haiku to do work; sonnet-5 at `effort: 'low'` is allowed solely as the thin wrapper
    that launches gpt-5.6-sol/glm-5.2 (below).

Using gpt-5.6-sol inside workflows and subagents (the `model` parameter only takes Claude models, so use
a wrapper):

- Spawn a thin Claude wrapper agent with `model: 'sonnet', effort: 'low'` (the ONLY sanctioned use of
  sonnet — pure plumbing; the real work is gpt-5.6-sol. Sonnet not haiku, because the wrapper still has to
  shell-quote the grunt model's prompt and extract its output — a slip there silently corrupts the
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

Under most circumstances fable does not do the hands-on work itself: it steers gpt-5.6-sol and
glm-5.2 — through workflows, subagents, or direct `codex exec` / `opencode run` calls from the main
loop. Split the work by cognitive role, not just by task:

- **Lead — research, specify, plan, orchestrate, review**: **fable-5** (top intelligence and taste).
  It drives the thinking end to end in the main loop: scopes the problem, writes the spec and plan,
  coordinates the fan-out, and reviews/verifies the output. It does not spawn fable/opus subagents
  to do the work — when it fans out, the workers are the implementers below. **Fall back to
  opus-4.8** whenever fable is unavailable (e.g. its weekly usage limit).
- **Implementation and testing — the grunt work**: **gpt-5.6-sol** (via `codex exec`) and **glm-5.2**
  (via `opencode run`). Writing code, writing and running tests, mechanical edits, migrations,
  bulk/data analysis, first-pass bug-finding — the high-volume labour goes to the cheap,
  high-headroom implementers. This applies in ordinary interactive sessions too, not just workflows:
  non-trivial implementation defaults to sol, with fable editing directly only when delegation
  overhead would exceed the task.
- **Computer use — testing an app or UI, browser automation, simulators, screenshots**:
  **gpt-5.6-sol** (the codex-computer-use pattern), in preference to fable driving it. Sol handles
  the runtime interaction and reports back; fable judges the evidence.
- Don't invert this: never spend the lead model (fable/opus) on grunt work, and never hand planning,
  specs, or review ownership to the implementers (an extra sol review perspective is fine — fable
  owns the verdict). Never haiku; never sonnet-5 except as the thin low-effort wrapper that launches
  the grunt models.


# Global instructions — my default way of working

Claude Code-specific doctrine, deployed to `~/.claude/CLAUDE.md` so it applies in every repo: the
default operating model — fable steers, worker models execute — and how to route work across
models in the main loop, in subagents (`Agent`/`Task`), and in workflows.

## Picking the right models for workflows and subagents

Rankings, higher = better.
Cost: Reflects what I actually pay to use the models.
Intelligence: How hard a problem you can hand the model unsupervised.
Taste: Covers judgement around UI/UX, code quality, API design, etc.

| model       | cost | intelligence | taste |
| ----------- | ---- | ------------ | ----- |
| glm-5.3     | 8    | 5            | 6     |
| opus        | 5    | 6            | 8     |
| gpt-5.6-sol | 7    | 7            | 6     |
| fable       | 3    | 8            | 9     |
| gpt-6-astra | 2    | 9            | 7     |

fable and opus are Claude Code model aliases and always resolve to the newest model in that tier
(as of 2026-09: claude-fable-5-1 and claude-opus-5) — the rows above rate those two. sonnet is the
third alias (claude-sonnet-5), deliberately unranked: plumbing only, see below. gpt-6-astra is the
literal codex model name and the only codex model this doctrine routes to; gpt-5.6-sol is its
predecessor, kept in the table for comparison and used only when I ask for it by name. glm-5.3 is
shorthand for opencode's `ollama/glm-5.3:cloud`.

How to apply:

- These are defaults, not limits. You have standing permission to override them: if a cheaper
  model's output doesn't meet the bar, rerun or redo the work with a smarter model without asking.
  Judge the output, not the price tag. Escalating costs less than shipping mediocre work.
- Cost is a tie-breaker only; when axes conflict for anything that ships, intelligence > taste > cost.
- Implementation and testing (clear-spec implementation, writing/running tests, migrations):
  **gpt-6-astra**, via `codex exec` (the codex-implementation skill) — see Mechanics below. Bulk
  mechanical churn with a trivial spec (sweeping renames, generated-code updates, data crunching)
  can drop to glm-5.3.
- Computer use (testing an app or UI, browser automation, simulators, screenshots):
  **gpt-6-astra**, via `codex exec` (the codex-computer-use skill). Astra is stronger at this than
  sol was, and it stays preferred over fable or opus driving the browser or simulator themselves.
- Fallback chains when usage limits are hit — drop to the next entry rather than blocking, and say
  which model actually did the work:
  - Lead, orchestration, review verdict: fable → opus → gpt-6-astra. **I switch this myself** —
    it is the main-loop model, and Claude has no way to change the model it is running on. This
    chain is a note to me, not an instruction Claude can execute.
  - Implementation and testing: gpt-6-astra → opus → glm-5.3. **Claude walks this one on its
    own** — these are delegation targets, so when a worker comes back limited out, drop to the next
    entry without asking and name the model that actually did the work.
  - Computer use: gpt-6-astra → opus (a subagent driving the browser or simulator itself). glm-5.3
    is not a computer-use option, so the chain ends there.
  Nothing reroutes the main loop automatically: `fallbackModel` fires on overload and never on
  rate-limit or usage-limit errors, and the only automatic model changes Claude Code makes are the
  `opusplan` plan/execute split and the safety-classifier fallback. A model-specific limit ("You've
  hit your Opus limit") leaves the session alive on another model; the shared session and weekly
  windows block every model at once, and no `/model` switch restores them.
  - fable and opus both spent, shared window still open: the session lands on sonnet. Keep sonnet
    as plumbing — it shells the real work out to `codex exec` and relays astra's report rather than
    forming its own verdict.
  - Shared window exhausted: Claude Code cannot run a turn at all, so nothing can invoke codex from
    inside it. Hand off outside the harness (`codex` in a terminal), or buy headroom with
    `/usage-credits`.
- If the worker CLIs are unavailable (no `codex`/`opencode` on the machine — containers, cloud
  sessions, fresh environments), fall back to the Claude side of each chain — opus subagents for
  implementation, the lead's own review in place of `codex review` — and say so; don't block on
  missing tooling.
- Anything user-facing (UI, copy, API design) needs taste ≥ 7.
- Reviews of plans/implementations: the Claude lead (fable, or opus when I have switched the main
  loop to it) owns the verdict, in the main loop — not delegated to a subagent. Who does the
  adversarial pass depends on who actually wrote the code — which model produced the edits, not
  which skill was invoked — because the model that wrote the code is never its only reviewer:
  - gpt-6-astra wrote it → the **Claude lead** reviews it: read the diff and the verification
    against the spec and attack it yourself. Do not send it through `codex review` — that is astra
    grading its own work.
  - anything else wrote it (opus, glm-5.3, or fable editing directly — including an opus fallback
    that ran because codex was limited out) → **gpt-6-astra** reviews it (`codex review`, the
    codex-review skill): send it in to attack the work, then verify its findings against the code
    before relaying them. Astra's report is evidence, not authority.
  - mixed authorship (astra started and a fallback finished, or the lead patched astra's diff
    afterwards) → partition by author: name the non-astra files or hunks as the `codex review`
    scope and review astra's own parts yourself. If they can't be separated, review the whole
    diff yourself and say so.
  Plans and specs come from the lead, so when one warrants an adversarial pass, astra is the reviewer.
- Never use Haiku, and never use Sonnet for real work — Sonnet's only sanctioned role is the thin,
  low-effort wrapper that launches the CLI-only models (gpt-6-astra/glm-5.3); see Mechanics below.
- Mechanics:
  - Claude models (fable, opus) run via the Agent/Workflow `model` parameter. fable stays in the
    main loop holding the spec and the verdict. opus is the Claude-side implementer — `model: 'opus'`
    subagents — reached when the implementation chain falls back from astra (codex limited out or
    not installed). Use `isolation: 'worktree'` when several implementers run in parallel. Fable
    edits files directly only when delegation overhead would exceed the task. Never select sonnet or
    haiku to do work; sonnet at `effort: 'low'` is allowed solely as the thin wrapper that launches
    gpt-6-astra/glm-5.3 (below).
  - gpt-6-astra is only reachable through the Codex CLI — `codex exec` / `codex review` (my
    ~/.codex/config.toml defaults to gpt-6-astra). Shell out to it; it is not a selectable subagent
    model. From the main loop, fable calls `codex exec` / `codex review` directly via Bash (the
    codex-implementation, codex-computer-use, and codex-review skills give the command shapes); the
    sonnet wrapper below is only for workflows and parallel fan-out. Always pass
    `-c model_reasoning_effort=...` explicitly — `"high"` is the default for Claude-initiated codex
    runs (don't rely on the CLI's built-in default or on my config.toml, which currently sets xhigh
    for my own interactive use). That default is not a mandate: Claude has standing permission to
    pick a different level when the task warrants it. The ladder is low/medium/high/xhigh/max/ultra
    — e.g. medium for trivial mechanical edits, xhigh/max for the hardest reviews or diagnoses.
  - glm-5.3 runs via Ollama and is driven agentically through the opencode CLI:
    `opencode run -m ollama/glm-5.3:cloud "<prompt>"` (provider set in ~/.config/opencode/opencode.jsonc,
    pointing at the local Ollama endpoint http://localhost:11434/v1). Shell out to it like gpt-6-astra — it
    is not a selectable Claude subagent model. opencode gives it a real tool loop (edits, commands);
    for a one-off raw completion, `ollama run glm-5.3:cloud "<prompt>"` also works but has no agentic loop
    (and is not on the permission allowlist, so it prompts).

Using gpt-6-astra inside workflows and subagents (the `model` parameter only takes Claude models, so
use a wrapper; from the main loop, call `codex exec` / `codex review` directly instead):

- Spawn a thin Claude wrapper agent with `model: 'sonnet', effort: 'low'` (the ONLY sanctioned use of
  sonnet — pure plumbing; the real work is gpt-6-astra. Sonnet not haiku, because the wrapper still has
  to shell-quote the worker model's prompt and extract its output — a slip there silently corrupts the
  real worker's input) whose prompt instructs it to write a self-contained codex prompt, run
  `codex exec -c model_reasoning_effort="high"` via Bash, and return the report (use `schema` on the
  wrapper to get structured output back). `effort`, `label`, and `schema` are Workflow `agent()` options;
  the Agent tool has none of them (only `model` and `isolation`), so an Agent-tool wrapper is
  `model: 'sonnet'` plus a prompt, inherits the session effort, and carries the `gpt-6-astra:` marker in
  its `description` instead of a label.
- In workflows, always label these agents with a `gpt-6-astra:` prefix, e.g.
  `{label: 'gpt-6-astra:review-auth'}` — the workflow UI shows the wrapper's Claude model, so the label
  is the only indication the real worker is gpt-6-astra.
- Codex runs can exceed Bash's 10-minute timeout: pass an explicit timeout, or run in the background
  and poll for the report file.
- Parallel gpt-6-astra implementation agents must use `isolation: 'worktree'` so codex edits don't
  collide in the shared checkout.
- Workflow token budgets only count Claude tokens; codex work is free and invisible to
  `budget.spent()`.

Using glm-5.3 inside workflows and subagents: same wrapper pattern as gpt-6-astra above — the `model`
parameter won't take it either. The differences:

- The wrapper runs `opencode run -m ollama/glm-5.3:cloud "<prompt>"` via Bash instead of `codex exec`
  (opencode gives glm-5.3 a real agentic tool loop; provider set in ~/.config/opencode/opencode.jsonc).
- Label these agents with a `glm-5.3:` prefix, e.g. `{label: 'glm-5.3:review-auth'}`.
- Everything else matches gpt-6-astra: mind Bash's 10-minute timeout (glm-5.3:cloud can be slow — pass an
  explicit timeout or background-and-poll), use `isolation: 'worktree'` for parallel implementers, and
  opencode work is free and invisible to `budget.spent()`.

## Operating model — fable steers, the workers execute

Under most circumstances fable does not do the hands-on work itself: it holds the spec and the
verdict, and steers gpt-6-astra and opus — through direct `codex exec` / `codex review` calls from
the main loop, subagents, or workflows. Split the work by cognitive role, not just by task:

- **Lead — research, specify, plan, orchestrate, review**: **fable** (top taste, and the model that
  holds the whole picture). It drives the thinking end to end in the main loop: scopes the problem,
  writes the spec and plan, coordinates the fan-out, and reviews/verifies the output. **Fall back to
  opus** whenever fable is unavailable (e.g. its weekly usage limit), and to **gpt-6-astra** when
  fable and opus are both limited out — astra then runs orchestration, implementation, and review
  itself (the one degraded mode where the no-self-review rule is knowingly suspended), driven either
  by a sonnet main loop kept to plumbing or from a terminal outside Claude Code entirely, depending
  on which limit was hit (see the fallback chains above).
- **Implementation and testing**: **gpt-6-astra**, via `codex exec` (the codex-implementation
  skill). Writing code, writing and running tests, mechanical edits, migrations, first-pass
  bug-finding. This applies in ordinary interactive sessions too, not just workflows: non-trivial
  implementation defaults to a codex run, with fable editing directly only when delegation overhead
  would exceed the task. **opus** (`model: 'opus'` subagent) is the fallback when codex is limited
  out or unavailable; high-volume churn against a trivial spec can drop to **glm-5.3** (via
  `opencode run`).
- **Computer use — testing an app or UI, browser automation, simulators, screenshots**:
  **gpt-6-astra** (the codex-computer-use pattern), in preference to fable or opus driving it. Astra
  handles the runtime interaction and reports back; fable judges the evidence.
- **Review — attacking the work once it exists**: the reviewer is whoever did *not* write it, judged
  by which model actually produced the edits. Astra-written work is reviewed by **fable** (or opus,
  when it is the lead) in the main loop, against the spec and the diff, with no `codex review` pass.
  Work written by anyone else (opus, glm-5.3, fable's own direct edits) gets **gpt-6-astra** as the
  adversarial reviewer (the codex-review pattern), prompted to find what's wrong rather than to
  summarize; mixed diffs are partitioned by author. The Claude lead verifies astra's findings against
  the code and owns the final verdict either way.
- Don't invert this: never spend fable on grunt work, never hand planning, specs, or the review
  verdict to a worker, never let the model that wrote the code be its only reviewer, and never send
  astra to review its own implementation. Never haiku; never sonnet except as the thin low-effort
  wrapper that launches the CLI-only models.

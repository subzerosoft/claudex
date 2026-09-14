# Global instructions — my default way of working

Claude Code-specific doctrine, deployed to `~/.claude/CLAUDE.md` so it applies in every repo: the
default operating model — fable steers, worker models execute — and how to route work across
models in the main loop, in subagents (`Agent`/`Task`), and in workflows.

## Picking the right models for workflows and subagents

Rankings, higher = better. Y = Yes, N = No.
Cost: Reflects what I actually pay to use the models.
Intelligence: How hard a problem you can hand the model unsupervised.
Taste: Covers judgement around UI/UX, code quality, API design, etc.
Private: Used for processing personal, private or potentially sensitive information. 
Multitask: Is capable of running multiple threads/agents/tasks simultaneously. Otherwise, wait for allocated task to finish before submitting another.

| model       | cost | intelligence | taste | private | multitask |
| ----------- | ---- | ------------ | ----- | ------- | --------- |
| nova        | 9    | 3            | 4     | Y       | N         |
| quentin     | 9    | 3            | 4     | Y       | N         |
| dappy       | 9    | 4            | 5     | Y       | N         |
| glm-5.3     | 8    | 5            | 6     | N       | Y         |
| opus        | 5    | 6            | 8     | N       | Y         |
| fable       | 3    | 8            | 9     | N       | Y         |
| gpt-6-astra | 2    | 9            | 7     | N       | Y         |

fable and opus are Claude Code model aliases and always resolve to the newest model in that tier
(as of 2026-09: claude-fable-5-1 and claude-opus-5) — the rows above rate those two. sonnet is the
third alias (claude-sonnet-5), deliberately unranked: plumbing only, see below. gpt-6-astra is the
literal codex model name; glm-5.3 is shorthand for opencode's `ollama/glm-5.3:cloud` — and despite
the local Ollama daemon in the path, `:cloud` means the inference runs on ollama.com, which is why
glm-5.3 is Private N.

nova, quentin and dappy are aliases for models hosted on my LAN, reached through opencode exactly
like glm-5.3. The alias is the routing name used in this doc; the opencode provider id is the machine
name (kept distinct because `nova` collides with a built-in registry provider and would inherit
phantom models):

| alias   | opencode model id                     | host                        | serving                            |
| ------- | ------------------------------------- | --------------------------- | ---------------------------------- |
| nova    | `spark1/qwen3.8-27b`                  | spark1 · 192.168.1.44:8000  | vLLM, 262k context, DFlash2 k=7    |
| quentin | `spark2/qwen3.8-27b`                  | spark2 · 192.168.1.113:8000 | vLLM, 262k context, DFlash2 k=7    |
| dappy   | `studio/Qwen/Qwen3.8-Flash-Next-Q8_0` | studio · 192.168.1.178:8080 | llama.cpp, 256k context (per slot) |

nova and quentin are the same model on identically configured twin machines — pick whichever is
idle (one job per host, see Multitask). dappy is the bigger
model: the private lane's implementer of choice, its reviewer, and its escalation ceiling. All three
are Private Y, which constrains what the *lead* may see, not just where inference runs — see the
private lane below.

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
  **gpt-6-astra**, via `codex exec` (the codex-computer-use skill), in preference to fable or opus
  driving the browser or simulator themselves.
- Private lane — anything personal, private or potentially sensitive: only Private Y models may
  touch the material (nova, quentin, dappy). Triggers: I say the task is private; the project's CLAUDE.md
  carries a `privacy: local-only` line; or Claude recognises mid-task that it is looking at personal
  data, credentials, health, financial or legal material — then stop reading, switch lanes, and say so.
  In the lane:
  - The lead (fable/opus) and any sonnet wrapper run on Anthropic's servers, so raw private material
    must never enter the Claude conversation: the lead does not open the private files, does not read
    the raw diff, and does not paste private content into the worker prompt. It writes the task in the
    abstract and gets back a sanitised report — what changed and why, test results, open questions —
    with no file contents, secrets or personal data quoted.
  - Mechanics that make that true: `opencode run`'s stdout echoes the worker's tool calls, including
    the contents of files it writes and diff previews, so raw stdout is never sanitised. Redirect it
    to a log file and never read it, not even a preview. Tell the worker to write its final report
    to a named file outside the repo; the lead reads only that file, through a regex scrubber for
    emails and phone numbers first (belt and braces — it cannot catch names, so the worker's
    discipline is the real boundary). Verify by names and counts only: `git status --short`, `ls`,
    `wc -l`, and the summary lines of the test run (`grep -E '^(Ran |OK|FAILED)'`), never file
    contents. Tested 2026-09-13: dappy's report was clean, but its raw stdout carried eight data
    rows from a file diff, and a 12-character peek at those lines was enough to leak names.
  - Implementation: dappy for anything needing judgement, nova/quentin for mechanical work. Escalation
    stops at dappy: the standing "rerun with a smarter model" permission does not apply, because every
    smarter model is Private N. If dappy can't do it, split the task smaller or ask me — never promote
    it out of the lane.
  - Review: local cross-review, keeping the no-self-review rule inside the lane — dappy reviews what
    nova/quentin wrote, nova or quentin reviews what dappy wrote, prompted to attack not summarise.
    The lead gets the reviewer's sanitised findings and still owns the verdict, on that evidence. If I
    want to see the diff myself, I review it; the lead never does.
  - Computer use: none of the local models are set up for it, so there is no private computer-use
    option — ask me rather than routing to astra or opus.
  - What this buys, honestly: the worker's context (files it reads, its reasoning, the inference)
    stays on the LAN; the task description and the sanitised report still pass through Anthropic. If
    even that is too much for a given project, don't open Claude Code on it — run opencode against
    dappy directly.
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
  - Private lane implementation: dappy → nova/quentin → me. Never a Private N model, whatever the
    limit situation is.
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
  - private-lane work (nova/quentin/dappy wrote it) → a *different* local model reviews it (see the
    private lane above); neither the lead nor astra sees the diff.
  Plans and specs come from the lead, so when one warrants an adversarial pass, astra is the reviewer.
- Never use Haiku, and never use Sonnet for real work — Sonnet's only sanctioned role is the thin,
  low-effort wrapper that launches the CLI-only models (gpt-6-astra/glm-5.3/nova/quentin/dappy); see
  Mechanics below.
- Mechanics:
  - Claude models (fable, opus) run via the Agent/Workflow `model` parameter. fable stays in the
    main loop holding the spec and the verdict. opus is the Claude-side implementer — `model: 'opus'`
    subagents — reached when the implementation chain falls back from astra (codex limited out or
    not installed). Use `isolation: 'worktree'` when several implementers run in parallel. Fable
    edits files directly only when delegation overhead would exceed the task. Never select sonnet or
    haiku to do work; sonnet at `effort: 'low'` is allowed solely as the thin wrapper that launches
    gpt-6-astra/glm-5.3/the local models (below).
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
    `opencode run --auto -m ollama/glm-5.3:cloud "<prompt>" < /dev/null` (provider set in
    ~/.config/opencode/opencode.jsonc, pointing at the local Ollama daemon http://localhost:11434/v1,
    which relays `:cloud` models to ollama.com). Shell out to it like gpt-6-astra — it is not a
    selectable Claude subagent model. opencode gives it a real tool loop (edits, commands); for a
    one-off raw completion, `ollama run glm-5.3:cloud "<prompt>"` also works but has no agentic loop
    (and is not on the permission allowlist, so it prompts).
  - nova, quentin and dappy use the same CLI with the model ids from the alias table:
    `opencode run --auto -m spark2/qwen3.8-27b "<prompt>" < /dev/null` (likewise `spark1/qwen3.8-27b`
    and `studio/Qwen/Qwen3.8-Flash-Next-Q8_0`). Providers, hosts and context limits live in
    ~/.config/opencode/opencode.jsonc, where `share` is disabled so opencode never uploads a session.
  - Two parts of every `opencode run` shape are load-bearing, for glm-5.3 and the local models alike:
    - `< /dev/null`: `opencode run` reads stdin to EOF whenever stdin is not a terminal, and the Bash
      tool hands it a socket that may never close, so without the redirect the run hangs *before it
      ever contacts the model* (idle process, idle server, nothing in opencode's log after `init`).
      This bit roughly every other run until it was found — never omit it.
    - `--auto`: auto-approves tool permissions; a headless run otherwise blocks forever on the first
      permission prompt.
    Cap every run with an explicit timeout or background-and-poll: local prompt processing is slow
    (dappy takes ~35 s to answer one word, because the 177B model chews through opencode's system
    prompt first; the sparks take 7–25 s). If a run hits the cap, kill it and retry once before
    concluding the host is down; `curl http://<host>/v1/models` tells you whether the server is up.
  - Multitask N (the local models): one delegated task per alias at a time — never queue a second
    prompt on a host until the first returns, to avoid overloading the box. Parallelism is across
    hosts only (nova, quentin and dappy can each hold one job at once); in workflows use
    `pipeline`/sequential steps per alias, and `isolation: 'worktree'` when two hosts edit the same
    repo. A server's own slot count is not a licence to fan out: dappy runs two llama.cpp slots, but
    those exist so a single `opencode run` can stream its title and build turns at once — still one
    delegated task on the host, never two.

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

Using glm-5.3, nova, quentin or dappy inside workflows and subagents: same wrapper pattern as
gpt-6-astra above — the `model` parameter won't take them either. The differences:

- The wrapper runs `opencode run --auto -m <model id> "<prompt>" < /dev/null` via Bash instead of
  `codex exec` (opencode gives the worker a real agentic tool loop; providers set in
  ~/.config/opencode/opencode.jsonc; the `< /dev/null` and `--auto` rules above apply verbatim).
- Label these agents with the alias as prefix, e.g. `{label: 'glm-5.3:review-auth'}` or
  `{label: 'dappy:implement-export'}`.
- In the private lane the wrapper is Anthropic-hosted like the lead, so it gets the abstract task and
  returns the sanitised report — it never reads the private files or the diff itself, and it relays
  the worker's report *file*, never the raw `opencode run` stdout (same rule as the lead above).
- Local models are Multitask N: never fan out two agents onto the same alias; `parallel()` only across
  different hosts.
- Everything else matches gpt-6-astra: mind Bash's 10-minute timeout (glm-5.3:cloud and the local
  hosts can be slow — pass an explicit timeout or background-and-poll), use `isolation: 'worktree'`
  for parallel implementers, and opencode work is free and invisible to `budget.spent()`.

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
- **Private lane — personal, private or potentially sensitive material**: only nova, quentin and
  dappy touch it (implementation on dappy, mechanical work on the sparks, cross-review between them).
  The lead still specifies, orchestrates and owns the verdict, but on sanitised reports only: it never
  opens the private files, reads the raw diff, or quotes private content into a prompt, and it never
  escalates the work to a Private N model. The full rules are under "Private lane" above.
- **Review — attacking the work once it exists**: the reviewer is whoever did *not* write it, judged
  by which model actually produced the edits. Astra-written work is reviewed by **fable** (or opus,
  when it is the lead) in the main loop, against the spec and the diff, with no `codex review` pass.
  Work written by anyone else (opus, glm-5.3, fable's own direct edits) gets **gpt-6-astra** as the
  adversarial reviewer (the codex-review pattern), prompted to find what's wrong rather than to
  summarize; mixed diffs are partitioned by author. The Claude lead verifies astra's findings against
  the code and owns the final verdict either way.
- Don't invert this: never spend fable on grunt work, never hand planning, specs, or the review
  verdict to a worker, never let the model that wrote the code be its only reviewer, and never send
  astra to review its own implementation. Never move private-lane work to a Private N model, and never
  let the lead read its raw diff. Never haiku; never sonnet except as the thin low-effort wrapper that
  launches the CLI-only models.

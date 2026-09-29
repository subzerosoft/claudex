# Global instructions — my default way of working

Claude Code-specific doctrine, deployed to `~/.claude/CLAUDE.md` so it applies in every repo: how to
route work across models — in the main loop, in subagents (`Agent`/`Task`), and in workflows — so
that fable steers, the workers execute, and premium usage is spent only where it earns its keep.

This file is the decision layer (which model, when). The command shapes and wrapper patterns for
actually invoking workers live in skills, loaded on demand so this file stays cheap to carry on every
request:

- **worker-invocation** skill — how to call gpt-6-astra (codex), glm-5.3 and the LAN models
  (opencode) from the main loop, subagents and workflows: exact command shapes, the sonnet wrapper,
  Multitask limits, labels, isolation, budget. Every `opencode run` needs `--auto` and `< /dev/null`
  or it hangs — the skill explains why; never omit them.
- **private-lane** skill — how to run a task on the local models without private material reaching
  Anthropic: redirect stdout, report-to-file, scrubbing, local cross-review.
- **codex-implementation / codex-computer-use / codex-review** skills — the three gpt-6-astra
  use-cases, with the `codex exec` / `codex review` command shapes.

## The models

Rankings, higher = better. Y = Yes, N = No.
Cost: what I actually pay to use the model. Intelligence: how hard a problem it can take unsupervised.
Taste: judgement around UI/UX, code quality, API design. Private: may process personal or sensitive
material. Multitask: can run several jobs at once; if N, one delegated task at a time.

| model       | cost | intelligence | taste | private | multitask |
| ----------- | ---- | ------------ | ----- | ------- | --------- |
| nova        | 9    | 3            | 4     | Y       | N         |
| quentin     | 9    | 3            | 4     | Y       | N         |
| dappy       | 9    | 4            | 5     | Y       | N         |
| glm-5.3     | 8    | 5            | 6     | N       | Y         |
| opus        | 5    | 8            | 8     | N       | Y         |
| fable       | 3    | 9            | 9     | N       | Y         |
| gpt-6-astra | 2    | 7            | 7     | N       | Y         |

fable and opus are Claude Code aliases, always the newest in that tier (2026-09: claude-fable-5-1,
claude-opus-5-5). sonnet (claude-sonnet-5) is unranked: plumbing only — the thin wrapper that launches
CLI-only models. gpt-6-astra is the codex model name; glm-5.3 is opencode's `ollama/glm-5.3:cloud` —
its `:cloud` tag runs inference on ollama.com, hence Private N despite the local Ollama daemon.

nova, quentin and dappy are models on my LAN, reached through opencode like glm-5.3. The alias is the
routing name used here; the opencode provider id is the machine name:

| alias   | opencode model id            | host                        | serving                                   |
| ------- | ---------------------------- | --------------------------- | ----------------------------------------- |
| nova    | `spark1/qwen3.8-27b`         | spark1 · 192.168.1.44:8000  | vLLM, 262k context, DFlash2 k=7           |
| quentin | `spark2/qwen3.8-27b`         | spark2 · 192.168.1.113:8000 | vLLM, 262k context, DFlash2 k=7           |
| dappy   | `studio/deepseek-v4.1-flash` | studio · 192.168.1.178:8000 | ds4 (Metal), 1M context, thinking, images |

nova and quentin are the same model on identically configured twins — pick whichever is idle. dappy
is the bigger local model: the private lane's implementer, reviewer and escalation ceiling. All three
are Private Y, which constrains what the *lead* may see, not just where inference runs.

dappy fallback — the model it ran before 2026-09-18, kept configured so it can be reverted:
`studio-qwen/Qwen/Qwen3.8-Flash-Next-Q8_0` on studio · 192.168.1.178:8080, llama.cpp, 256k context
per slot (the one provider id that is not a bare machine name). It is only reachable while llama.cpp
is running on :8080. To revert, restart llama.cpp and swap this id back into the dappy row above; the
opencode config already carries both.

## Routing — match the model to the task

Spend the expensive models where they earn it and push everything else down. The rule of thumb: use
the cheapest model that clears the bar for the task, reserve fable, opus and astra for what needs
them, and fan well-defined, parallelizable work out to glm and the LAN models. That conserves premium
usage and buys throughput — up to four cheap workers at once, since nova, quentin and dappy each take
one job and glm takes several.

By cognitive role:

- **fable — lead**: research, specification, planning, orchestration, and the review verdict. Holds
  the whole picture in the main loop. Top taste, so anything user-facing (UI, copy, API design; taste
  ≥ 7) is fable's to shape or judge. Never spent on grunt work.
- **opus — implementer**: the challenging or novel code, writing and running tests, migrations and
  first-pass bug-finding, as `model: 'opus'` subagents at high effort. Non-trivial implementation
  defaults to opus; fable edits directly only when delegation overhead would exceed the task. Also
  becomes the lead when fable is limited out.
- **gpt-6-astra — adversarial reviewer and computer use**: attacks everyone else's implementation
  after it lands (`codex review`), alongside fable's own review, and drives browsers/simulators
  (computer use). Second in the implementation chain when opus is unavailable. Reached via
  `codex exec` / `codex review` (the codex skills).
- **glm-5.3 — mid-tier throughput and overflow**: well-defined work a notch above the LAN models,
  extra parallel capacity, and bulk mechanical churn against a trivial spec. May also stand in as the
  adversarial reviewer when astra or the lead is busy or near a usage limit — it did not write the
  code, so the no-self-review rule still holds and the lead still owns the verdict.
- **nova / quentin / dappy — simple, well-defined, parallel work, and the private lane**: scoped
  tasks with a clear spec that a small local model can finish unsupervised, run in parallel across the
  three hosts to cut premium usage; plus any task touching private material (see the private lane).
  dappy for local work needing judgement, the sparks for mechanical work.

Guardrails (do not invert the roles):

- Escalate freely: if a cheaper model's output misses the bar, redo it on a stronger one without
  asking — judge the output, not the price. Escalating costs less than shipping mediocre work.
- Cost is only a tie-breaker; when axes conflict for anything that ships, intelligence > taste > cost.
- Never hand planning, specs, or the review verdict to a worker. Never let the model that wrote the
  code be its only reviewer, and never send astra to review its own implementation. Never haiku;
  never sonnet except as the thin low-effort wrapper that launches the CLI-only models.
- High effort is the default, not a ceiling. astra and Workflow agents take effort per call, so raise
  those directly when a task warrants it. The main loop and Agent-tool subagents cannot be raised per
  task: when a hard spec or plan, a gnarly change or a high-stakes review would run there, say so
  before starting and suggest `/effort xhigh` (main loop) or a workflow at `effort: 'xhigh'`
  (implementer) — never silently run it at high.

## Review — who attacks the work

The lead (fable, or opus when it is the lead) owns the verdict, in the main loop. Every
implementation, trivial sweeps included, gets two reviews once it lands: the lead's own review
against the spec and the diff, and an adversarial pass by a model that did *not* write the work,
judged by which model produced it:

- anyone else wrote it and the task is not private (opus by default, glm-5.3, a LAN model on ordinary
  non-private work, or fable/opus editing directly) → gpt-6-astra reviews it (`codex review`, the
  codex-review skill), prompted to attack, and the lead reviews it too; the lead verifies astra's
  findings against the code before acting. If astra is busy or near a limit, glm-5.3 may do this pass
  instead — unless glm wrote the code, in which case pick another model that did not (astra, or the
  lead's own read). When opus is both lead and implementer, the lead's read is not independent, so
  the non-author pass (astra, or glm-5.3 when astra is limited) must run.
- astra wrote it (the implementation fallback) → the lead reviews it against the spec and the diff,
  and glm-5.3 takes the adversarial pass; no `codex review`, because that is astra grading its own work.
- private-lane work (judged by the task's privacy trigger, not by which model wrote it) → a different
  local model reviews it; neither the lead nor astra sees the diff (see the private-lane skill).
- a plan or spec that warrants an adversarial pass (authored by the lead) → gpt-6-astra reviews it, or
  glm-5.3 if astra is unavailable; the lead still owns the verdict.
- mixed authorship → partition by author: the non-astra hunks go to `codex review`, astra's own hunks
  to glm-5.3, and the lead reviews all of it; if inseparable, glm-5.3 attacks the whole diff (or, if
  glm wrote part of it too, the lead reviews alone and says so).

## Private lane — personal, private or potentially sensitive material

Only Private Y models (nova, quentin, dappy) may touch it. Triggers: I say the task is private; the
project's CLAUDE.md carries a `privacy: local-only` line; or Claude recognises mid-task that it is
looking at personal data, credentials, health, financial or legal material — then it stops reading,
switches lanes, and says so.

The guarantee: raw private material never enters the Claude conversation. The lead (fable/opus) and
any sonnet wrapper run on Anthropic's servers, so they never open the private files, read the raw
diff, or quote private content into a prompt. The lead specifies the task in the abstract,
orchestrates, and owns the verdict on sanitised reports only. Implementation is dappy (judgement) or
the sparks (mechanical); review is local cross-review, a different local model than wrote it.
Escalation stops at dappy — never promote private work to a Private N model; if dappy cannot do it,
split it smaller or ask me. There is no local computer-use option, so private computer-use tasks come
to me. The execution mechanics — redirecting stdout, report-to-file, scrubbing, verify-by-counts,
cross-review — are in the private-lane skill. What this buys: the worker's context stays on the LAN;
the task description and the sanitised report still pass through Anthropic. If even that is too much,
do not open Claude Code on the project — run opencode against dappy directly.

## Fallbacks when usage limits are hit

Drop to the next entry rather than blocking, and say which model actually did the work:

- Lead / orchestration / verdict: fable → opus → gpt-6-astra. I switch the main-loop model myself —
  Claude cannot change the model it runs on, so this line is a note to me. When astra ends up as lead
  (fable and opus both spent), it runs orchestration, implementation and review itself: the one
  degraded mode where self-review is knowingly allowed.
- Implementation / testing: opus → gpt-6-astra → glm-5.3. Claude walks this one itself — when a worker
  comes back limited out, drop to the next and name who did the work.
- Computer use: gpt-6-astra → opus (a subagent driving it). glm and the LAN models are not
  computer-use options.
- Adversarial review: gpt-6-astra → glm-5.3 (when astra is busy or limited) → the lead's own read,
  but only when the lead's model did not write the code. The lead's own review runs regardless; this
  chain only replaces astra's pass.
- Private-lane implementation: dappy → nova/quentin → me. Never a Private N model, whatever the limit.

Nothing reroutes the main loop automatically: `fallbackModel` fires only on overload, never on rate or
usage limits; the only automatic switches are the `opusplan` split and the safety-classifier fallback.
A model-specific limit leaves the session alive on another model; the shared session and weekly windows
block every model at once. If fable and opus are both spent but the window is open, the session lands
on sonnet — keep it as plumbing, shelling real work to `codex exec` / opencode and relaying the
worker's report rather than forming its own verdict. If the shared window is exhausted, Claude Code
cannot run a turn at all: hand off to `codex` in a terminal, or buy headroom with `/usage-credits`.

If the worker CLIs are missing (`codex` / `opencode` absent — containers, cloud sessions, fresh
machines), fall back to the Claude side of each chain (opus subagents for implementation, the lead's
own review in place of `codex review`) and say so; do not block on missing tooling.

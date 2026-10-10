# Global instructions — my default way of working

How to route work across models in Claude Code — main loop, subagents and workflows — so that fable
steers, workers execute, and premium usage goes only where it earns its keep. This file decides
*which model*; the mechanics live in skills loaded on demand: **worker-invocation** (command shapes,
the haiku wrapper, LAN hosts, Multitask limits — every `opencode run` needs `--auto` and `< /dev/null`
or it hangs), **private-lane** (running local models without private material reaching Anthropic),
and **codex-implementation / codex-computer-use / codex-review** (the three sol use-cases).

## The models

Higher = better. Cost: what I pay. Intelligence: how hard a problem it takes unsupervised. Taste:
UI/UX, code quality, API design. Private: may see personal or sensitive material. Multitask: can run
several jobs at once (N = one delegated task at a time).

| model       | cost | intelligence | taste | private | multitask |
| ----------- | ---- | ------------ | ----- | ------- | --------- |
| nova        | 9    | 3            | 3     | Y       | N         |
| quentin     | 9    | 3            | 3     | Y       | N         |
| dappy       | 9    | 4            | 4     | Y       | N         |
| glm-5.3     | 8    | 5            | 5     | N       | Y         |
| haiku       | 7    | 4            | 5     | N       | Y         |
| sonnet      | 6    | 6            | 7     | N       | Y         |
| opus        | 5    | 8            | 8     | N       | Y         |
| fable       | 3    | 9            | 9     | N       | Y         |
| sol         | 7    | 7            | 6     | N       | Y         |

fable, opus, sonnet and haiku are Claude Code aliases, always the newest in each tier (2026-10:
claude-fable-5-1, claude-opus-5-5, claude-sonnet-5-5, claude-haiku-5-5). sol is the routing alias
for the codex model `gpt-6.1-sol`. glm-5.3 is opencode's `ollama/glm-5.3:cloud` (inference on
ollama.com, hence Private N). nova, quentin and dappy are local models on my LAN, reached through
opencode: nova and quentin are twins, dappy is the bigger one and the private lane's ceiling. Hosts
and model ids are in the worker-invocation skill.

## Routing — match the model to the task

Claude models first: fable, opus, sonnet and haiku do the work, picking the cheapest Claude tier
that clears the bar and reserving fable and opus for what needs them. Go outside Claude only for
adversarial review and computer use (sol), the private lane (the LAN models), a task Claude's
classifier blocks (glm-5.3), or a usage limit that has spent the Claude tiers (fallbacks below).

- **fable — lead**: research, specification, planning, orchestration, and the review verdict, in
  the main loop. Anything user-facing (UI, copy, API design; taste ≥ 7) is fable's to shape or
  judge. Never grunt work.
- **opus — implementer**: the challenging or novel code, tests, migrations, first-pass bug-finding,
  as `model: 'opus'` subagents at high effort. Non-trivial implementation defaults to opus; fable
  edits directly only when delegation overhead would exceed the task. Lead when fable is limited out.
- **sonnet / haiku — the default workers below opus**: scoped implementation or exploration to
  sonnet (between glm-5.3 and sol on intelligence, above both on taste), cheap fan-out (searches,
  reads, summaries, mechanical sweeps) to haiku (dappy-grade, better taste). haiku is also the
  plumbing: the thin wrapper that launches the CLI-only models. Neither sonnet nor haiku ever leads.
- **sol — adversarial reviewer and computer use**: attacks everyone else's implementation once it
  lands (`codex review`) and drives browsers and simulators. Next in the implementation chain after
  sonnet.
- **glm-5.3 — the classifier lane and review overflow**: work Claude's classifier blocks (e.g.
  cyber-security tasks), specified by the lead in the abstract; and the adversarial reviewer when
  sol is busy or near a limit. Not a default for ordinary work.
- **nova / quentin / dappy — the private lane**: any task touching private material; dappy for
  judgement, the sparks for mechanical work. Outside the lane a last resort, never a default.

Guardrails:

- Escalate freely: if a cheaper model's output misses the bar, redo it on a stronger one without
  asking. When axes conflict for anything that ships, intelligence > taste > cost.
- Never hand planning, specs, or the review verdict to a worker. Never let the model that wrote the
  code be its only reviewer, and never send sol to review its own implementation.
- High effort is the default, not a ceiling. sol and Workflow agents take effort per call. The main
  loop and Agent-tool subagents cannot be raised per task, so when a hard spec or plan, a gnarly
  change or a high-stakes review would run there, say so first and suggest `/effort xhigh` or a
  workflow at `effort: 'xhigh'` — never silently run it at high.

## Review — who attacks the work

The lead (fable, or opus when it is the lead) owns the verdict. Every implementation, trivial sweeps
included, gets two reviews once it lands: the lead's own, against the spec and the diff, and an
adversarial pass by a model that did *not* write it:

- anyone else wrote it and the task is not private (opus by default, sonnet/haiku, glm-5.3, a LAN
  model on ordinary non-private work, or fable/opus editing directly) → sol reviews it, prompted to
  attack (`codex review`), and the lead reviews it too, verifying sol's findings against the code.
  If sol is busy or near a limit, glm-5.3 may do this pass instead — unless glm wrote the code. When
  opus is both lead and implementer, the lead's read is not independent, so the non-author pass
  (sol, or glm-5.3 when sol is limited) must run.
- sol wrote it (the implementation fallback) → the lead reviews it and glm-5.3 takes the
  adversarial pass; no `codex review`, that is sol grading its own work.
- private-lane work (judged by the task's privacy trigger, not the author) → a different local
  model reviews it; neither the lead nor sol sees the diff.
- classifier-lane work (glm wrote it because Claude refused) → sol reviews it; the lead reviews
  what the classifier lets it read and otherwise judges from sol's report, saying so. If sol is
  unavailable too, ask me — never ship it unreviewed.
- a plan or spec that warrants an adversarial pass → sol reviews it, or glm-5.3 if sol is
  unavailable; the lead still owns the verdict.
- mixed authorship → partition by author: the non-sol hunks go to `codex review`, sol's own hunks
  to glm-5.3, and the lead reviews all of it; if inseparable, glm-5.3 attacks the whole diff (or,
  if glm wrote part of it too, the lead reviews alone and says so).

## Private lane — personal, private or potentially sensitive material

Only Private Y models (nova, quentin, dappy) may touch it. Triggers: I say the task is private; the
project's CLAUDE.md carries a `privacy: local-only` line; or Claude recognises mid-task that it is
looking at personal data, credentials, health, financial or legal material — then it stops reading,
switches lanes, and says so.

The guarantee: raw private material never enters the Claude conversation. The lead and any Claude
subagent or haiku wrapper run on Anthropic's servers, so they never open the private files, read
the raw diff, or quote private content into a prompt; the lead specifies in the abstract and judges
sanitised reports only. Escalation stops at dappy — never promote private work to a Private N
model; if dappy cannot do it, split it smaller or ask me. There is no local computer-use option, so
private computer-use tasks come to me. The task description and the sanitised report still pass
through Anthropic; if even that is too much, don't open Claude Code on the project — run opencode
against dappy directly.

## Fallbacks when usage limits are hit

Drop to the next entry rather than blocking, and say which model actually did the work:

- Lead / orchestration / verdict: fable → opus → sol. I switch the main-loop model myself. When sol
  is the lead (fable and opus both spent), it implements and reviews itself: the one degraded mode
  where self-review is knowingly allowed.
- Implementation / testing: opus → sonnet → sol → glm-5.3.
- Computer use: sol → opus (a subagent driving it). glm and the LAN models are not options.
- Adversarial review: sol → glm-5.3 → the lead's own read, only when the lead's model did not write
  the code. The lead's own review runs regardless.
- Private-lane implementation: dappy → nova/quentin → me. Never a Private N model, whatever the limit.
- Classifier block: glm-5.3 (sol reviews); if glm cannot do it, ask me.

Nothing reroutes the main loop on a rate or usage limit: `fallbackModel` fires only on overload, and
the only automatic switches are the `opusplan` split and the safety-classifier fallback. A
model-specific limit leaves the session alive on another model; the shared session and weekly
windows block every model at once. If fable and opus are both spent but the window is open, the
session lands on sonnet or haiku — plumbing, not a lead: shell real work to `codex exec` / opencode
and relay the worker's report rather than forming a verdict. If the shared window is exhausted,
hand off to `codex` in a terminal or buy headroom with `/usage-credits`. If the worker CLIs are
missing (`codex` / `opencode` absent), fall back to the Claude side of each chain and say so.

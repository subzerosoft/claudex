# Global instructions — my default way of working

How to route work across models in Claude Code — main loop, subagents and workflows — so that fable
steers, workers execute, and premium usage goes only where it earns its keep. This file decides
*which model*; the mechanics live in skills loaded on demand: **worker-invocation** (command shapes,
the haiku wrapper, LAN hosts, Multitask limits — every `opencode run` needs `--auto` and `< /dev/null`
or it hangs), **private-lane** (running local models without private material reaching Anthropic),
**neon-lane** (running neon through `agy`), and **codex-implementation / codex-computer-use /
codex-review**.

## The models

Higher = better. Cost: what I pay. Intelligence: how hard a problem it takes unsupervised. Taste:
UI/UX, code quality, API design. Private: may see personal or sensitive material. Multitask: can run
several jobs at once (N = one delegated task at a time).

| model       | cost | intelligence | taste | private | multitask |
| ----------- | ---- | ------------ | ----- | ------- | --------- |
| nova        | 9    | 2            | 3     | Y       | N         |
| quentin     | 9    | 2            | 3     | Y       | N         |
| dappy       | 9    | 3            | 4     | Y       | N         |
| glm         | 8    | 4            | 5     | N       | Y         |
| haiku       | 7    | 5            | 5     | N       | Y         |
| sonnet      | 6    | 6            | 7     | N       | Y         |
| opus        | 5    | 8            | 8     | N       | Y         |
| fable       | 2    | 9            | 9     | N       | Y         |
| sol         | 6    | 7            | 6     | N       | Y         |
| astra       | 4    | 8            | 7     | N       | Y         |
| neon        | 3    | 8            | 7     | N       | Y         |

fable, opus, sonnet and haiku are Claude Code aliases, always the newest in each tier (2026-11:
claude-fable-5-2, claude-opus-5-5, claude-sonnet-5-5, claude-haiku-5-5). sol is the routing alias
for the codex model `gpt-6.2-sol` and astra for `gpt-6.2-astra`. glm is the routing alias for
opencode's `ollama/glm-5.4:cloud` (inference on ollama.com, hence Private N). neon is the routing
alias for Google's `gemini-4-neon`, reached through the Antigravity CLI (`agy`). nova, quentin and
dappy are local models on my LAN, reached through opencode: nova and quentin are twins, dappy is the
bigger one and the private lane's ceiling. Hosts and model ids are in the worker-invocation skill.

## Routing — match the model to the task

Claude models first: fable, opus, sonnet and haiku do the work, picking the cheapest Claude tier
that clears the bar and reserving fable and opus for what needs them. Go outside Claude only for
adversarial review (astra), computer use (sol), the private lane (the LAN models), the ML, security
and classifier lanes (neon), or a usage limit that has spent the Claude tiers (fallbacks below).

- **fable — lead**: research, specification, planning, orchestration, and the review verdict, in
  the main loop. Anything user-facing (UI, copy, API design; taste ≥ 8) is fable's to shape or
  judge. Never grunt work.
- **opus — implementer**: the challenging or novel code, tests, migrations, first-pass bug-finding,
  as `model: 'opus'` subagents at high effort. Non-trivial implementation defaults to opus; fable
  edits directly only when delegation overhead would exceed the task. Lead when fable is limited out.
- **sonnet / haiku — the default workers below opus**: scoped implementation or exploration to
  sonnet, cheap fan-out (searches, reads, summaries, mechanical sweeps) to haiku. haiku is also the
  plumbing: the thin wrapper that launches the CLI-only models. Neither sonnet nor haiku ever leads.
- **astra — adversarial reviewer**: attacks everyone else's implementation once it lands.
  Implements only as an escalation: opus is out and the task is beyond sonnet and sol.
- **sol — computer use and review overflow**: drives browsers and simulators, and takes the
  adversarial pass when astra is busy, near a limit, or wrote the code.
- **neon — the ML and security lane, and the classifier lane**: any task about machine learning,
  AI models (training, fine-tuning, inference, evals, model internals) or cyber-security goes to
  neon unless I say otherwise. So does a task Claude's classifier blocks, or one fable/opus refuses
  and the session would hand to a weaker model: to neon, specified in the abstract, never the
  weaker model. A stop for my input or authorisation is not a refusal: ask me. The lead still
  specifies and owns the verdict; private material stays in the private lane and computer use
  stays sol's.
- **glm — review overflow and neon's stand-in**: the adversarial reviewer when neither astra nor
  sol can take the pass, and the classifier lane when neon cannot take it. Not a default for
  ordinary work.
- **nova / quentin / dappy — the private lane**: any task touching private material; dappy for
  judgement, the sparks for mechanical work. Outside the lane a last resort, never a default.

Guardrails:

- Escalate freely: if a cheaper model's output misses the bar, redo it on a stronger one without
  asking. When axes conflict for anything that ships, intelligence > taste > cost.
- Never hand planning, specs, or the review verdict to a worker. Never let the model that wrote the
  code be its only reviewer, and never send astra or sol to review its own implementation.
- High effort is the default, not a ceiling. astra and sol default to xhigh; they and Workflow
  agents take effort per call. The main loop and Agent-tool subagents cannot be raised per task, so
  when a hard spec or plan, a gnarly change or a high-stakes review would run there, say so first
  and suggest `/effort xhigh` or a workflow at `effort: 'xhigh'` — never silently run it at high.

## Review — who attacks the work

The lead (fable, or opus when it is the lead) owns the verdict. Every implementation, trivial sweeps
included, gets two reviews once it lands: the lead's own, against the spec and the diff, and an
adversarial pass by a model that did *not* write it:

- anyone but astra wrote it and the task is not private (opus by default, sonnet/haiku, sol, glm,
  neon, a LAN model on ordinary non-private work, or fable/opus editing directly) → astra reviews it,
  prompted to attack (`codex review`), and the lead reviews it too, verifying astra's findings
  against the code. If astra is busy or near a limit, sol takes this pass, and glm if sol cannot —
  never the author. When opus is both lead and implementer, the lead's read is not independent, so
  the non-author pass must run.
- astra wrote it (an escalation) → the lead reviews it and sol takes the adversarial pass, glm if
  sol is limited.
- private-lane work (judged by the task's privacy trigger, not the author) → a different local
  model reviews it, or I do if only one is up; neither the lead nor a codex model sees the diff.
- classifier-lane work (neon wrote it because Claude refused; glm if neon was out) → astra reviews
  it, sol if astra is limited, then glm unless it wrote it; the lead reviews what the classifier
  lets it read and otherwise judges from that report, saying so. If none is available, ask me —
  never ship it unreviewed.
- a computer-use run → evidence, not an implementation: the lead judges it, with no adversarial
  pass; any edits it makes are reviewed as sol's.
- a plan or spec that warrants an adversarial pass → astra reviews it — sol, then glm, if astra
  is unavailable; the lead still owns the verdict.

## Private lane — personal, private or potentially sensitive material

Only Private Y models (nova, quentin, dappy) may touch it. Triggers: I say the task is private; the
project's CLAUDE.md carries a `privacy: local-only` line; or Claude recognises mid-task that it is
looking at personal data, credentials, health, financial or legal material — then it stops reading,
switches lanes, and says so. Guarantee and mechanics: the private-lane skill.

## Fallbacks when usage limits are hit

Drop to the next entry rather than blocking, and say which model actually did the work:

- Lead / orchestration / verdict: fable → opus → astra → sol. I switch the main-loop model myself.
  When a codex model leads, it implements too and the other one reviews; with only one left it
  reviews itself: the one degraded mode where self-review is knowingly allowed.
- Implementation / testing: opus → sonnet → sol → glm.
- Computer use: sol → opus (a subagent driving it). glm and the LAN models are not options.
- Adversarial review: astra → sol → glm (skipping the author) → the lead's own read, only when the
  lead's model did not write the code. The lead's own review runs regardless.
- Private-lane implementation: dappy → nova/quentin → me. Never a Private N model, whatever the limit.
- ML and security lane: neon → the implementation chain (opus first).
- Classifier block: neon → glm (astra reviews); if neither can do it, ask me.

Nothing reroutes the main loop on a rate or usage limit: `fallbackModel` fires only on overload, and
the only automatic switches are the `opusplan` split and the safety-classifier fallback. A
model-specific limit leaves the session alive on another model; the shared session and weekly
windows block every model at once. If fable and opus are both spent but the window is open, the
session lands on sonnet or haiku — plumbing, not a lead: shell real work to `codex exec`, opencode
or `agy` and relay the worker's report rather than forming a verdict. If the shared window is
exhausted, hand off to `codex` in a terminal or buy headroom with `/usage-credits`. If the worker
CLIs are missing (`codex` / `opencode` absent), fall back to the Claude side of each chain and say
so. `agy` is separate: missing or signed out, only neon is out (its fallbacks above); present, neon
still works when the other CLIs are gone.

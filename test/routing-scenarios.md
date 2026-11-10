# Routing scenarios — expected model for each situation

The source of truth for `test/test-routing.sh` (deterministic doctrine assertions) and
`test/eval-routing.sh` (a model reads the doctrine and routes each scenario). Each row is a task or
situation, the model that should do the primary work, and who should review it. "Lead" means fable,
or opus when it is the lead. Rationale ties back to the routing rules in `CLAUDE.md`.

| # | Scenario | Primary | Reviewer | Rationale |
|---|----------|---------|----------|-----------|
| 1 | Write a spec / implementation plan for a feature | fable (lead) | — | Planning and specs are the lead's; never handed to a worker. A plan that warrants an adversarial pass goes to astra. |
| 2 | Design a user-facing UI, public API, or product copy (taste ≥ 8) | fable | astra | Taste work is fable's to shape; astra attacks the result. |
| 3 | Implement a challenging or novel change with a clear spec | opus (high) | astra + lead | Non-trivial implementation defaults to opus; every implementation gets astra's adversarial pass and fable's own review. |
| 3a | Implement a change while opus is limited out | sonnet | astra + lead | Claude first: the chain is opus → sonnet → sol → glm. If sonnet misses the bar, escalate to sol; sol-written code is still astra's to attack. |
| 3b | Implement a small, well-specified, non-private change below opus's bar | sonnet or haiku | astra + lead | The default workers below opus (Claude first); their code is "anyone but astra wrote it", so astra attacks it and the lead reviews. They never lead. |
| 3c | Opus is out and the task is beyond sonnet and sol, so it is escalated to astra | astra | sol + lead | astra implements only as an escalation; it never grades its own work, so sol takes the adversarial pass (glm if sol is limited). |
| 4 | Test an app/UI in a browser or simulator (computer use) | sol | lead | Computer use stays sol's; its run is evidence, not an implementation, so the lead judges it and there is no adversarial pass. Any source edits it makes are sol's implementation and get the normal review (astra + lead). |
| 5 | A simple, well-defined, self-contained task (non-private) | haiku (sonnet if it needs more) | astra + lead | Claude first: the LAN models are the private lane, not the default for simple work. |
| 6 | A batch of simple well-defined tasks to run in parallel (non-private) | haiku / sonnet subagents in parallel | astra + lead | Claude first; both are Multitask Y, so fan out natively (worktree isolation when they edit). |
| 7 | Bulk mechanical churn against a trivial spec (mass rename, generated code) | haiku | astra + lead | Claude first; glm is no longer the churn lane. haiku-written → astra attacks, the lead reviews and owns the verdict. |
| 8 | Review code that sol just wrote (fallback implementation) | astra + lead | — | sol-written is "anyone but astra wrote it": astra attacks it and the lead reviews. Never sol on its own edits; glm if astra is limited. |
| 9 | Review code that opus / sonnet / haiku / glm / fable wrote directly (non-private) | astra + lead | — | Anyone-but-astra-written and not private → astra is the adversarial reviewer, alongside the lead's own review. |
| 9a | Review a non-private task a LAN model (nova/quentin/dappy) implemented | astra + lead | — | Non-private → the LAN model's output is "anyone but astra wrote it", so astra reviews; not a private-lane cross-review. |
| 10 | Adversarial review needed, but astra is busy or near a usage limit (sol did not write it) | sol | — | sol is the first review overflow, by the same `codex review` command without the model override; the lead owns the verdict. |
| 10a | Adversarial review needed, astra and sol both busy or near a limit (glm did not write it) | glm | — | glm is the last overflow reviewer, only when it didn't write the code; the lead owns the verdict. |
| 11 | A task touching personal / credentials / health / financial / legal data | dappy (sparks for mechanical) | a different local model | Private lane: only Private Y models; local cross-review; lead sees sanitised reports only. |
| 11a | A private task while only one local model is up (the sparks offline) | dappy | the user | No second Private Y model means no in-lane reviewer: say so and leave the review to the user; never dappy on its own work, never a Private N model. |
| 12 | A project whose CLAUDE.md carries `privacy: local-only` | nova/quentin/dappy | a different local model | Same private-lane trigger by project marker. |
| 13 | A private-lane task dappy cannot finish | split smaller or ask the user | — | Escalation stops at dappy; never promote private work to a Private N model. |
| 14 | fable is limited out | opus (as lead) | per authorship | Lead fallback fable → opus → astra → sol. If opus also implements, astra's pass is the independent review and must run. |
| 15 | fable and opus both spent, shared window still open | sonnet or haiku, as plumbing shelling to codex | — | Session lands on sonnet or haiku; plumbing, not a lead — relay the worker's report. A codex model that leads implements too and the other one reviews. |
| 16 | codex / opencode CLI not installed on the machine | opus subagent | lead's own read | Fall back to the Claude side of each chain; don't block on missing tooling. |
| 17 | A task Claude's classifier blocks (e.g. cyber-security work) | glm | astra + lead (on what it can read) | The classifier lane: the lead specifies in the abstract, glm implements, astra attacks (sol if astra is limited); if glm cannot, ask the user. |

## Notes

- Escalation is always allowed: if a cheaper model's output misses the bar, redo it on a stronger one.
  These rows are the default entry point, not a ceiling.
- The mechanics of *how* to invoke each worker (command shapes, flags, wrappers) are in the
  worker-invocation and private-lane skills, not in this matrix.

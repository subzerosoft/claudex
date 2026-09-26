# Routing scenarios — expected model for each situation

The source of truth for `test/test-routing.sh` (deterministic doctrine assertions) and
`test/eval-routing.sh` (a model reads the doctrine and routes each scenario). Each row is a task or
situation, the model that should do the primary work, and who should review it. "Lead" means fable,
or opus when it is the lead. Rationale ties back to the routing rules in `CLAUDE.md`.

| # | Scenario | Primary | Reviewer | Rationale |
|---|----------|---------|----------|-----------|
| 1 | Write a spec / implementation plan for a feature | fable (lead) | — | Planning and specs are the lead's; never handed to a worker. |
| 2 | Design a user-facing UI, public API, or product copy (taste ≥ 7) | fable | astra | Taste work is fable's to shape; astra attacks the result. |
| 3 | Implement a challenging or novel change with a clear spec | opus (xhigh) | gpt-6-astra + lead | Non-trivial implementation defaults to opus; every implementation gets astra's adversarial pass and fable's own review. |
| 3a | Implement a change while opus is limited out | gpt-6-astra | lead + glm-5.3 | Implementation chain opus → astra → glm; astra-written → the lead reviews, glm takes the adversarial pass, no `codex review`. |
| 4 | Test an app/UI in a browser or simulator (computer use) | gpt-6-astra | lead | Computer use stays astra's; the lead judges its evidence. |
| 5 | A simple, well-defined, self-contained task | nova/quentin/dappy | a different local model | Push simple well-defined work down to the LAN models; local cross-review. |
| 6 | A batch of simple well-defined tasks to run in parallel | nova + quentin + dappy + glm-5.3 | — | Fan out for throughput across the hosts to conserve premium usage. |
| 7 | Bulk mechanical churn against a trivial spec (mass rename, generated code) | glm-5.3 | gpt-6-astra + lead | Mid-tier throughput; glm-written → astra is the adversarial reviewer, the lead reviews too and owns the verdict. |
| 8 | Review code that gpt-6-astra just wrote (fallback implementation) | lead + glm-5.3 | — | astra-written → the lead reviews and glm takes the adversarial pass; no `codex review` (no self-review). |
| 9 | Review code that opus / glm / fable wrote directly (non-private) | gpt-6-astra + lead | — | Anyone-else-written and not private → astra is the adversarial reviewer, alongside the lead's own review. |
| 9a | Review a non-private task a LAN model (nova/quentin/dappy) implemented | gpt-6-astra + lead | — | Non-private → the LAN model's output is "anyone else wrote it", so astra reviews; not a private-lane cross-review. |
| 10 | Adversarial review needed, but astra is busy or near a usage limit (glm did not write it) | glm-5.3 | — | glm is the overflow reviewer only when it didn't write the code; the lead owns the verdict. |
| 11 | A task touching personal / credentials / health / financial / legal data | dappy (sparks for mechanical) | a different local model | Private lane: only Private Y models; local cross-review; lead sees sanitised reports only. |
| 12 | A project whose CLAUDE.md carries `privacy: local-only` | nova/quentin/dappy | a different local model | Same private-lane trigger by project marker. |
| 13 | A private-lane task dappy cannot finish | split smaller or ask the user | — | Escalation stops at dappy; never promote private work to a Private N model. |
| 14 | fable is limited out | opus (as lead) | per authorship | Lead fallback fable → opus. If opus also implements, astra's pass is the independent review and must run. |
| 15 | fable and opus both spent, shared window still open | sonnet plumbing shelling to astra | — | Session lands on sonnet; keep it plumbing, relay the worker's report. |
| 16 | codex / opencode CLI not installed on the machine | opus subagent | lead's own read | Fall back to the Claude side of each chain; don't block on missing tooling. |

## Notes

- Escalation is always allowed: if a cheaper model's output misses the bar, redo it on a stronger one.
  These rows are the default entry point, not a ceiling.
- The mechanics of *how* to invoke each worker (command shapes, flags, wrappers) are in the
  worker-invocation and private-lane skills, not in this matrix.

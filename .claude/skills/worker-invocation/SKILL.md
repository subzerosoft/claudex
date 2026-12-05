---
name: worker-invocation
description: How to actually invoke worker models from the main loop, subagents and workflows — sol and astra via the Codex CLI, glm and the LAN models (nova/quentin/dappy) via opencode, neon via the Antigravity CLI. Exact command shapes, the load-bearing `--auto` and `< /dev/null` flags on every opencode run, timeouts, the haiku wrapper pattern for workflows and the Agent tool, Multitask-N limits, and labels/isolation/budget. Load this before delegating to any worker; the routing decision (which model) lives in CLAUDE.md.
---

# Invoking worker models

The routing decision — which model does what — is in `~/.claude/CLAUDE.md`. This skill is the *how*:
the command shapes and wrapper patterns for handing work to a worker and getting the result back.

## Reaching each model

- **Claude models (fable, opus, sonnet, haiku)** run via the Agent/Workflow `model` parameter. fable stays in the
  main loop holding the spec and the verdict. opus is the default implementer (`model: 'opus'`
  subagents); sonnet, then sol, are its fallbacks. Run opus at high effort by default: a Workflow
  `agent()` takes `effort: 'high'` (raise it to xhigh/max for the hardest changes); the Agent tool
  has no effort option, so an Agent-tool opus subagent relies on the per-model default in
  `~/.claude/settings.json` (`modelSettings` → `claude-opus-5-5` → `effortLevel: "high"`), else the
  session effort. That default cannot be raised per task, so when an implementation needs more than
  high, tell me and suggest a workflow at `effort: 'xhigh'` (or `/effort xhigh` for main-loop work)
  instead of spawning it at high. Use `isolation: 'worktree'` when several implementers run in
  parallel. fable edits files directly only when delegation overhead would exceed the task. sonnet
  and haiku are the default workers below opus — Claude first; the routing call is in CLAUDE.md —
  and haiku at `effort: 'low'` is also the thin wrapper that launches the CLI-only models (below).
- **sol and astra** (codex models `gpt-6.2-sol` and `gpt-6.2-astra`) are only reachable through the
  Codex CLI — `codex exec` / `codex review`. Name the model on every call, `-c model="gpt-6.2-sol"`
  or `-c model="gpt-6.2-astra"` (`codex review` has no `-m` flag, and the `-c` form works for
  `codex exec` too): a run with no model flag takes whatever `~/.codex/config.toml` holds, and that
  file is my interactive state — the Codex desktop app rewrites `model` to whatever I last picked
  there. `codex review` also needs `-c review_model=` with the same id: the review runs in a
  sub-session that prefers `review_model` over `model`. Neither is a selectable subagent model.
  From the main loop, call `codex exec` / `codex review` directly via Bash (the
  codex-implementation, codex-computer-use and codex-review skills give the command shapes); the
  haiku wrapper below is only for workflows and parallel fan-out. For the same reason always pass `-c model_reasoning_effort=...` and
  `-c service_tier="priority"` explicitly. `"xhigh"` is the default for Claude-initiated codex runs;
  that default is not a mandate: pick a level to fit the task. The ladder is
  low/medium/high/xhigh/max/ultra — medium for trivial mechanical edits, max/ultra for the hardest
  reviews or diagnoses. `service_tier="priority"` is fast mode, on for every delegated run.
- **glm** (opencode model `ollama/glm-5.4:cloud`) runs through the opencode CLI:
  `opencode run --auto -m ollama/glm-5.4:cloud "<prompt>" < /dev/null` (provider in
  `~/.config/opencode/opencode.jsonc`, pointing at the local Ollama daemon
  `http://localhost:11434/v1`, which relays `:cloud` models to ollama.com). opencode gives it a real
  tool loop (edits, commands). For a one-off raw completion, `ollama run glm-5.4:cloud "<prompt>"`
  also works but has no agentic loop (and is not on the permission allowlist, so it prompts).
- **neon** (Google's `gemini-4-neon`) is only reachable through the Antigravity CLI:
  `agy -p "<prompt>" --model gemini-4-neon-high --mode auto --settings '{"useG1Credits": false}' --output-format json --print-timeout 30m < /dev/null`.
  The neon-lane skill has the full shape, how to read the JSON result, and what to do when `agy` is
  signed out or out of quota. Not a selectable subagent model.
- **nova, quentin, dappy** use the same opencode CLI with the model ids in the LAN table below:
  `opencode run --auto -m spark2/qwen3.8-27b "<prompt>" < /dev/null`. Providers, hosts and context
  limits live in `~/.config/opencode/opencode.jsonc`, where `share` is disabled so opencode never
  uploads a session.

## The LAN hosts

The alias is the routing name used in CLAUDE.md; the opencode provider id is the machine name:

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

## Two load-bearing parts of every `opencode run`

For glm and the local models alike:

- `< /dev/null` — `opencode run` reads stdin to EOF whenever stdin is not a terminal, and the Bash
  tool hands it a socket that may never close, so without the redirect the run hangs *before it ever
  contacts the model* (idle process, idle server, nothing in opencode's log after `init`). This bit
  roughly every other run until it was found. Never omit it.
- `--auto` — auto-approves tool permissions; a headless run otherwise blocks forever on the first
  permission prompt.

Cap every run with an explicit timeout or background-and-poll (macOS has no `timeout` binary: use the
Bash tool's timeout parameter or `gtimeout`): local prompt processing is slow (dappy takes ~25 s to
answer one word while ds4 prefills opencode's ~12k-token system prompt and ~3 s once that prefix is
cached, which needs a byte-identical prompt — no duplicate skill dirs; ~35 s on its Qwen/llama.cpp
fallback; the sparks take 7–25 s; glm varies). If a run hits the cap, kill it and retry once before
concluding the host is down; `curl http://<host>/v1/models` tells you whether the server is up.

## Multitask N — the local models

One delegated task per alias at a time; never queue a second prompt on a host until the first returns,
to avoid overloading the box. Parallelism is across hosts only (nova, quentin and dappy can each hold
one job at once). In workflows use `pipeline`/sequential steps per alias, and `isolation: 'worktree'`
when two hosts edit the same repo. A server's own slot count is not a licence to fan out: dappy's
llama.cpp fallback runs two slots, but those exist so a single `opencode run` can stream its title and
build turns at once — still one delegated task on the host, never two, whichever engine is serving.
glm is Multitask Y and can take several jobs at once.

## The haiku wrapper — codex and opencode inside workflows and subagents

The Workflow/Agent `model` parameter only takes Claude models, so a CLI-only worker (sol,
astra, neon, glm, or a LAN model) is launched by a thin Claude wrapper:

- Spawn a wrapper agent with `model: 'haiku', effort: 'low'` — pure plumbing; the real work is the
  worker. The wrapper still has to shell-quote the worker's prompt and extract its output, and a
  slip there silently corrupts the worker's input, so keep its instructions explicit. Its prompt
  instructs it to write a self-contained worker prompt, run the CLI via Bash, and return the report
  (use `schema` on the wrapper to get structured output back).
- The command it runs:
  - sol: `codex exec -c model="gpt-6.2-sol" -c model_reasoning_effort="xhigh" -c service_tier="priority"`
    (see the codex skills for full shapes).
  - astra: the same command with astra's model id — for review,
    `codex review -c model="gpt-6.2-astra" -c review_model="gpt-6.2-astra" -c model_reasoning_effort="xhigh" -c service_tier="priority"`.
  - glm / LAN models: `opencode run --auto -m <model id> "<prompt>" < /dev/null` — the
    `< /dev/null` and `--auto` rules above apply verbatim.
  - neon: the command from the neon-lane skill, with the mode that skill gives for the task
    (`--mode plan` for an investigation that must not edit) and stdout and stderr captured to
    separate files.
- `effort`, `label` and `schema` are Workflow `agent()` options; the Agent tool has none of them
  (only `model` and `isolation`), so an Agent-tool wrapper is `model: 'haiku'` plus a prompt,
  inherits the session effort, and carries the worker marker in its `description` instead of a label.
- Label workflow agents with the worker as prefix, e.g. `{label: 'astra:review-auth'}`,
  `{label: 'sol:drive-checkout'}`, `{label: 'neon:train-eval'}`, `{label: 'dappy:implement-export'}` — the workflow UI shows the
  wrapper's Claude model, so the label is the only sign of the real worker.
- Parallel implementation agents must use `isolation: 'worktree'` so edits don't collide in the
  shared checkout. Local models are Multitask N: `parallel()` only across different hosts, never two
  agents onto the same alias.
- CLI runs can exceed Bash's 10-minute timeout: pass an explicit timeout, or background-and-poll for
  the report file. Workflow token budgets count only Claude tokens; codex, opencode and agy work
  is invisible to `budget.spent()`, though each still draws on its own quota or billing.
- In the private lane the wrapper is Anthropic-hosted like the lead, so it gets the abstract task and
  returns the sanitised report file — it never reads the private files, the raw diff, or the raw
  `opencode run` stdout. See the private-lane skill.

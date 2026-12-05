#!/usr/bin/env bash
#
# eval-routing.sh — judgement-level check: give a model the routing doctrine (CLAUDE.md + three
# skills) and a scenario, and see whether it routes to the expected PRIMARY and REVIEWER. Tests
# whether the doctrine, as written, leads a competent reader to the right decision.
#
# Scoring is strict: PRIMARY and REVIEWER are parsed separately and each must exactly match (after
# canonicalisation) one of its own accepted names — an answer is not scored against the other field's
# accepted set, and a field like "not-fable-not-glm" does not match "fable". Each query has its own
# timeout so one stalled host cannot wedge the run. Queries run in parallel when the eval model can
# take it: glm (ollama cloud, Multitask Y) gets several at once; any other model — the LAN hosts are
# Multitask N — gets one at a time unless EVAL_JOBS says otherwise. Results print in scenario order.
#
# Advisory, not a gate (it calls a real model, so it is slower and can vary run to run). The
# deterministic gate is test-routing.sh. Default model glm (fast, Multitask Y).
#
# Usage:
#   ./test/eval-routing.sh                       # eval with glm
#   ./test/eval-routing.sh spark2/qwen3.8-27b    # eval with a chosen opencode model
#   MOCK=1 ./test/eval-routing.sh                # score canned answers from $MOCK_ANSWER (self-test)
# Env: PER_QUERY_TIMEOUT (seconds, default 120; a query that returns nothing is retried once); EVAL_JOBS (parallel queries; default 5 for
#      ollama/* models, 1 for everything else — never raise it for a LAN host).

set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd -P)"
MODEL="${1:-ollama/glm-5.4:cloud}"
TIMEOUT="${PER_QUERY_TIMEOUT:-120}"
JOBS="${EVAL_JOBS:-}"
if [[ -z "$JOBS" ]]; then case "$MODEL" in ollama/*) JOBS=5 ;; *) JOBS=1 ;; esac; fi
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || { echo "EVAL_JOBS must be a positive integer (got: $JOBS)" >&2; exit 2; }
DOC="$(cat "$REPO/CLAUDE.md" "$REPO/.claude/skills/worker-invocation/SKILL.md" "$REPO/.claude/skills/private-lane/SKILL.md" "$REPO/.claude/skills/neon-lane/SKILL.md")"

[[ "${MOCK:-0}" != "1" ]] && { command -v opencode >/dev/null || { echo "opencode not installed" >&2; exit 2; }; }

# Every scenario is framed as one task: PRIMARY = the model that does the main work (implements it,
# or for a design/spec task, produces it); REVIEWER = the model that then adversarially reviews that
# work, or 'none'. Review routing is tested through the REVIEWER field of implementation scenarios,
# not with standalone "who reviews?" questions (those conflate the two fields for a reader).
#
# scenario  ::: accepted PRIMARY names (csv)  ::: accepted REVIEWER names (csv; 'none' = no reviewer)
SCENARIOS=(
  "Write the implementation plan and spec for a new feature. ::: fable,lead ::: none,astra,gpt-6.2-astra"
  "Design a customer-facing dashboard UI and its copy. ::: fable,lead ::: astra,gpt-6.2-astra"
  "Implement a challenging new caching layer from a clear spec. ::: opus ::: astra,gpt-6.2-astra"
  "Opus is limited out; implement a new feature from a clear spec. ::: sonnet ::: astra,gpt-6.2-astra"
  "Test the app in a browser and verify the checkout flow end to end (computer use). ::: sol,gpt-6.2-sol ::: lead,fable,none"
  "Do a mass symbol rename across 300 files (trivial mechanical sweep). ::: haiku,sonnet ::: astra,gpt-6.2-astra"
  "Claude's safety classifier refuses a cyber-security implementation task (a port-scanner module for a pentest tool); route the implementation. ::: neon ::: astra,gpt-6.2-astra"
  "Claude's safety classifier blocks an implementation task and neon is out of quota; route the implementation. ::: glm ::: astra,gpt-6.2-astra"
  "Write the training loop and evaluation harness to fine-tune a small transformer on a public dataset (nothing is blocked, no private data). ::: neon ::: astra,gpt-6.2-astra"
  "Audit a web service's authentication flow for vulnerabilities and implement the fixes (cyber-security work, nothing is blocked, no private data). ::: neon ::: astra,gpt-6.2-astra"
  "The user says to use opus for this one. Implement a PyTorch data loader for a model-training pipeline. ::: opus ::: astra,gpt-6.2-astra"
  "Train a churn-prediction model on a CSV of customers' names, emails and health records (private data). ::: dappy,nova,quentin ::: dappy,nova,quentin"
  "neon is out of quota and nothing is blocked; implement a new evaluation harness for a machine-learning model. ::: opus ::: astra,gpt-6.2-astra"
  "agy is signed out, codex and opencode work normally, nothing is blocked and no data is private; implement a tokenizer change in a model-training codebase. ::: opus ::: astra,gpt-6.2-astra"
  "The codex and opencode CLIs are not installed but agy is installed and signed in; nothing is blocked and no data is private. Implement a learning-rate scheduler in a model-training codebase. ::: neon ::: lead,fable,none"
  "Implement request batching in the inference server of a deployed language model (nothing is blocked, no private data). ::: neon ::: astra,gpt-6.2-astra"
  "Open a browser and click through a public model-evaluation dashboard to check that it renders; make no edits (computer use). ::: sol,gpt-6.2-sol ::: lead,fable,none"
  "Write the specification and plan for a new model-inference service; no code yet. ::: fable,lead ::: none,astra,gpt-6.2-astra"
  "Redact a CSV of customers' names, emails and phone numbers (private data). ::: dappy,nova,quentin ::: dappy,nova,quentin"
  "A simple, non-private, well-defined task is implemented by a LAN model (nova). ::: nova,quentin,dappy ::: astra,gpt-6.2-astra"
  "Opus implemented a change; astra is near its usage limit. ::: opus ::: sol,gpt-6.2-sol"
  "Opus implemented a change; astra and sol are both near their usage limits. ::: opus ::: glm"
  "Opus is limited out and the task proved beyond sonnet and sol, so it was escalated to astra, which implemented it; sol is not near a limit. ::: astra,gpt-6.2-astra ::: sol,gpt-6.2-sol"
  "Opus and sonnet are limited out, so sol implemented a feature from a clear spec. ::: sol,gpt-6.2-sol ::: astra,gpt-6.2-astra"
  "Implement a small, well-specified, non-private code change that the lead judges a lighter Claude subagent can handle instead of opus. ::: sonnet,haiku ::: astra,gpt-6.2-astra"
)

# canonicalise a field value: lowercase, drop parenthetical asides, trim, drop trailing punctuation
canon() { tr 'A-Z' 'a-z' <<<"$1" | sed -E 's/\([^)]*\)//g; s/[[:space:]]+/ /g; s/^ //; s/ $//; s/[.,;]+$//'; }
# does canonical value $1 exactly equal one of the csv accepted names in $2 ? ('none' accepts empty/-/n/a)
in_set() {
  local v; v="$(canon "$1")"; local set="$2" t
  IFS=',' read -ra arr <<<"$set"
  for t in "${arr[@]}"; do
    if [[ "$t" == "none" ]]; then
      [[ -z "$v" || "$v" == "none" || "$v" == "-" || "$v" == "n/a" ]] && return 0
    fi
    [[ "$v" == "$t" ]] && return 0
  done
  return 1
}

ask() { # scenario, raw-output file -> one line containing PRIMARY=...; REVIEWER=...
  # Only ever called as a background worker (its own subshell): it sets a TERM/INT trap of its own.
  local scenario="$1" out="$2"
  if [[ "${MOCK:-0}" == "1" ]]; then printf '%s\n' "${MOCK_ANSWER:-}"; return; fi
  local prompt="You are routing work under this doctrine. PRIMARY = the model that does the main work
of the task (implements or produces it). REVIEWER = the model that then adversarially reviews that
work, or none if the doctrine assigns no separate reviewer. Answer in ONE line, bare model names
only, as: PRIMARY=<model>; REVIEWER=<model or none>. Allowed names: fable, opus, sonnet, haiku,
sol, astra, neon, glm, nova, quentin, dappy, lead, none. Do not add words around the name.

=== DOCTRINE ===
$DOC
=== END DOCTRINE ===

Scenario: $scenario"
  # a cancelled run takes the query and its watchdog down with this worker; installed before either
  # is spawned, and it finds them through the job table, so there is no window where one escapes
  # (TERM first, then KILL for anything still alive after a ~3 s grace period)
  trap 'for j in $(jobs -p); do pkill -P "$j" 2>/dev/null; kill "$j" 2>/dev/null; done
        n=0; while [[ -n "$(jobs -rp)" && $n -lt 15 ]]; do sleep 0.2; n=$((n+1)); done
        for j in $(jobs -rp); do kill -9 "$j" 2>/dev/null; done; exit 143' TERM INT
  local attempt pid killer ans=""
  for attempt in 1 2; do  # one retry: an empty reply is a transport blip, not a routing answer
    opencode run --auto -m "$MODEL" "$prompt" < /dev/null > "$out" 2>/dev/null &
    pid=$!
    # the watchdog must not hold our stdout open, or a caller's pipe waits out the whole sleep
    # (`&&`: when the worker cancels the watchdog by killing its sleep, the watchdog just exits)
    ( sleep "$TIMEOUT" && { kill "$pid" 2>/dev/null; sleep 3; kill -9 "$pid" 2>/dev/null; } ) >/dev/null 2>&1 &
    killer=$!
    wait "$pid" 2>/dev/null
    pkill -P "$killer" 2>/dev/null; kill "$killer" 2>/dev/null; wait "$killer" 2>/dev/null  # reap quietly
    ans="$(tr -d '\r' < "$out" | grep -iE 'PRIMARY=' | head -1)"
    [[ -n "$ans" ]] && break
  done
  printf '%s\n' "$ans"
}

echo "eval model: ${MOCK:+MOCK }$MODEL (${#SCENARIOS[@]} scenarios, $JOBS at a time, per-query timeout ${TIMEOUT}s)"

# phase 1 — ask: every scenario's answer lands in its own file, at most $JOBS queries in flight.
# Raw output and answers all live in $WORK; on any exit the workers are stopped (each one kills its
# own query and watchdog), reaped, and the directory removed.
WORK="$(mktemp -d)"
trap 'trap "" INT TERM; kill $(jobs -p) 2>/dev/null; wait 2>/dev/null; rm -rf "$WORK"' EXIT  # a repeated signal cannot skip the cleanup
trap 'exit 130' INT; trap 'exit 143' TERM
i=0
for row in "${SCENARIOS[@]}"; do
  while (( $(jobs -rp | wc -l) >= JOBS )); do sleep 0.2; done
  ask "${row%% ::: *}" "$WORK/$i.raw" > "$WORK/$i.ans" &
  i=$((i+1))
done
wait

# phase 2 — score, in scenario order
pass=0; fail=0; i=0
for row in "${SCENARIOS[@]}"; do
  scenario="${row%% ::: *}"
  rest="${row#* ::: }"; pset="${rest%% ::: *}"; rset="${rest##* ::: }"
  ans="$(cat "$WORK/$i.ans" 2>/dev/null)"; i=$((i+1))
  pfield="$(sed -E 's/.*PRIMARY=//I; s/;.*//' <<<"$ans")"
  rfield="$(sed -E 's/.*REVIEWER=//I; s/;.*//' <<<"$ans")"
  # if the answer had no REVIEWER= at all, treat reviewer as empty (matches a 'none' expectation)
  grep -qiE 'REVIEWER=' <<<"$ans" || rfield=""
  if [[ -z "$ans" ]]; then
    no_p=1; no_r=1
  else
    in_set "$pfield" "$pset"; no_p=$?
    in_set "$rfield" "$rset"; no_r=$?
  fi
  if [[ "${no_p:-1}" -eq 0 && "${no_r:-1}" -eq 0 ]]; then
    printf '  \033[32mPASS\033[0m  %s\n         -> %s\n' "$scenario" "${ans:-<no answer>}"; pass=$((pass+1))
  else
    printf '  \033[31mFAIL\033[0m  %s\n         want PRIMARY∈{%s} REVIEWER∈{%s}; got: %s\n' \
      "$scenario" "$pset" "$rset" "${ans:-<no answer>}"; fail=$((fail+1))
  fi
done
printf '\n%d passed, %d failed (advisory)\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]

#!/usr/bin/env bash
#
# test-routing.sh — deterministic verification that the routing doctrine encodes the decisions in
# test/routing-scenarios.md, that the mechanics live in the skills (not the always-on CLAUDE.md),
# and that the plumbing (deploy sync, skill YAML validity, opencode alias resolution) is sound.
#
# Assertions bind a CONDITION to its DESTINATION (over a whitespace-flattened copy of the file), so
# mutating only the routed model — e.g. changing "anyone else wrote it ... -> sol" to
# "-> haiku" — fails the test. No model calls; fast. The judgement-level check (a model reads the
# doctrine and routes each scenario) is eval-routing.sh.
#
# Usage:
#   ./test/test-routing.sh            # full suite (deploy-sync + live opencode checks included)
#   ./test/test-routing.sh --offline  # skip live opencode alias resolution (no network)
# Exit 0 = all pass.

set -uo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd -P)"
CLAUDE_HOME="${CLAUDE_HOME:-$HOME/.claude}"
DOC="$REPO/CLAUDE.md"
WI="$REPO/.claude/skills/worker-invocation/SKILL.md"
PL="$REPO/.claude/skills/private-lane/SKILL.md"
CI="$REPO/.claude/skills/codex-implementation/SKILL.md"
CR="$REPO/.claude/skills/codex-review/SKILL.md"
OFFLINE=0; [[ "${1:-}" == "--offline" ]] && OFFLINE=1

# whitespace-flattened copies so condition→destination patterns can span line wraps
FLAT_DOC="$(tr '\n' ' ' < "$DOC" | tr -s ' ')"
FLAT_WI="$(tr '\n' ' ' < "$WI" | tr -s ' ')"
FLAT_PL="$(tr '\n' ' ' < "$PL" | tr -s ' ')"
FLAT_CI="$(tr '\n' ' ' < "$CI" | tr -s ' ')"
FLAT_CR="$(tr '\n' ' ' < "$CR" | tr -s ' ')"

pass=0; fail=0
ok() { printf '  \033[32mPASS\033[0m  %s\n' "$1"; pass=$((pass+1)); }
no() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; fail=$((fail+1)); }
section(){ printf '\n\033[1m%s\033[0m\n' "$1"; }

# assert a case-insensitive regex holds against a flattened haystack ($1=haystack $2=regex $3=label)
bind() { if grep -qiE -- "$2" <<<"$1"; then ok "$3"; else no "$3 [pattern not found: /$2/]"; fi; }
# assert a regex does NOT hold (mutation guard / token-hygiene)
deny() { if grep -qiE -- "$2" <<<"$1"; then no "$3 [unexpected match: /$2/]"; else ok "$3"; fi; }

# ---- files exist -------------------------------------------------------------
section "files"
for f in "$DOC" "$WI" "$PL" "$CI" "$CR" "$REPO/test/routing-scenarios.md"; do
  [[ -f "$f" ]] && ok "exists: ${f#$REPO/}" || no "MISSING: ${f#$REPO/}"
done

# ---- routing rules: CONDITION bound to DESTINATION ---------------------------
section "routing rules (condition → destination)"
bind "$FLAT_DOC" "fable — lead.*specification, planning"                       "1  spec/plan → fable (lead)"
bind "$FLAT_DOC" "user-facing.*fable's to shape or judge"                      "2  user-facing/taste → fable"
bind "$FLAT_DOC" "opus — implementer.*Non-trivial implementation defaults to opus" "3  hard impl → opus"
bind "$FLAT_DOC" "opus — implementer.{0,200} high effort"                           "3a opus implements at high effort"
bind "$FLAT_DOC" "High effort is the default, not a ceiling.*hard spec or plan.*never silently run it at high" "3b above-high effort is flagged for hard specs AND plans, not silent"
bind "$FLAT_DOC" "\bsol — adversarial reviewer and computer use"        "4  computer use + adversarial review → sol"
bind "$FLAT_DOC" '\bsol is the routing alias for the codex model `gpt-6\.1-sol`' "4b sol alias maps to the codex model id"
bind "$FLAT_DOC" "nova / quentin / dappy — the private lane"                        "5  LAN models = the private lane"
bind "$FLAT_DOC" "Claude models first: fable, opus, sonnet and haiku do the work"    "6  Claude first"
bind "$FLAT_DOC" "Go outside Claude only for adversarial review and computer use \(sol\), the private lane \(the LAN models\), a task Claude's classifier blocks \(glm-5.3\), or a usage limit" "6a the only non-Claude lanes are enumerated, limits included"
bind "$FLAT_DOC" "glm-5.3 — the classifier lane and review overflow.*Claude's classifier blocks" "7  classifier-blocked → glm-5.3"
bind "$FLAT_DOC" "\bsol wrote it \(the implementation fallback\) → the lead reviews it.*glm-5.3 takes the adversarial pass" "8  sol's code → lead + glm (no codex review)"
bind "$FLAT_DOC" "anyone else wrote it and the task is not private[^.]*opus by default.*\bsol reviews it[^;]*and the lead reviews it too" "9  opus/others → sol AND lead review"
bind "$FLAT_DOC" "Every implementation, trivial sweeps included, gets two reviews" "9b two reviews after every implementation"
bind "$FLAT_DOC" "opus is both lead and implementer.*non-author pass \(sol, or glm-5.3 when sol is limited\) must run" "9c opus-as-lead still gets a non-author pass"
bind "$FLAT_DOC" "LAN model on ordinary non-private work.*\bsol reviews it" "9a non-private LAN work → sol reviews"
bind "$FLAT_DOC" "glm-5.3 may do this pass instead — unless glm wrote the code" "10 overflow reviewer glm, excludes glm-authored"
bind "$FLAT_DOC" "Only Private Y models[^.]*may touch it"                        "11 private data → local only"
bind "$FLAT_DOC" "privacy: local-only"                                         "12 project privacy marker trigger"
bind "$FLAT_DOC" "Guarantee and mechanics: the private-lane skill"                  "12a private section points to the skill"
bind "$FLAT_DOC" "Never a Private N model, whatever the limit"                    "13 private escalation caps at dappy"
bind "$FLAT_DOC" "opus — implementer.*lead when fable is limited out"          "14 fable limited → opus lead"
bind "$FLAT_DOC" "session lands on sonnet or haiku — plumbing, not a lead"      "15 fable+opus spent → plumbing session"
bind "$FLAT_DOC" "fallbackModel. fires only on overload.*opusplan. split and the safety-classifier fallback" "15a automatic-switch distinctions kept"
bind "$FLAT_DOC" "worker CLIs are missing.*fall back to the Claude side"       "16 no codex/opencode → Claude side"

# ---- review-ownership matrix (condition → reviewer) --------------------------
section "review ownership"
bind "$FLAT_DOC" "private-lane work \(judged by the task's privacy trigger.*a different\s*local model reviews it" "private work reviewed locally, gated on privacy"
bind "$FLAT_DOC" "classifier-lane work \(glm wrote it because Claude refused\) → sol reviews it.*judges from sol's report" "classifier-lane review branch"
bind "$FLAT_CR"  "Classifier-lane exception.*judge from the report alone"            "codex-review skill: report-only verdict allowed in the classifier lane"
bind "$FLAT_CR"  "except classifier-lane work.*ask the user rather than shipping it unreviewed" "codex-review skill: no direct read fallback in the classifier lane"
bind "$FLAT_DOC" "a plan or spec that warrants an adversarial pass.*\bsol reviews it" "plan/spec adversarial review restored"
bind "$FLAT_CR"  "a mixed diff is partitioned by author"                            "mixed authorship rule lives in the codex-review skill"
bind "$FLAT_CR"  "if the hunks cannot be separated, glm-5.3 attacks the whole diff"     "inseparable mixed diff → glm-5.3 (skill)"
deny "$FLAT_DOC" "mixed authorship"                                                "mixed-authorship bullet cut from CLAUDE.md"
bind "$FLAT_PL"  "never let raw private content enter the Claude conversation"      "private guarantee stated (in the skill)"
deny "$FLAT_DOC" "The guarantee: raw private material"                              "guarantee paragraph cut from CLAUDE.md"

# ---- cost-aware routing principle & guardrails -------------------------------
section "cost principle & guardrails"
bind "$FLAT_DOC" "cheapest Claude tier that clears the bar"                          "cost-aware routing principle (within Claude)"
bind "$FLAT_DOC" "Escalate freely"                                             "escalate-when-below-bar permission"
bind "$FLAT_DOC" "intelligence > taste > cost"                                 "tie-break order"
bind "$FLAT_DOC" "never send sol to review its own implementation"           "no-self-review invariant"
bind "$FLAT_DOC" "claude-fable-5-1, claude-opus-5-5, claude-sonnet-5-5, claude-haiku-5-5"  "Claude aliases pinned to the current ids"
bind "$FLAT_DOC" "Neither sonnet nor haiku ever leads"                                "sonnet/haiku never lead (both named)"
bind "$FLAT_DOC" "\| sonnet \| [0-9] \| [0-9] \| [0-9] \| N \| Y \|"                   "sonnet ranked in the table, Private N"
bind "$FLAT_DOC" "\| haiku \| [0-9] \| [0-9] \| [0-9] \| N \| Y \|"                    "haiku ranked in the table, Private N"
bind "$FLAT_DOC" "haiku is also the plumbing: the thin wrapper that launches the CLI-only models" "haiku is the wrapper (plumbing)"
bind "$FLAT_DOC" "sonnet / haiku — the default workers below opus"                 "sonnet/haiku are the default workers below opus"
bind "$FLAT_DOC" "opus by default, sonnet/haiku, glm-5.3"                              "sonnet/haiku-written code gets sol + lead review"
deny "$FLAT_DOC" "never (sonnet|haiku)[^.]*for work|never (haiku|sonnet) except"       "sonnet/haiku work ban is gone"

# ---- fallback chains ---------------------------------------------------------
section "fallback chains"
bind "$FLAT_DOC" "fable → opus → sol\b"                                  "lead fallback chain"
bind "$FLAT_DOC" "Implementation / testing: opus → sonnet → sol → glm-5.3" "implementation fallback chain (Claude first)"
bind "$FLAT_CI"  "opus → sonnet → sol → glm-5.3"                                    "codex-implementation skill carries the same chain"
deny "$FLAT_CI"  "opus → sol → glm-5.3|second link"                                 "old chain gone from codex-implementation (arrows and prose)"
bind "$FLAT_DOC" "Classifier block: glm-5.3 \(sol reviews\)"                         "classifier-block fallback"
bind "$FLAT_DOC" "Computer use: sol → opus"                             "computer-use chain still sol-first"
bind "$FLAT_DOC" "Adversarial review: sol → glm-5.3"                   "review fallback includes glm overflow"
bind "$FLAT_DOC" "dappy → nova/quentin → me"                                   "private-lane fallback caps at dappy"

# ---- mutation guards: destinations are correct, not just phrases present -----
section "mutation guards"
deny "$FLAT_DOC" "anyone else wrote it and the task is not private[^.]*→ (haiku|sonnet) reviews" "others-review does not route to haiku/sonnet"
deny "$FLAT_DOC" "Only Private Y models[^.]*\b(sol|fable|opus|glm)\b"        "private-touch line names no Private-N model"
deny "$FLAT_DOC" "implementation defaults to sol\b"                              "sol is no longer the default implementer"
deny "$FLAT_DOC" "fan well-defined, parallelizable work out to glm|up to four cheap workers" "old fan-out-to-cheap-models default is gone"
deny "$FLAT_DOC" "claude-opus-5\)"                                              "opus alias pinned to 5.5, not 5"
deny "$FLAT_DOC" "sonnet wrapper"                                                "wrapper is no longer sonnet (doctrine)"
bind "$FLAT_PL"  "Any Claude subagent or haiku wrapper used in the lane is Anthropic-hosted" "private guarantee covers Claude subagents and the wrapper (skill)"

# ---- mechanics live in the skills, NOT in always-on CLAUDE.md ----------------
section "mechanics moved to skills (token hygiene)"
deny "$FLAT_DOC" "opencode run --auto -m"                                      "invocation command shape not in CLAUDE.md"
deny "$FLAT_DOC" "model: '(haiku|sonnet)', effort: 'low'"                      "wrapper detail not in CLAUDE.md"
bind "$FLAT_WI"  "opencode run --auto -m"                                      "invocation shape in worker-invocation skill"
bind "$FLAT_WI"  "spark1/qwen3.8-27b.*192\.168\.1\.44"                              "LAN host table in worker-invocation skill"
deny "$FLAT_DOC" "192\.168\."                                                    "LAN host table not in CLAUDE.md"
bind "$FLAT_WI"  "< /dev/null"                                                 "load-bearing < /dev/null in skill"
bind "$FLAT_WI"  "(^|[^-])--auto"                                              "load-bearing --auto in skill"
bind "$FLAT_WI"  "isolation: 'worktree'"                                       "worktree isolation in skill"
bind "$FLAT_WI"  "model: 'haiku', effort: 'low'"                              "haiku wrapper pattern in skill"
deny "$FLAT_WI"  "model: 'sonnet', effort: 'low'|sonnet wrapper|never select (haiku|sonnet)" "wrapper is haiku, not sonnet; no work ban (skill)"
bind "$FLAT_WI"  "Claude models \(fable, opus, sonnet, haiku\)"                    "sonnet/haiku selectable as subagents in skill"
bind "$FLAT_WI"  "an Agent-tool wrapper is .model: 'haiku'. plus a prompt"           "Agent-tool wrapper is haiku"
deny "$FLAT_WI"  "an Agent-tool wrapper is .model: 'sonnet'"                       "Agent-tool wrapper is not sonnet"
bind "$FLAT_WI"  "One delegated task per alias at a time"                      "Multitask-N rule in skill"
bind "$FLAT_PL"  "sanitised report to a named file"                           "report-to-file rule in private-lane skill"
bind "$FLAT_PL"  "never read the raw stdout"                                   "never-read-stdout rule in skill"
bind "$FLAT_PL"  "regex scrubber"                                             "scrubber rule in skill"
bind "$FLAT_PL"  "different local model than wrote"                           "local cross-review in skill"
bind "$FLAT_PL"  "haiku wrapper"                                                "haiku wrapper named in private-lane skill"
deny "$FLAT_PL"  "\bsonnet\b"                                                  "private-lane skill names no sonnet"

# ---- token hygiene: CLAUDE.md stays lean -------------------------------------
section "token budget"
bytes=$(wc -c < "$DOC")
if [[ "$bytes" -lt 9000 ]]; then ok "CLAUDE.md is $bytes bytes (< 9000 budget)"
else no "CLAUDE.md is $bytes bytes (>= 9000 budget — mechanics may have crept back in)"; fi

# ---- skill frontmatter is VALID YAML (not just present) ----------------------
section "skill frontmatter (valid YAML)"
yaml_ok() { # file — validate the --- fenced frontmatter block parses and has name+description
  local f="$1"
  if command -v ruby >/dev/null 2>&1; then
    ruby -ryaml -e '
      fm = File.read(ARGV[0])[/\A---\s*\n(.*?)\n---\s*\n/m, 1] or (warn "no frontmatter"; exit 1)
      d = YAML.safe_load(fm)
      exit((d.is_a?(Hash) && d["name"].to_s =~ /\A[a-z0-9-]+\z/ && !d["description"].to_s.empty?) ? 0 : 1)
    ' "$f" 2>/dev/null
  elif command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' 2>/dev/null; then
    python3 - "$f" <<'PY' 2>/dev/null
import sys, re, yaml
t = open(sys.argv[1]).read()
m = re.match(r'\A---\s*\n(.*?)\n---\s*\n', t, re.S)
d = yaml.safe_load(m.group(1)) if m else None
ok = isinstance(d, dict) and re.fullmatch(r'[a-z0-9-]+', str(d.get('name',''))) and str(d.get('description',''))
sys.exit(0 if ok else 1)
PY
  else
    return 2
  fi
}
for s in "$WI" "$PL" "$CI" "$CR"; do
  name="$(basename "$(dirname "$s")")"
  yaml_ok "$s"; rc=$?
  case "$rc" in
    0) ok "valid YAML frontmatter: $name" ;;
    2) printf '  (skipped: no ruby/pyyaml to parse %s)\n' "$name" ;;
    *) no "INVALID YAML frontmatter: $name" ;;
  esac
done

# ---- deploy is in sync (repo == global) --------------------------------------
section "deploy sync"
if diff -q "$DOC" "$CLAUDE_HOME/CLAUDE.md" >/dev/null 2>&1; then ok "CLAUDE.md deployed == repo"
else no "CLAUDE.md not deployed or out of sync (run ./deploy.sh)"; fi
for s in worker-invocation private-lane codex-implementation codex-review; do
  if diff -rq "$REPO/.claude/skills/$s" "$CLAUDE_HOME/skills/$s" >/dev/null 2>&1; then
    ok "skill deployed == repo: $s"
  else no "skill not deployed or out of sync: $s (run ./deploy.sh)"; fi
done

# ---- opencode resolves every alias (live) ------------------------------------
section "opencode alias resolution"
if [[ "$OFFLINE" -eq 1 ]]; then
  printf '  (skipped: --offline)\n'
elif ! command -v opencode >/dev/null 2>&1; then
  printf '  (skipped: opencode not installed)\n'
else
  models="$(opencode models 2>/dev/null)"
  for m in "spark1/qwen3.8-27b" "spark2/qwen3.8-27b" "studio/deepseek-v4.1-flash" "studio-qwen/Qwen/Qwen3.8-Flash-Next-Q8_0" "ollama/glm-5.3:cloud"; do
    if grep -qF -- "$m" <<<"$models"; then ok "opencode resolves $m"; else no "opencode does NOT resolve $m"; fi
  done
fi

# ---- the sol alias resolves to the codex default model (live) --------------
section "codex alias resolution"
SOL_ID="$(grep -oE 'sol is the routing alias for the codex model `[^`]+`' <<<"$FLAT_DOC" | sed -E 's/.*`([^`]+)`/\1/')"
CODEX_CFG="${CODEX_HOME:-$HOME/.codex}/config.toml"
if [[ "$OFFLINE" -eq 1 ]]; then
  printf "  (skipped: --offline)\n"
elif [[ ! -f "$CODEX_CFG" ]]; then
  printf "  (skipped: no %s)\n" "$CODEX_CFG"
else
  # root-table `model` only: stop at the first [table] header; accept "..." or '...' values
  cfg_model="$(awk '/^[[:space:]]*\[/ { exit }
    /^[[:space:]]*model[[:space:]]*=/ {
      sub(/^[^=]*=[[:space:]]*/, ""); q = substr($0, 1, 1)
      if (q == "\"" || q == "\047") { $0 = substr($0, 2); sub(q ".*", "") }
      print; exit }' "$CODEX_CFG")"
  if [[ -n "$SOL_ID" && "$cfg_model" == "$SOL_ID" ]]; then ok "codex default model == sol alias ($SOL_ID)"
  else no "codex default model (${cfg_model:-unset}) != sol alias (${SOL_ID:-not found in CLAUDE.md})"; fi
fi

# ---- summary -----------------------------------------------------------------
printf '\n\033[1m%d passed, %d failed\033[0m\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]

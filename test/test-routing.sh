#!/usr/bin/env bash
#
# test-routing.sh — deterministic verification that the routing doctrine encodes the decisions in
# test/routing-scenarios.md, that the mechanics live in the skills (not the always-on CLAUDE.md),
# and that the plumbing (deploy sync, skill YAML validity, opencode alias resolution) is sound.
#
# Assertions bind a CONDITION to its DESTINATION (over a whitespace-flattened copy of the file), so
# mutating only the routed model — e.g. changing "anyone but astra wrote it ... -> astra" to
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
CU="$REPO/.claude/skills/codex-computer-use/SKILL.md"
NL="$REPO/.claude/skills/neon-lane/SKILL.md"
OFFLINE=0; [[ "${1:-}" == "--offline" ]] && OFFLINE=1

# whitespace-flattened copies so condition→destination patterns can span line wraps
FLAT_DOC="$(tr '\n' ' ' < "$DOC" | tr -s ' ')"
FLAT_WI="$(tr '\n' ' ' < "$WI" | tr -s ' ')"
FLAT_PL="$(tr '\n' ' ' < "$PL" | tr -s ' ')"
FLAT_CI="$(tr '\n' ' ' < "$CI" | tr -s ' ')"
FLAT_CR="$(tr '\n' ' ' < "$CR" | tr -s ' ')"
FLAT_CU="$(tr '\n' ' ' < "$CU" | tr -s ' ')"
FLAT_NL="$(tr '\n' ' ' < "$NL" | tr -s ' ')"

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
for f in "$DOC" "$WI" "$PL" "$CI" "$CR" "$CU" "$NL" "$REPO/test/routing-scenarios.md"; do
  [[ -f "$f" ]] && ok "exists: ${f#$REPO/}" || no "MISSING: ${f#$REPO/}"
done

# ---- routing rules: CONDITION bound to DESTINATION ---------------------------
section "routing rules (condition → destination)"
bind "$FLAT_DOC" "fable — lead.*specification, planning"                       "1  spec/plan → fable (lead)"
bind "$FLAT_DOC" "user-facing.*fable's to shape or judge"                      "2  user-facing/taste → fable"
bind "$FLAT_DOC" "opus — implementer.*Non-trivial implementation defaults to opus" "3  hard impl → opus"
bind "$FLAT_DOC" "opus — implementer.{0,200} high effort"                           "3a opus implements at high effort"
bind "$FLAT_DOC" "High effort is the default, not a ceiling.*hard spec or plan.*never silently run it at high" "3b above-high effort is flagged for hard specs AND plans, not silent"
bind "$FLAT_DOC" "\bastra — adversarial reviewer\*\*: attacks everyone else's implementation" "4  adversarial review → astra"
bind "$FLAT_DOC" "\bsol — computer use and review overflow\*\*: drives browsers and simulators" "4a computer use → sol"
bind "$FLAT_DOC" "a computer-use run → evidence, not an implementation: the lead judges it, with no adversarial pass" "4g computer-use evidence is judged by the lead, not astra"
bind "$FLAT_DOC" "with no adversarial pass; any edits it makes are reviewed as sol's" "4h edits made during a computer-use run still get the normal review"
bind "$FLAT_CU"  "if the prompt allowed them and sol made any, those edits are an implementation sol wrote and get the normal review" "codex-computer-use skill: edits are reviewed as sol's implementation"
bind "$FLAT_DOC" "\bsol — computer use and review overflow.*takes the adversarial pass when astra is busy, near a limit, or wrote the code" "4c sol is the review overflow behind astra"
bind "$FLAT_DOC" 'and astra for `gpt-6\.2-astra`'                               "4d astra alias maps to the codex model id"
bind "$FLAT_DOC" "astra — adversarial reviewer.*Implements only as an escalation: opus is out and the task is beyond sonnet and sol" "4e astra implements only as an escalation"
bind "$FLAT_DOC" "glm — review overflow and neon's stand-in\*\*: the adversarial reviewer when neither astra nor sol can take the pass" "7a glm is the last review overflow"
bind "$FLAT_WI"  'Name the model on every call, .-c model="gpt-6\.2-sol". or .-c model="gpt-6\.2-astra".' "worker-invocation skill: sol and astra are both named per call"
bind "$FLAT_DOC" "\| astra \| [0-9] \| [0-9] \| [0-9] \| N \| Y \|"             "4f astra ranked in the table, Private N"
bind "$FLAT_DOC" '\bsol is the routing alias for the codex model `gpt-6\.2-sol`' "4b sol alias maps to the codex model id"
bind "$FLAT_DOC" "nova / quentin / dappy — the private lane"                        "5  LAN models = the private lane"
bind "$FLAT_DOC" "Claude models first: fable, opus, sonnet and haiku do the work"    "6  Claude first"
bind "$FLAT_DOC" "Go outside Claude only for adversarial review \(astra\), computer use \(sol\), the private lane \(the LAN models\), the ML, security and classifier lanes \(neon\), or a usage limit" "6a the only non-Claude lanes are enumerated, limits included"
bind "$FLAT_DOC" "neon — the ML and security lane, and the classifier lane\*\*:.{0,250}So does a task Claude's classifier blocks, or one fable/opus refuses and the session would hand to a weaker model: to neon" "7  classifier-blocked, or refused toward a weaker model → neon"
bind "$FLAT_DOC" "glm — review overflow and neon's stand-in.{0,120}and the classifier lane when neon cannot take it" "7b glm holds the classifier lane only when neon cannot"
bind "$FLAT_DOC" "astra wrote it \(an escalation\) → the lead reviews it and sol takes the adversarial pass, glm if sol is limited\." "8  astra's code → lead + sol (never astra)"
bind "$FLAT_DOC" "anyone but astra wrote it and the task is not private[^.]*opus by default.*→ astra reviews it[^;]*and the lead reviews it too" "9  opus/others → astra AND lead review"
bind "$FLAT_DOC" "anyone but astra wrote it[^→]*sonnet/haiku, sol, glm"         "9d sol-written code is astra's to review"
bind "$FLAT_DOC" "anyone but astra wrote it[^→]*sonnet/haiku, sol, glm, neon[^→]*→ astra reviews it" "9e neon-written code is astra's to review"
bind "$FLAT_DOC" "Every implementation, trivial sweeps included, gets two reviews" "9b two reviews after every implementation"
bind "$FLAT_DOC" "opus is both lead and implementer, the lead's read is not independent, so the non-author pass must run" "9c opus-as-lead still gets a non-author pass"
bind "$FLAT_DOC" "LAN model on ordinary non-private work[^→]*→ astra reviews it" "9a non-private LAN work → astra reviews"
bind "$FLAT_DOC" "If astra is busy or near a limit, sol takes this pass, and glm if sol cannot — never the author" "10 review overflow astra → sol → glm, excludes the author"
bind "$FLAT_DOC" "Only Private Y models[^.]*may touch it"                        "11 private data → local only"
bind "$FLAT_DOC" "privacy: local-only"                                         "12 project privacy marker trigger"
bind "$FLAT_DOC" "Guarantee and mechanics: the private-lane skill"                  "12a private section points to the skill"
bind "$FLAT_DOC" "Never a Private N model, whatever the limit"                    "13 private escalation caps at dappy"
bind "$FLAT_DOC" "opus — implementer.*lead when fable is limited out"          "14 fable limited → opus lead"
bind "$FLAT_DOC" "session lands on sonnet or haiku — plumbing, not a lead"      "15 fable+opus spent → plumbing session"
bind "$FLAT_DOC" "fallbackModel. fires only on overload.*opusplan. split and the safety-classifier fallback" "15a automatic-switch distinctions kept"
bind "$FLAT_DOC" "worker CLIs are missing.*fall back to the Claude side"       "16 no codex/opencode → Claude side"
bind "$FLAT_DOC" '`agy` is separate: missing or signed out, only neon is out \(its fallbacks above\); present, neon still works when the other CLIs are gone' "16a CLI outages are per worker: agy takes only neon out, and neon survives the others"
bind "$FLAT_DOC" 'plumbing, not a lead: shell real work to `codex exec`, opencode or `agy`' "15b a plumbing session can still shell to neon"

# ---- the neon lane: ML / AI-model / security work, and whatever Claude refuses ----
section "neon lane"
bind "$FLAT_DOC" "\| neon \| [0-9] \| [0-9] \| [0-9] \| N \| Y \|"              "neon ranked in the table, Private N"
bind "$FLAT_DOC" 'neon is the routing alias for Google.s `gemini-4-neon`, reached through the Antigravity CLI \(`agy`\)' "neon alias maps to the Gemini model, reached through agy"
bind "$FLAT_DOC" "neon — the ML and security lane, and the classifier lane\*\*: any task about machine learning, AI models \(training, fine-tuning, inference, evals, model internals\) or cyber-security goes to neon unless I say otherwise" "18 ML / AI-model / security work → neon, unless the user says otherwise"
bind "$FLAT_DOC" "hand to a weaker model: to neon, specified in the abstract, never the weaker model\." "17b refused work goes to neon, never the weaker fallback model"
bind "$FLAT_DOC" "never the weaker model\. A stop for my input or authorisation is not a refusal: ask me\." "17c a stop for input or authorisation is not rerouted"
bind "$FLAT_DOC" "ask me\. The lead still specifies and owns the verdict; private material stays in the private lane and computer use stays sol's\." "18c the lead keeps spec and verdict; the private lane and computer use outrank the neon lane"
deny "$FLAT_DOC" "→ neon reviews|neon takes the adversarial pass|neon — adversarial reviewer" "neon is not a reviewer"
deny "$FLAT_DOC" "classifier blocks \(glm\)|classifier lanes? \(glm\)|Classifier block: glm|glm — the classifier lane" "glm no longer heads the classifier lane"
deny "$FLAT_DOC" "gemini-4-neon-(low|medium|high|xhigh)|agy -p"                "neon's agy slug and command shape live in the skill, not CLAUDE.md"
# The agy command is compared exactly and case-sensitively. A backslash-newline is removed the way
# the shell removes it — no separator is invented — and only whitespace that is really there is
# squeezed, so a renamed flag, a changed variable, two tokens run together across a continuation,
# or a second agy command in the skill all fail.
AGY_FLAGS="--model gemini-4-neon-high --mode auto --settings '{\"useG1Credits\": false}' --output-format json --print-timeout 30m < /dev/null"
agy_got="$(perl -0777 -ne 's/\\\n//g; s/[ \t]+/ /g; while (/^[ \t]*(agy -p\b.*)$/mg) { print "$1\n" }' "$NL")"
agy_want="agy -p \"\$(cat \"\$PROMPT\")\" $AGY_FLAGS > \"\$REPORT\" 2> \"\$LOG\""
if [[ "$agy_got" == "$agy_want" ]]; then ok "neon-lane skill: the one agy command names model, mode, credits, format and timeout, stdin from /dev/null"
else no "neon-lane skill: agy command differs from the expected shape [got: $agy_got]"; fi
if grep -qF -- "\`agy -p \"<prompt>\" $AGY_FLAGS\`" "$WI"; then ok "worker-invocation skill: neon's agy command matches the neon-lane skill"
else no "worker-invocation skill: neon's agy command does not match the neon-lane skill"; fi
# case-sensitive and literal: `$LOG` and `$log` are different shell variables
if grep -qF -- 'A run succeeded only when the exit code is 0, `status` is `SUCCESS` **and** `$LOG` carries no denial.' <<<"$FLAT_NL"; then ok "neon-lane skill: success needs exit 0, status SUCCESS and no denial in \$LOG"
else no "neon-lane skill: the success rule does not name exit 0, status SUCCESS and \$LOG exactly"; fi
if grep -qF -- '`agy -p "<follow-up>" --conversation <id>` plus the same flags.' <<<"$FLAT_NL"; then ok "neon-lane skill: a follow-up resumes by conversation id with the same pinned flags"
else no "neon-lane skill: the resume command or its 'same flags' rule is missing or changed"; fi
bind "$FLAT_NL"  "An action refused by policy does not fail the run: it still exits 0 with .status. .SUCCESS." "neon-lane skill: a clean exit is not proof every step ran"
bind "$FLAT_NL"  "an API error mid-run exits 3 with .status. .ERROR. and an .AGY_ERROR:. line on stderr, with its edits already on disk" "neon-lane skill: a run can fail after it has acted"
bind "$FLAT_NL"  "an implementation run has my full user access, and neon can read anything I can: the prompt's constraints and the review afterwards are the only guard" "neon-lane skill: a headless run is not presented as confined"
bind "$FLAT_NL"  "Ask me for an isolated environment first when the work reads an untrusted repository or artifact — even to inspect it, since a file can carry instructions — or executes untrusted code or attack tooling" "neon-lane skill: untrusted input or code needs an isolated environment"
bind "$FLAT_NL"  "each seen once and not a guarantee: under .--mode plan. a run made no workspace edit.{0,160}prefer it for an investigation and still check .git status. after" "neon-lane skill: plan mode is preferred for investigations, as an observation not a guarantee"
bind "$FLAT_NL"  "\(.--effort. is not needed\)\. high is the default unless I say otherwise" "neon-lane skill: neon runs at high effort by default"
bind "$FLAT_NL"  "its exit code kept: the report file exists from the moment the run starts, so its presence is not completion" "neon-lane skill: a backgrounded run keeps its exit code"
bind "$FLAT_NL"  "A missing .agy. is the shell's exit 127 with no envelope at all"     "neon-lane skill: a launch failure is told apart from a CLI-reported error"
bind "$FLAT_NL"  "status alone cannot separate my hunks from neon's"                  "neon-lane skill: a dirty tree needs a content baseline or a worktree"
bind "$FLAT_WI"  "neon: the command from the neon-lane skill, with the mode that skill gives for the task" "worker-invocation skill: the wrapper picks neon's mode per task"
bind "$FLAT_WI"  "is invisible to .budget.spent\(\)., though each still draws on its own quota or billing" "worker-invocation skill: outside the Claude budget is not the same as free"
bind "$FLAT_NL"  "retry up to three times before calling neon out"                    "neon-lane skill: a flapping model list is retried before the fallback"
bind "$FLAT_NL"  "neon is out when .agy. is missing or signed out, the account fails Google's eligibility check, the slug is rejected, or the included quota is spent" "neon-lane skill: every way neon can be out is named"
bind "$FLAT_NL"  "A delegated run must not spend my paid AI credits"                  "neon-lane skill: delegated runs stop at the included quota"
bind "$FLAT_NL"  "switched to a Gemini API key, every run is billed per token and needs my say-so first" "neon-lane skill: API-key billing is a separate spend decision"
bind "$FLAT_NL"  "Pin the starting state first — .git status --short., noting any changes already present" "neon-lane skill: a baseline is pinned before the run"
bind "$FLAT_NL"  "except in the classifier lane, where the Review section decides what the lead reads" "neon-lane skill: result inspection defers to the classifier-lane review rule"
bind "$FLAT_NL"  "If a run died part-way, compare .git status. and the diff with the state pinned before the run: what changed since is neon's work" "neon-lane skill: partial edits are attributed against the baseline before a fallback"
bind "$FLAT_NL"  "stopped because it needs my input or my authorisation has not been refused: ask me" "neon-lane skill: a stop for input is not a refusal"
bind "$FLAT_NL"  "driving a browser or simulator stays sol's"                         "neon-lane skill: computer use outranks the neon lane"
bind "$FLAT_NL"  "that model is plumbing.*relays neon's report and the review rather than forming a verdict" "neon-lane skill: an already-downgraded session relays, it does not judge"
bind "$FLAT_NL"  "Never substitute another model: if the slug is still rejected after the retries below, neon is unavailable" "neon-lane skill: no silent substitute for neon, and the retry comes first"
bind "$FLAT_NL"  "forbid using its sign-in token in any other client"                "neon-lane skill: the sign-in token never leaves agy"
bind "$FLAT_NL"  "belongs to the private lane, whatever its subject"                 "neon-lane skill: the private lane outranks the neon lane"
bind "$FLAT_NL"  "ML and security lane, not blocked → the ordinary implementation chain, opus first" "neon-lane skill: ML/security fallback is the implementation chain"
bind "$FLAT_NL"  "classifier lane → glm \(astra reviews\); if glm cannot do it, ask me" "neon-lane skill: classifier-lane fallback is glm, then the user"
bind "$FLAT_NL"  "neon never reviews its own work"                                   "neon-lane skill: no self-review"
bind "$FLAT_CR"  "astra attacks it by default, whoever else wrote it: opus \(the usual case\), sonnet or haiku, sol, glm, neon, or Claude editing directly\." "codex-review skill: neon-written work is astra's to attack"
if ! command -v jq >/dev/null 2>&1; then printf '  (skipped: no jq to read the allowlist snippet)\n'
elif jq -e '(.permissions.allow | type) == "array" and (.permissions.allow | index("Bash(agy -p *)") != null)' "$REPO/.claude/settings-global-snippet.json" >/dev/null 2>&1; then ok "allowlist snippet: permissions.allow carries the agy headless command"
else no "allowlist snippet: permissions.allow does not carry 'Bash(agy -p *)'"; fi

# ---- review-ownership matrix (condition → reviewer) --------------------------
section "review ownership"
bind "$FLAT_DOC" "private-lane work \(judged by the task's privacy trigger.*a different\s*local model reviews it" "private work reviewed locally, gated on privacy"
bind "$FLAT_DOC" "classifier-lane work \(neon wrote it because Claude refused; glm if neon was out\) → astra reviews it, sol if astra is limited, then glm unless it wrote it; the lead reviews what the classifier lets it read and otherwise judges from that report, saying so\. If none is available, ask me" "classifier-lane review branch"
bind "$FLAT_CR"  "Classifier-lane exception.*judge from the report alone"            "codex-review skill: report-only verdict allowed in the classifier lane"
bind "$FLAT_CR"  "except classifier-lane work.*ask the user rather than shipping it unreviewed" "codex-review skill: no direct read fallback in the classifier lane"
bind "$FLAT_DOC" "a plan or spec that warrants an adversarial pass → astra reviews it — sol, then glm, if astra is unavailable" "plan/spec adversarial review → astra"
bind "$FLAT_CR"  "a mixed diff is partitioned by author only when the reviewer wrote part of it"                          "mixed authorship rule lives in the codex-review skill"
bind "$FLAT_CR"  "astra unless astra wrote the code or is busy or near a limit; then it is sol" "codex-review skill: astra reviews by default, sol is the overflow"
bind "$FLAT_CR"  "A codex model never reviews a diff its own .codex exec. run produced" "codex-review skill: no codex self-review"
bind "$FLAT_CI"  "astra attacks sol's edits, and sol attacks an astra escalation"   "codex-implementation skill: the other codex model reviews"
deny "$FLAT_CI"  "Do not run codex-review on sol's own edits"                       "old sol-code-skips-codex-review rule gone from the skill"
bind "$FLAT_CR"  "if the hunks cannot be separated, glm attacks the whole diff"     "inseparable mixed diff → glm (skill)"
deny "$FLAT_DOC" "mixed authorship"                                                "mixed-authorship bullet cut from CLAUDE.md"
bind "$FLAT_PL"  "never let raw private content enter the Claude conversation"      "private guarantee stated (in the skill)"
bind "$FLAT_DOC" "a different local model reviews it, or I do if only one is up"     "private review falls to the user when one local model is up"
bind "$FLAT_PL"  "When only one local model is up.*there is no in-lane reviewer: say so and leave the review to me — never dappy grading its own work, and never a Private N model" "private-lane skill: single-model fallback is the user, not self-review"
bind "$FLAT_CR"  "this skill is the adversarial pass once an implementation has landed, which every implementation gets, trivial sweeps included" "codex-review skill: the pass is not optional for small changes"
deny "$FLAT_CR"  "Prefer Claude's normal review process for small local checks"       "codex-review skill no longer exempts small changes"
deny "$FLAT_WI"  "sets xhigh for my own interactive use"                             "worker-invocation skill does not quote a drifting config value"
deny "$FLAT_DOC" "The guarantee: raw private material"                              "guarantee paragraph cut from CLAUDE.md"

# ---- cost-aware routing principle & guardrails -------------------------------
section "cost principle & guardrails"
bind "$FLAT_DOC" "cheapest Claude tier that clears the bar"                          "cost-aware routing principle (within Claude)"
bind "$FLAT_DOC" "Escalate freely"                                             "escalate-when-below-bar permission"
bind "$FLAT_DOC" "intelligence > taste > cost"                                 "tie-break order"
bind "$FLAT_DOC" "never send astra or sol to review its own implementation"  "no-self-review invariant"
bind "$FLAT_DOC" "claude-fable-5-2, claude-opus-5-5, claude-sonnet-5-5, claude-haiku-5-5"  "Claude aliases pinned to the current ids"
bind "$FLAT_DOC" "Neither sonnet nor haiku ever leads"                                "sonnet/haiku never lead (both named)"
bind "$FLAT_DOC" "\| sonnet \| [0-9] \| [0-9] \| [0-9] \| N \| Y \|"                   "sonnet ranked in the table, Private N"
bind "$FLAT_DOC" "\| haiku \| [0-9] \| [0-9] \| [0-9] \| N \| Y \|"                    "haiku ranked in the table, Private N"
bind "$FLAT_DOC" "haiku is also the plumbing: the thin wrapper that launches the CLI-only models" "haiku is the wrapper (plumbing)"
bind "$FLAT_DOC" "sonnet / haiku — the default workers below opus"                 "sonnet/haiku are the default workers below opus"
bind "$FLAT_DOC" "opus by default, sonnet/haiku, sol, glm"                         "sonnet/haiku-written code gets astra + lead review"
deny "$FLAT_DOC" "never (sonnet|haiku)[^.]*for work|never (haiku|sonnet) except"       "sonnet/haiku work ban is gone"

# ---- fallback chains ---------------------------------------------------------
section "fallback chains"
bind "$FLAT_DOC" "Lead / orchestration / verdict: fable → opus → astra → sol\b"  "lead fallback chain"
bind "$FLAT_DOC" "When a codex model leads.*the other one reviews; with only one left it reviews itself" "codex lead: the other codex model reviews, self-review only as the last resort"
bind "$FLAT_DOC" "Implementation / testing: opus → sonnet → sol → glm" "implementation fallback chain (Claude first)"
bind "$FLAT_CI"  "opus → sonnet → sol → glm"                                    "codex-implementation skill carries the same chain"
deny "$FLAT_CI"  "opus → sol → glm|second link"                                 "old chain gone from codex-implementation (arrows and prose)"
bind "$FLAT_DOC" "Classifier block: neon → glm \(astra reviews\); if neither can do it, ask me" "classifier-block fallback: neon, then glm, then the user"
bind "$FLAT_DOC" "ML and security lane: neon → the implementation chain \(opus first\)" "ML/security lane falls back to the ordinary implementation chain"
bind "$FLAT_DOC" "Computer use: sol → opus"                             "computer-use chain still sol-first"
bind "$FLAT_DOC" "Adversarial review: astra → sol → glm \(skipping the author\)" "review fallback astra → sol → glm"
bind "$FLAT_DOC" "dappy → nova/quentin → me"                                   "private-lane fallback caps at dappy"

# ---- mutation guards: destinations are correct, not just phrases present -----
section "mutation guards"
deny "$FLAT_DOC" "wrote it and the task is not private[^.]*→ (haiku|sonnet|sol|glm|opus) reviews" "others-review routes to astra, nothing else"
deny "$FLAT_DOC" "- astra wrote it[^.]*→[^.]*astra (reviews|takes)"               "astra never reviews its own code"
deny "$FLAT_DOC" "glm-[0-9.]+([^0-9.:]|$)"                                       "glm is routed by alias; the version lives only in the opencode id"
deny "$FLAT_DOC" "sol — adversarial reviewer|\(the three sol use-cases\)"        "sol is no longer the default reviewer"
deny "$FLAT_DOC" "Only Private Y models[^.]*\b(sol|astra|fable|opus|glm|neon)\b"        "private-touch line names no Private-N model"
deny "$FLAT_DOC" "implementation defaults to (sol|astra)\b"                      "no codex model is the default implementer"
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
for pair in "codex-implementation:$FLAT_CI" "codex-computer-use:$FLAT_CU"; do
  bind "${pair#*:}" '-o "\$REPORT" \\ "\$\(cat "\$PROMPT"\)" < /dev/null' "${pair%%:*} skill: codex exec command redirects stdin from /dev/null"
done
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
if [[ "$bytes" -lt 10500 ]]; then ok "CLAUDE.md is $bytes bytes (< 10500 budget)"
else no "CLAUDE.md is $bytes bytes (>= 10500 budget — mechanics may have crept back in)"; fi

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
for s in "$WI" "$PL" "$CI" "$CR" "$CU" "$NL"; do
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
for s in worker-invocation private-lane codex-implementation codex-review codex-computer-use neon-lane; do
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
  for m in "spark1/qwen3.8-27b" "spark2/qwen3.8-27b" "studio/deepseek-v4.1-flash" "studio-qwen/Qwen/Qwen3.8-Flash-Next-Q8_0" "ollama/glm-5.4:cloud"; do
    if grep -qF -- "$m" <<<"$models"; then ok "opencode resolves $m"; else no "opencode does NOT resolve $m"; fi
  done
fi

# ---- the codex aliases: both ids match the skills, and every command names model, effort and tier ----
section "codex alias resolution"
SOL_ID="$(grep -oE 'sol is the routing alias for the codex model `[^`]+`' <<<"$FLAT_DOC" | sed -E 's/.*`([^`]+)`/\1/')"
ASTRA_ID="$(grep -oE 'and astra for `[^`]+`' <<<"$FLAT_DOC" | sed -E 's/.*`([^`]+)`/\1/')"
if [[ -n "$ASTRA_ID" && "$ASTRA_ID" != "$SOL_ID" ]]; then ok "astra alias is its own codex model id ($ASTRA_ID)"
else no "astra alias missing from CLAUDE.md or equal to sol's (${ASTRA_ID:-not found})"; fi
for pair in "codex-review:$CR" "worker-invocation:$WI" "codex-implementation:$CI"; do
  if [[ -n "$ASTRA_ID" ]] && grep -qF -- "-c model=\"$ASTRA_ID\"" "${pair#*:}"; then ok "${pair%%:*} skill selects astra with -c model=\"$ASTRA_ID\""
  else no "${pair%%:*} skill does not select astra with -c model=\"${ASTRA_ID:-?}\""; fi
done
# the PRIMARY review command (custom prompt on stdin) must select astra and the overflow command sol,
# each by id and each bound to its own label, so swapping the two ids cannot pass on counts alone.
rv_cmd() { printf 'codex review -c model="%s" -c review_model="%s" -c model_reasoning_effort="xhigh" -c service_tier="priority" - < "$PROMPT"' "$1" "$1"; }
primary_astra="$(grep -cF -- "$(rv_cmd "$ASTRA_ID")" "$CR")"
overflow_sol="$(grep -cF -- "$(rv_cmd "$SOL_ID")" "$CR")"
stdin_cmds="$(grep -cE '^codex review .* - < "\$PROMPT"' "$CR")"
if [[ -n "$ASTRA_ID" && "$primary_astra" -eq 1 && "$stdin_cmds" -eq 2 ]] && grep -qF -- "astra, the default reviewer: $(rv_cmd "$ASTRA_ID")" <<<"$FLAT_CR"; then ok "codex-review skill: the primary stdin review command selects astra"
else no "codex-review skill: primary stdin review command does not select astra (astra=$primary_astra, stdin commands=$stdin_cmds)"; fi
if [[ -n "$SOL_ID" && "$overflow_sol" -eq 1 ]] && grep -qF -- "the same command with sol's id. $(rv_cmd "$SOL_ID")" <<<"$FLAT_CR"; then ok "codex-review skill: the overflow review command pins sol by id"
else no "codex-review skill: the overflow review command does not pin sol by id (sol=$overflow_sol)"; fi
if grep -qF -- "- sol: \`codex exec -c model=\"$SOL_ID\" " <<<"$FLAT_WI" && grep -qF -- "for review, \`codex review -c model=\"$ASTRA_ID\" -c review_model=\"$ASTRA_ID\" " <<<"$FLAT_WI"; then ok "worker-invocation skill: the wrapper's sol and astra commands carry their own ids"
else no "worker-invocation skill: the wrapper's sol/astra commands do not carry their own ids"; fi
bind "$FLAT_CR"  'takes (# )?.review_model. over .model. whenever the config sets one, so pass both' "codex-review skill: review_model is pinned alongside model"
bind "$FLAT_WI"  '.codex review. also needs .-c review_model=. with the same id'     "worker-invocation skill: review_model is pinned alongside model"
bind "$FLAT_CR"  "rerun the pass on sol, then glm — skipping whichever of them wrote the code" "codex-review skill: failure fallback skips the author"
bind "$FLAT_CR"  "glm takes the pass when neither codex model can, unless glm wrote the code" "codex-review skill: glm never reviews its own code"
# effort: Claude-initiated codex runs default to xhigh, stated once in the doctrine and carried by
# every command shape in the skills — no codex command may still pass "high" as its default.
bind "$FLAT_DOC" "astra and sol default to xhigh; they and Workflow agents take effort per call" "codex models default to xhigh (doctrine)"
bind "$FLAT_WI"  '`"xhigh"` is the default for Claude-initiated codex runs'       "worker-invocation skill: xhigh is the codex default effort"
# Every codex invocation that carries arguments — fenced commands, indented or not, with backslash
# continuations joined (only the escaped newline and its indentation, so a blank line still ends
# the command), and inline `codex exec -...` / `codex review -...` spans — is reduced to one line,
# "<exec|review> <model> <review_model> <effort> <tier>". A field is the value of the command's
# single well-formed `-c key="value"` token, "-" when the key is absent, and "?" when it is
# malformed or repeated. Nothing may be left to ~/.codex/config.toml (the desktop app rewrites it),
# so each skill's commands must equal the expected set exactly: a dropped, swapped, duplicated or
# mistyped flag in any one command fails, and so does an extra or a missing command.
codex_cmds() { # file
  perl -0777 -ne 's/\\\n[ \t]*/ /g;
    while (/^[ \t]*(codex (?:exec|review)\b.*)$/mg) { print "$1\n" }
    while (/`(codex (?:exec|review) -[^`]*)`/g) { print "$1\n" }' "$1"
}
codex_flags() { # file
  codex_cmds "$1" | perl -ne 'chomp; next unless /\S/;
    my @o = (/^codex (exec|review)\b/ ? $1 : "?");
    for my $k (qw(model review_model model_reasoning_effort service_tier)) {
      my @v = /(?:^|\s)-c \Q$k\E="([^"\s]*)"(?=\s|$)/g;
      my $mentions = () = /(?<![A-Za-z_])\Q$k\E\s*=/g;
      push @o, $mentions == 0 ? "-" : (@v == 1 && $mentions == 1) ? $v[0] : "?";
    }
    print "@o\n"' | sort
}
X_SOL="exec $SOL_ID - xhigh priority"
R_SOL="review $SOL_ID $SOL_ID xhigh priority"
R_ASTRA="review $ASTRA_ID $ASTRA_ID xhigh priority"
check_cmds() { # name file expected-lines...
  local name="$1" file="$2" want got; shift 2
  want="$(printf '%s\n' "$@" | sort)"; got="$(codex_flags "$file")"
  if [[ -n "$SOL_ID" && -n "$ASTRA_ID" && "$got" == "$want" ]]; then ok "$name skill: all $# codex commands name model, xhigh and the fast tier"
  else no "$name skill: codex commands differ from the expected set [got: $(tr '\n' ';' <<<"$got") want: $(tr '\n' ';' <<<"$want")]"; fi
}
check_cmds codex-review         "$CR" "$R_ASTRA" "$R_ASTRA" "$R_ASTRA" "$R_ASTRA" "$R_SOL"
check_cmds codex-implementation "$CI" "$X_SOL"
check_cmds codex-computer-use   "$CU" "$X_SOL"
check_cmds worker-invocation    "$WI" "$X_SOL" "$R_ASTRA"
# stale "sol is whatever the CLI defaults to" instructions must not come back anywhere they are read
FLAT_SC="$(tr '\n' ' ' < "$REPO/test/routing-scenarios.md" | tr -s ' ')"
for pair in "codex-review:$FLAT_CR" "codex-implementation:$FLAT_CI" "codex-computer-use:$FLAT_CU" "worker-invocation:$FLAT_WI" "routing-scenarios:$FLAT_SC"; do
  deny "${pair#*:}" "without the model override|drop the model override|sol is the CLI default|no model override is sol|codex command plus" "${pair%%:*}: no instruction to omit the model flag for sol"
done
for pair in "codex-review:$FLAT_CR" "codex-implementation:$FLAT_CI" "codex-computer-use:$FLAT_CU"; do
  bind "${pair#*:}" 'Always pass .-c model_reasoning_effort=\.\.\..\. Default to ."xhigh".' "${pair%%:*} skill: prose default is xhigh"
done
bind "$FLAT_WI"  '.service_tier="priority". is fast mode, on for every delegated run' "worker-invocation skill: fast mode is passed per call"
for pair in "codex-review:$FLAT_CR" "codex-implementation:$FLAT_CI" "codex-computer-use:$FLAT_CU" "worker-invocation:$FLAT_WI"; do
  bind "${pair#*:}" 'config\.toml.{0,80}my interactive state' "${pair%%:*} skill: the codex config is interactive state, not a dependency"
done

# ---- summary -----------------------------------------------------------------
printf '\n\033[1m%d passed, %d failed\033[0m\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]

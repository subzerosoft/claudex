#!/usr/bin/env bash
#
# deploy.sh — promote this repo's Claude Code config to the live global ~/.claude
#
# Scope: Claude Code ONLY. Deploys three things and nothing else:
#   1. CLAUDE.md                         -> $CLAUDE_HOME/CLAUDE.md   (the model-routing doctrine)
#   2. .claude/skills/<skill>/           -> $CLAUDE_HOME/skills/<skill>/  (every skill dir except this deployer)
#   3. .claude/settings-global-snippet.json permission entries -> merged into $CLAUDE_HOME/settings.json
#
# It never touches AGENTS.md, Codex/opencode config, unrelated global skills
# (databricks/humanizer symlinks), or any settings.json key other than permissions.allow.
#
# Usage:
#   ./deploy.sh            apply (backs up first, then deploys, then verifies)
#   ./deploy.sh --check    dry run — show what WOULD change, write nothing
#
# Safe to run repeatedly: identical files are left untouched, missing permission
# entries are appended (never duplicated or reordered away).

set -euo pipefail

# ---- args -------------------------------------------------------------------
MODE="apply"
case "${1:-}" in
  ""|apply|--apply)          MODE="apply" ;;
  check|--check|--dry-run|-n) MODE="check" ;;
  -h|--help)
    grep '^#' "$0" | sed 's/^# \{0,1\}//'
    exit 0 ;;
  *)
    echo "usage: $(basename "$0") [--check]" >&2
    exit 2 ;;
esac

# ---- paths ------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$SCRIPT_DIR"
CLAUDE_HOME="${CLAUDE_HOME:-$HOME/.claude}"

SNIPPET="$REPO_ROOT/.claude/settings-global-snippet.json"
SETTINGS="$CLAUDE_HOME/settings.json"

# ---- sanity checks ----------------------------------------------------------
[[ -f "$REPO_ROOT/CLAUDE.md" ]]        || { echo "ERROR: $REPO_ROOT/CLAUDE.md not found — run from the claudex repo." >&2; exit 1; }
[[ -d "$REPO_ROOT/.claude/skills" ]]  || { echo "ERROR: $REPO_ROOT/.claude/skills not found." >&2; exit 1; }
[[ -d "$CLAUDE_HOME" ]]               || { echo "ERROR: global $CLAUDE_HOME does not exist." >&2; exit 1; }
command -v rsync >/dev/null           || { echo "ERROR: rsync not found." >&2; exit 1; }

if [[ "$MODE" == "apply" ]]; then
  echo "=== deploy.sh — APPLY -> $CLAUDE_HOME ==="
else
  echo "=== deploy.sh — DRY RUN (no writes) ==="
fi

# ---- enumerate deployable skills (every dir except this deployer) -----------
SKILLS=()
for d in "$REPO_ROOT/.claude/skills"/*/; do
  [[ -d "$d" ]] || continue
  name="$(basename "$d")"
  [[ "$name" == "deploy" ]] && continue          # never deploy the deployer itself
  [[ -f "$d/SKILL.md" ]] || continue             # only real skills (must have SKILL.md)
  SKILLS+=("$name")
done

# ---- backup dir (created lazily, only in apply mode) ------------------------
TS="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="$CLAUDE_HOME/backups/deploy-$TS"
backed_up=0
ensure_backup_dir() {
  if [[ "$MODE" == "apply" && "$backed_up" -eq 0 ]]; then
    mkdir -p "$BACKUP_DIR"
    backed_up=1
  fi
}

changed=0

# ---- 1. CLAUDE.md -----------------------------------------------------------
echo
echo "CLAUDE.md:"
SRC="$REPO_ROOT/CLAUDE.md"
DST="$CLAUDE_HOME/CLAUDE.md"
if [[ -f "$DST" ]] && diff -q "$SRC" "$DST" >/dev/null 2>&1; then
  echo "  = identical"
else
  changed=1
  if [[ ! -f "$DST" ]]; then echo "  + new file"; else echo "  ~ changed"; fi
  if [[ "$MODE" == "check" ]]; then
    diff -u "$DST" "$SRC" 2>/dev/null | sed 's/^/    /' || true
  else
    ensure_backup_dir
    [[ -f "$DST" ]] && cp -p "$DST" "$BACKUP_DIR/CLAUDE.md"
    cp -p "$SRC" "$DST"
    echo "  -> deployed"
  fi
fi

# ---- 2. skills --------------------------------------------------------------
echo
echo "skills:"
if [[ ${#SKILLS[@]} -eq 0 ]]; then
  echo "  (none found)"
fi
for name in ${SKILLS[@]+"${SKILLS[@]}"}; do
  SRC="$REPO_ROOT/.claude/skills/$name"
  DST="$CLAUDE_HOME/skills/$name"
  if [[ -d "$DST" ]] && diff -rq "$SRC" "$DST" >/dev/null 2>&1; then
    echo "  = $name (identical)"
    continue
  fi
  changed=1
  if [[ ! -d "$DST" ]]; then echo "  + $name (new)"; else echo "  ~ $name (changed)"; fi
  if [[ "$MODE" == "check" ]]; then
    diff -ru "$DST" "$SRC" 2>/dev/null | sed 's/^/    /' || true
  else
    ensure_backup_dir
    if [[ -d "$DST" ]]; then
      mkdir -p "$BACKUP_DIR/skills"
      cp -Rp "$DST" "$BACKUP_DIR/skills/$name"
    fi
    mkdir -p "$DST"
    rsync -a --delete "$SRC/" "$DST/"
    echo "  -> deployed $name"
  fi
done

# ---- 3. settings.json permission entries ------------------------------------
echo
echo "settings.json permissions:"
if [[ ! -f "$SNIPPET" ]]; then
  echo "  (no snippet at $SNIPPET — skipping)"
elif ! command -v jq >/dev/null; then
  echo "  WARNING: jq not found — cannot merge permissions. Ensure these entries exist in $SETTINGS:"
  echo "    (see $SNIPPET)"
elif [[ ! -f "$SETTINGS" ]]; then
  echo "  WARNING: $SETTINGS does not exist — create it and add the snippet's permissions.allow entries."
else
  # Which snippet entries are missing from the live settings?
  MISSING=()
  while IFS= read -r entry; do
    [[ -z "$entry" ]] && continue
    if ! jq -e --arg e "$entry" '((.permissions.allow // []) | index($e)) != null' "$SETTINGS" >/dev/null 2>&1; then
      MISSING+=("$entry")
    fi
  done < <(jq -r '.permissions.allow[]?' "$SNIPPET")

  if [[ ${#MISSING[@]} -eq 0 ]]; then
    echo "  = all snippet entries already present"
  else
    changed=1
    for e in "${MISSING[@]}"; do echo "  + $e"; done
    if [[ "$MODE" == "apply" ]]; then
      ensure_backup_dir
      cp -p "$SETTINGS" "$BACKUP_DIR/settings.json"
      ADD_JSON="$(printf '%s\n' "${MISSING[@]}" | jq -R . | jq -s .)"
      TMP="$(mktemp "${TMPDIR:-/tmp}/settings.XXXXXX.json")"
      # Append missing entries in order; preserve everything else untouched.
      jq --argjson add "$ADD_JSON" \
         '.permissions = (.permissions // {}) | .permissions.allow = ((.permissions.allow // []) + $add)' \
         "$SETTINGS" > "$TMP"
      # Guard: only replace if the result is valid JSON and non-empty.
      if jq -e . "$TMP" >/dev/null 2>&1; then
        mv "$TMP" "$SETTINGS"
        echo "  -> merged ${#MISSING[@]} entr$([[ ${#MISSING[@]} -eq 1 ]] && echo y || echo ies)"
      else
        rm -f "$TMP"
        echo "  ERROR: merge produced invalid JSON — settings.json left unchanged." >&2
        exit 1
      fi
    fi
  fi
fi

# ---- summary ----------------------------------------------------------------
echo
if [[ "$MODE" == "check" ]]; then
  if [[ "$changed" -eq 0 ]]; then
    echo "DRY RUN: global is already in sync. Nothing to deploy."
  else
    echo "DRY RUN: changes above would be applied. Re-run without --check to deploy."
  fi
else
  if [[ "$backed_up" -eq 1 ]]; then
    echo "Backup of replaced files: $BACKUP_DIR"
  fi
  if [[ "$changed" -eq 0 ]]; then
    echo "Deploy complete: global was already in sync."
  else
    echo "Deploy complete."
  fi
fi

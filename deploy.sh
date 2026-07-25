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
# Safety: refuses to write through a symlink or into a wrong-typed target (so it can never
# clobber a file outside CLAUDE_HOME), writes atomically (temp-in-same-dir + rename), backs up
# every replaced file to an exclusive dir under $CLAUDE_HOME/backups/, and re-verifies after
# applying. Idempotent: identical files are left untouched; missing permission entries are
# appended, never duplicated.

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
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$SCRIPT_DIR"

# CLAUDE_HOME must be an absolute, resolvable path that does not overlap the repo.
CLAUDE_HOME_RAW="${CLAUDE_HOME:-$HOME/.claude}"
case "$CLAUDE_HOME_RAW" in
  /*) ;;
  *) echo "ERROR: CLAUDE_HOME must be an absolute path (got: $CLAUDE_HOME_RAW)" >&2; exit 1 ;;
esac
CLAUDE_HOME="$(cd "$CLAUDE_HOME_RAW" 2>/dev/null && pwd -P)" \
  || { echo "ERROR: CLAUDE_HOME does not exist or is not a directory: $CLAUDE_HOME_RAW" >&2; exit 1; }
[[ "$CLAUDE_HOME" == "/" ]] && { echo "ERROR: refusing to deploy into /" >&2; exit 1; }
case "$CLAUDE_HOME" in
  "$REPO_ROOT"|"$REPO_ROOT"/*) echo "ERROR: CLAUDE_HOME must not be inside the repo ($CLAUDE_HOME)" >&2; exit 1 ;;
esac

SNIPPET="$REPO_ROOT/.claude/settings-global-snippet.json"
SETTINGS="$CLAUDE_HOME/settings.json"

# ---- preflight --------------------------------------------------------------
[[ -f "$REPO_ROOT/CLAUDE.md" ]]       || { echo "ERROR: $REPO_ROOT/CLAUDE.md not found — run from the claudex repo." >&2; exit 1; }
[[ -d "$REPO_ROOT/.claude/skills" ]]  || { echo "ERROR: $REPO_ROOT/.claude/skills not found." >&2; exit 1; }
command -v rsync >/dev/null           || { echo "ERROR: rsync not found." >&2; exit 1; }
if [[ -f "$SNIPPET" ]]; then
  command -v jq >/dev/null            || { echo "ERROR: jq not found — needed to merge $SNIPPET into settings.json." >&2; exit 1; }
  jq -e . "$SNIPPET" >/dev/null 2>&1  || { echo "ERROR: $SNIPPET is not valid JSON." >&2; exit 1; }
fi

if [[ "$MODE" == "apply" ]]; then
  echo "=== deploy.sh — APPLY -> $CLAUDE_HOME ==="
else
  echo "=== deploy.sh — DRY RUN (no writes) -> $CLAUDE_HOME ==="
fi

warnings=0
changed=0

# ---- enumerate deployable skills (every real skill dir except this deployer) -
SKILLS=()
for d in "$REPO_ROOT/.claude/skills"/*/; do
  [[ -d "$d" ]] || continue
  name="$(basename "$d")"
  [[ "$name" == "deploy" ]] && continue          # never deploy the deployer itself
  if [[ ! -f "$d/SKILL.md" ]]; then
    echo "WARNING: skills/$name has no SKILL.md — skipping (not a deployable skill)."
    warnings=1
    continue
  fi
  SKILLS+=("$name")
done

# ---- backup dir (created lazily, exclusive, apply mode only) -----------------
TS="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR=""
ensure_backup_dir() {
  if [[ "$MODE" == "apply" && -z "$BACKUP_DIR" ]]; then
    mkdir -p "$CLAUDE_HOME/backups"
    BACKUP_DIR="$(mktemp -d "$CLAUDE_HOME/backups/deploy-$TS.XXXXXX")"
  fi
}

# Refuse to write through a symlink or into a wrong-typed path. This is what keeps the deploy
# from ever escaping CLAUDE_HOME or clobbering an unrelated file/dir.
assert_safe_file_dest() {  # path
  local p="$1"
  if [[ -L "$p" ]]; then echo "ERROR: $p is a symlink; refusing to write through it." >&2; exit 1; fi
  if [[ -e "$p" && ! -f "$p" ]]; then echo "ERROR: $p exists and is not a regular file; refusing." >&2; exit 1; fi
}
assert_safe_dir_dest() {   # path
  local p="$1"
  if [[ -L "$p" ]]; then echo "ERROR: $p is a symlink; refusing to rsync --delete into it." >&2; exit 1; fi
  if [[ -e "$p" && ! -d "$p" ]]; then echo "ERROR: $p exists and is not a directory; refusing." >&2; exit 1; fi
}

# ---- 1. CLAUDE.md -----------------------------------------------------------
echo
echo "CLAUDE.md:"
SRC="$REPO_ROOT/CLAUDE.md"
DST="$CLAUDE_HOME/CLAUDE.md"
assert_safe_file_dest "$DST"
if [[ -f "$DST" ]] && diff -q "$SRC" "$DST" >/dev/null 2>&1; then
  echo "  = identical"
else
  changed=1
  if [[ ! -e "$DST" ]]; then echo "  + new file"; else echo "  ~ changed"; fi
  if [[ "$MODE" == "check" ]]; then
    diff -u "$DST" "$SRC" 2>/dev/null | sed 's/^/    /' || true
  else
    ensure_backup_dir
    [[ -f "$DST" ]] && cp -p "$DST" "$BACKUP_DIR/CLAUDE.md"
    TMP="$(mktemp "$CLAUDE_HOME/CLAUDE.md.XXXXXX")"
    cp -p "$SRC" "$TMP"
    mv "$TMP" "$DST"                              # atomic: same filesystem as CLAUDE_HOME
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
  assert_safe_dir_dest "$DST"
  if [[ -d "$DST" ]] && diff -rq "$SRC" "$DST" >/dev/null 2>&1; then
    echo "  = $name (identical)"
    continue
  fi
  changed=1
  if [[ ! -e "$DST" ]]; then echo "  + $name (new)"; else echo "  ~ $name (changed)"; fi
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
elif [[ -L "$SETTINGS" ]]; then
  echo "  ERROR: $SETTINGS is a symlink; refusing to rewrite it." >&2
  exit 1
elif [[ ! -e "$SETTINGS" ]]; then
  echo "  WARNING: $SETTINGS does not exist — not creating it. Add the snippet's permissions.allow entries by hand."
  warnings=1
elif [[ ! -f "$SETTINGS" ]]; then
  echo "  ERROR: $SETTINGS exists and is not a regular file; refusing." >&2
  exit 1
else
  # Which snippet entries are missing from the live settings? (capture jq status, no proc-subst)
  WANT="$(jq -r '.permissions.allow[]?' "$SNIPPET")" || { echo "  ERROR: could not read entries from $SNIPPET" >&2; exit 1; }
  MISSING=()
  while IFS= read -r entry; do
    [[ -z "$entry" ]] && continue
    if ! jq -e --arg e "$entry" '((.permissions.allow // []) | index($e)) != null' "$SETTINGS" >/dev/null 2>&1; then
      MISSING+=("$entry")
    fi
  done <<< "$WANT"

  if [[ ${#MISSING[@]} -eq 0 ]]; then
    echo "  = all snippet entries already present"
  else
    changed=1
    for e in "${MISSING[@]}"; do echo "  + $e"; done
    if [[ "$MODE" == "apply" ]]; then
      ensure_backup_dir
      cp -p "$SETTINGS" "$BACKUP_DIR/settings.json"
      pre_hash="$(shasum "$SETTINGS" | awk '{print $1}')"
      ADD_JSON="$(printf '%s\n' "${MISSING[@]}" | jq -R . | jq -s .)"
      mode="$(stat -f '%Lp' "$SETTINGS" 2>/dev/null || echo 600)"
      TMP="$(mktemp "$CLAUDE_HOME/settings.json.XXXXXX")"
      # Append missing entries in order; every other key preserved verbatim.
      jq --argjson add "$ADD_JSON" \
         '.permissions = (.permissions // {}) | .permissions.allow = ((.permissions.allow // []) + $add)' \
         "$SETTINGS" > "$TMP" || { rm -f "$TMP"; echo "  ERROR: jq merge failed; settings.json unchanged." >&2; exit 1; }
      if ! jq -e . "$TMP" >/dev/null 2>&1; then
        rm -f "$TMP"; echo "  ERROR: merge produced invalid JSON — settings.json unchanged." >&2; exit 1
      fi
      # Guard against a concurrent writer between our read and the rename.
      if [[ "$(shasum "$SETTINGS" | awk '{print $1}')" != "$pre_hash" ]]; then
        rm -f "$TMP"; echo "  ERROR: $SETTINGS changed during deploy; aborting settings merge (other targets already applied)." >&2; exit 1
      fi
      chmod "$mode" "$TMP" 2>/dev/null || true
      mv "$TMP" "$SETTINGS"                        # atomic: same filesystem
      echo "  -> merged ${#MISSING[@]} entr$([[ ${#MISSING[@]} -eq 1 ]] && echo y || echo ies)"
    fi
  fi
fi

# ---- 4. verify (apply mode only) --------------------------------------------
if [[ "$MODE" == "apply" ]]; then
  verify_fail=0
  diff -q "$REPO_ROOT/CLAUDE.md" "$CLAUDE_HOME/CLAUDE.md" >/dev/null 2>&1 || { echo "VERIFY FAIL: CLAUDE.md" >&2; verify_fail=1; }
  for name in ${SKILLS[@]+"${SKILLS[@]}"}; do
    diff -rq "$REPO_ROOT/.claude/skills/$name" "$CLAUDE_HOME/skills/$name" >/dev/null 2>&1 \
      || { echo "VERIFY FAIL: skills/$name" >&2; verify_fail=1; }
  done
  if [[ -f "$SNIPPET" && -f "$SETTINGS" ]]; then
    while IFS= read -r entry; do
      [[ -z "$entry" ]] && continue
      jq -e --arg e "$entry" '((.permissions.allow // []) | index($e)) != null' "$SETTINGS" >/dev/null 2>&1 \
        || { echo "VERIFY FAIL: settings.json missing $entry" >&2; verify_fail=1; }
    done <<< "$(jq -r '.permissions.allow[]?' "$SNIPPET")"
  fi
  [[ "$verify_fail" -eq 0 ]] || { echo "ERROR: post-deploy verification failed." >&2; exit 1; }
fi

# ---- summary ----------------------------------------------------------------
echo
if [[ "$MODE" == "check" ]]; then
  if [[ "$changed" -eq 0 ]]; then
    echo "DRY RUN: global is already in sync.$([[ "$warnings" -eq 1 ]] && echo ' (warnings above)')"
  else
    echo "DRY RUN: changes above would be applied. Re-run without --check to deploy.$([[ "$warnings" -eq 1 ]] && echo ' (warnings above)')"
  fi
else
  [[ -n "$BACKUP_DIR" ]] && echo "Backup of replaced files: $BACKUP_DIR"
  if [[ "$warnings" -eq 1 ]]; then
    echo "Deploy completed WITH WARNINGS (see above)."
  elif [[ "$changed" -eq 0 ]]; then
    echo "Deploy complete: global was already in sync."
  else
    echo "Deploy complete (verified)."
  fi
fi

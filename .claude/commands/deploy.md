---
description: Deploy this repo's Claude Code config (CLAUDE.md + codex skills + permissions) to global ~/.claude
argument-hint: "[check]"
---

Deploy this repo's Claude Code configuration to the live global `~/.claude` on this machine.

The mechanical work lives in `deploy.sh` at the repo root. It is scoped to **Claude Code only** —
it deploys `CLAUDE.md`, every skill under `.claude/skills/` (except the deployer), and the
`permissions.allow` entries from `.claude/settings-global-snippet.json`. It backs up any replaced
file under `~/.claude/backups/deploy-<timestamp>/` before writing, and it is idempotent.

Arguments: `$ARGUMENTS`

Steps:

1. If `$ARGUMENTS` contains `check`, run a dry run and stop after reporting:
   `bash deploy.sh --check`
2. Otherwise, run the deploy: `bash deploy.sh`
3. Read the script's output and report back concisely: which of CLAUDE.md / skills / permissions
   actually changed, and the backup directory path if one was created. If nothing changed, say the
   global config was already in sync.
4. If the script exits non-zero, surface the error verbatim and do not claim success.

Do not edit `~/.claude/settings.json` by hand — the script merges only the missing permission
entries and leaves every other key untouched. If you think something beyond the three deployed
artifacts needs to change globally, stop and ask first.

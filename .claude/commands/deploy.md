---
description: Deploy this repo's Claude Code config (CLAUDE.md + codex skills + permissions) to global ~/.claude
argument-hint: "[check]"
---

Deploy this repo's Claude Code configuration to the live global `~/.claude` on this machine.

The mechanical work lives in `deploy.sh` at the repo root. It is scoped to **Claude Code only** —
it deploys `CLAUDE.md`, every skill under `.claude/skills/` (except the deployer), and the
`permissions.allow` entries from `.claude/settings-global-snippet.json`. It refuses to write
through a symlink or wrong-typed target, writes atomically, backs up replaced files under
`~/.claude/backups/deploy-<timestamp>/`, and re-verifies after applying. It is idempotent.

Run the script, passing the slash-command argument through **verbatim** — do not interpret it
yourself. The script validates its own argument: empty means apply, `check` (or `--check`) means
dry run, and anything else exits non-zero without writing.

```bash
bash "$CLAUDE_PROJECT_DIR/deploy.sh" $ARGUMENTS
```

If `$CLAUDE_PROJECT_DIR` is unset, run `bash deploy.sh $ARGUMENTS` from the repo root instead.

Then report back concisely: which of CLAUDE.md / skills / permissions actually changed, and the
backup directory path if one was created. If the script exits non-zero, surface its error verbatim
and do **not** claim success — in particular, if it refused because of a symlinked or wrong-typed
target in `~/.claude`, relay that so the user can fix it. If nothing changed, say the global config
was already in sync.

Do not edit `~/.claude/settings.json` by hand and do not work around a refusal by copying files
yourself — the script's guards exist to prevent clobbering data outside the three intended targets.
If something beyond those three artifacts needs to change globally, stop and ask first.

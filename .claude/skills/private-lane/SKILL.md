---
name: private-lane
description: How to execute a task on the local models (nova/quentin/dappy) without private material reaching Anthropic. The private-lane mechanics — redirect opencode stdout to a log and never read it, have the worker write a sanitised report to a file outside the repo, scrub it for emails and phone numbers, verify only by file names and counts, and run local cross-review. Load this when a task is private; the trigger and the routing decision are in CLAUDE.md.
---

# Running the private lane

When a task is private (the triggers are in `~/.claude/CLAUDE.md`), only the Private Y models —
nova, quentin, dappy — may touch the material, and the lead must never let raw private content
enter the Claude conversation. That is the guarantee; this skill is the procedure that makes it true.

## Why raw stdout is the hazard

`opencode run`'s stdout echoes the worker's tool calls, including the contents of files it writes and
diff previews, so raw stdout is never sanitised. Tested 2026-09-13: dappy's own final report was
clean, but its raw stdout carried eight data rows from a file diff, and a 12-character peek at those
lines was enough to leak names. So the lead (and any haiku wrapper) must never read the raw stdout,
not even a preview.

## Procedure

1. **Redirect stdout to a log and never read it.** Run the worker as
   `opencode run --auto -m <local model id> "<prompt>" < /dev/null > "$LOG" 2>&1` and treat `$LOG` as
   radioactive — never `cat`/`head`/`tail` it, never grep it for content.
2. **Have the worker write a sanitised report to a named file outside the repo.** Instruct the worker
   that its final report must contain what changed and why, test results and open questions, with no
   file contents, secrets, names, emails or phone numbers quoted — and to write it to a path you give
   it under the scratchpad (outside the private repo). The lead reads only that file.
3. **Scrub the report before reading it.** Pass it through a regex scrubber for emails and phone
   numbers first — belt and braces. The scrubber cannot catch names, so the worker's discipline is
   the real boundary; the scrub is a backstop, not the guarantee.
4. **Verify by names and counts only, never contents.** `git status --short`, `ls`, `wc -l`, and the
   summary lines of the test run (`grep -E '^(Ran |OK|FAILED)'`). Confirm files exist and row counts
   are sane; never open a private file to check it.
5. **Cross-review locally.** Review is a different local model than wrote the code, keeping the
   no-self-review rule inside the lane — dappy reviews what nova/quentin wrote, nova or quentin
   reviews what dappy wrote — prompted to attack, not summarise, and writing its findings to its own
   sanitised report file. The lead reads the reviewer's report (scrubbed) and owns the verdict on that
   evidence. If I want to see the diff myself, I review it; the lead never does.
   When only one local model is up (the sparks offline, dappy alone), there is no in-lane reviewer:
   say so and leave the review to me — never dappy grading its own work, and never a Private N model.

## Roles and limits inside the lane

- Implementation: dappy for anything needing judgement, nova/quentin for mechanical work (dappy
  takes both when the sparks are down — `curl http://<host>/v1/models` shows whether a host is up).
- Escalation stops at dappy — the standing "rerun with a smarter model" permission does not apply,
  because every smarter model is Private N. If dappy can't do it, split the task smaller or ask me;
  never promote it out of the lane (dappy → nova/quentin → me, never a Private N model).
- Computer use: none of the local models are set up for it, so there is no private computer-use
  option — ask me rather than routing to a codex model or opus.
- Any Claude subagent or haiku wrapper used in the lane is Anthropic-hosted like the lead: it gets
  the abstract task and relays the worker's report file, never the private files, the diff, or the
  raw stdout. The lead specifies in the abstract and judges sanitised reports only.

## What this buys, honestly

The worker's context — the files it reads, its reasoning, the inference — stays on the LAN. The task
description and the sanitised report still pass through Anthropic. If even that is too much for a
given project, don't open Claude Code on it — run opencode against dappy directly.

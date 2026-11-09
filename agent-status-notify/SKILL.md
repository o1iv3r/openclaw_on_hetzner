---
name: agent-status-notify
description: Set up (or remove) desktop notifications and a cross-session status line for Claude Code on Linux, so you know when an agent needs input or is done. Use when the user asks for agent notifications, a status overview, or to uninstall them.
---

# Agent status & notifications (local)

Gives every Claude Code session on this machine:
- a desktop notification (`notify-send`) when Claude needs permission/input (urgent, stays on screen) or finishes a turn,
- a status line listing all sessions by project folder: `pypareto ⏳ working   grocery-app 🔔 needs you`.

Mechanism: `Notification`, `Stop` and `UserPromptSubmit` hooks run `notify.sh`, which writes
`~/.cache/claude-status/<project>` and fires the notification; `status.sh` renders those files as the status line.

## Install

1. Check dependencies: `command -v jq notify-send`. If missing, tell the user to run
   `sudo apt install jq libnotify-bin` (needs sudo — don't run it yourself).
2. If `~/.claude/settings.json` already has a `statusLine` that isn't ours, tell the user it will be
   replaced (a timestamped backup is made) and ask before continuing.
3. Run `bash <this skill's dir>/scripts/install.sh`.
   It copies the scripts to `~/.claude/status-notify/`, backs up settings.json, and merges the hooks
   in idempotently (other hooks are kept).
4. Tell the user to restart running sessions and check with `/hooks`. Optionally send a test:
   `notify-send "Claude · test" "Notifications work"`.

## Uninstall

Run `bash <this skill's dir>/scripts/install.sh --uninstall`, or `~/.claude/status-notify/` must be
removed and the hook entries pointing at it deleted from settings.json.

## Tweaks the user may ask for

Edit the installed copies in `~/.claude/status-notify/` (not the skill's source):
- No popup on every finished turn → remove the `notify` line in the `Stop` branch of `notify.sh`.
- Two sessions in the same repo → key the status file by `"$proj-${session_id:0:4}"`
  (`session_id=$(jq -r .session_id <<<"$input")`).
- Status line only redraws when its own session updates; for a live view suggest
  `watch -n1 'grep -H . ~/.cache/claude-status/*'` in a spare terminal.
- Stale entries older than 12h are cleaned automatically by `status.sh`.

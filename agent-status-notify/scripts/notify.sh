#!/usr/bin/env bash
# Claude Code hook: desktop notification + per-project status file.
# Wired to the Notification, Stop and UserPromptSubmit events.
input=$(cat)
event=$(jq -r '.hook_event_name // empty' <<<"$input")
proj=$(basename "$(jq -r '.cwd // "unknown"' <<<"$input")")
msg=$(jq -r '.message // empty' <<<"$input")
dir="${XDG_CACHE_HOME:-$HOME/.cache}/claude-status"
mkdir -p "$dir"

notify() { command -v notify-send >/dev/null && notify-send "$@" 2>/dev/null; }

case "$event" in
  UserPromptSubmit) echo "⏳ working"   > "$dir/$proj" ;;
  Stop)             echo "✅ done"      > "$dir/$proj"
                    notify -i dialog-information "Claude · $proj" "Finished" ;;
  Notification)     echo "🔔 needs you" > "$dir/$proj"
                    notify -u critical -i dialog-warning "Claude · $proj" "${msg:-Waiting for your input}" ;;
esac
exit 0

#!/usr/bin/env bash
# Installs the status/notify hooks into ~/.claude/settings.json.
# Idempotent: re-running replaces its own entries and leaves everything else alone.
#   install.sh             install
#   install.sh --uninstall remove the hooks and status line again
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/.claude/status-notify"
SETTINGS="$HOME/.claude/settings.json"
NOTIFY="$DEST/notify.sh"
STATUS="$DEST/status.sh"

command -v jq >/dev/null || { echo "jq is missing: sudo apt install jq"; exit 1; }
command -v notify-send >/dev/null || echo "warning: notify-send missing (sudo apt install libnotify-bin) - status line still works"

mkdir -p "$HOME/.claude"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
cp "$SETTINGS" "$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"

# Drop any hook entries that point at our script (keeps other hooks intact).
strip='
  def strip($cmd):
    if .hooks then
      .hooks |= with_entries(
        .value |= map(select(([.hooks[]?.command] | index($cmd)) | not))
        | select(.value | length > 0))
      | if .hooks == {} then del(.hooks) else . end
    else . end;
  strip($notify)
  | if (.statusLine.command? == $status) then del(.statusLine) else . end'

if [ "${1:-}" = "--uninstall" ]; then
  jq --arg notify "$NOTIFY" --arg status "$STATUS" "$strip" "$SETTINGS" > "$SETTINGS.tmp"
  mv "$SETTINGS.tmp" "$SETTINGS"
  rm -rf "$DEST"
  echo "Removed. Restart your Claude Code sessions."
  exit 0
fi

mkdir -p "$DEST"
cp "$SRC/notify.sh" "$SRC/status.sh" "$DEST/"
chmod +x "$NOTIFY" "$STATUS"

existing_status=$(jq -r '.statusLine.command? // empty' "$SETTINGS")
if [ -n "$existing_status" ] && [ "$existing_status" != "$STATUS" ]; then
  echo "note: replacing your existing statusLine ($existing_status) - old settings are in the .bak file"
fi

jq --arg notify "$NOTIFY" --arg status "$STATUS" "$strip"'
  | .hooks //= {}
  | reduce ("Notification","Stop","UserPromptSubmit") as $e (.;
      .hooks[$e] = ((.hooks[$e] // []) + [{"hooks":[{"type":"command","command":$notify}]}]))
  | .statusLine = {"type":"command","command":$status}' "$SETTINGS" > "$SETTINGS.tmp"
mv "$SETTINGS.tmp" "$SETTINGS"

echo "Installed. Restart your Claude Code sessions, then run /hooks to check."

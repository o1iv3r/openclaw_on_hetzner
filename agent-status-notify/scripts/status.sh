#!/usr/bin/env bash
# Claude Code status line: shows the state of every session.
# Entries older than 12h are treated as stale and removed.
cat >/dev/null
dir="${XDG_CACHE_HOME:-$HOME/.cache}/claude-status"
[ -d "$dir" ] || exit 0
find "$dir" -type f -mmin +720 -delete 2>/dev/null
out=""
for f in "$dir"/*; do
  [ -f "$f" ] || continue
  out+="$(basename "$f") $(cat "$f")   "
done
printf '%s' "$out"

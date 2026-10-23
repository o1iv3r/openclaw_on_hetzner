#!/usr/bin/env bash
#
# Moves the pinned OpenClaw version to the latest stable release, then runs the
# static tests. Commit the change, then run scripts/push.sh to upgrade the server.
#
#   scripts/bump-openclaw.sh
#
# "Latest stable" is npm's `latest` tag for the openclaw package, the same
# release OpenClaw's stable update channel installs. The script also checks
# that the matching container image exists before writing anything.

set -euo pipefail

ROOT=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
cd "$ROOT"
PIN=config/openclaw-version

latest=$(curl -fsS https://registry.npmjs.org/openclaw |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["dist-tags"]["latest"])')
[[ "$latest" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]] || { echo "unexpected stable version: $latest" >&2; exit 1; }

# Anonymous pull token, then ask the registry whether the tag exists.
token=$(curl -fsS "https://ghcr.io/token?scope=repository:openclaw/openclaw:pull" |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["token"])')
if ! curl -fsS -o /dev/null -H "Authorization: Bearer $token" \
  -H 'Accept: application/vnd.oci.image.index.v1+json' \
  "https://ghcr.io/v2/openclaw/openclaw/manifests/$latest"; then
  echo "ghcr.io/openclaw/openclaw:$latest is not published yet; try again later" >&2
  exit 1
fi

current=$(tr -d '[:space:]' <"$PIN")
if [[ "$current" == "$latest" ]]; then
  echo "already on the latest stable release, $current"
else
  printf '%s\n' "$latest" >"$PIN"
  echo "$PIN: $current → $latest"
  echo "release notes: https://github.com/openclaw/openclaw/releases/tag/v$latest"
fi

scripts/static-tests.sh

#!/usr/bin/env bash
#
# Moves the pinned OpenClaw version to the latest stable release, then runs the
# static tests. Commit the change, then run scripts/push.sh to upgrade the server.
#
#   scripts/bump-openclaw.sh [--no-tests]
#
# "Latest stable" is npm's `latest` tag for the openclaw package, the same
# release OpenClaw's stable update channel installs. The script also checks
# that the matching container image exists before writing anything, and moves
# the sandbox image's pinned Debian base to the one that release uses.
# --no-tests skips the static tests; the CVE workflow uses it and has the pull
# request run them instead.

set -euo pipefail

ROOT=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
cd "$ROOT"
PIN=config/openclaw-version
run_tests=true
[[ "${1:-}" == --no-tests ]] && run_tests=false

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

# The sandbox image follows OpenClaw's own sandbox recipe at that release: take
# its pinned Debian base, and stop if its package list changed (then compare by
# hand and update config/sandbox.Containerfile).
SANDBOX=config/sandbox.Containerfile
upstream=$(curl -fsS "https://raw.githubusercontent.com/openclaw/openclaw/v$latest/scripts/docker/sandbox/Dockerfile")
base=$(sed -nE 's|^FROM (docker\.io/library/)?(debian:[a-z]+-slim@sha256:[0-9a-f]{64})$|\2|p' <<<"$upstream")
[[ -n "$base" ]] || { echo "could not find a pinned Debian base in OpenClaw's sandbox Dockerfile for $latest" >&2; exit 1; }
packages() { sed -n '/apt-get install/,/^[^ ]/p' | grep -oE '^ +[a-z0-9.+-]+ *\\?$' | tr -d ' \\' | sort; }
if [[ "$(packages <<<"$upstream")" != "$(packages <"$SANDBOX")" ]]; then
  echo "OpenClaw's sandbox packages changed in $latest; update $SANDBOX by hand:" >&2
  echo "https://github.com/openclaw/openclaw/blob/v$latest/scripts/docker/sandbox/Dockerfile" >&2
  exit 1
fi
sed -i -E "s|^FROM docker\.io/library/debian:.*|FROM docker.io/library/$base|" "$SANDBOX"

current=$(tr -d '[:space:]' <"$PIN")
if [[ "$current" == "$latest" ]]; then
  echo "already on the latest stable release, $current"
else
  printf '%s\n' "$latest" >"$PIN"
  echo "$PIN: $current → $latest"
  echo "release notes: https://github.com/openclaw/openclaw/releases/tag/v$latest"
fi

! $run_tests || scripts/static-tests.sh

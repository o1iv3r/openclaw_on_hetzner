#!/usr/bin/env bash
#
# Moves the pinned OpenClaw version to the latest stable release, then runs the
# static tests. Commit the change, then run scripts/push.sh to upgrade the server.
#
#   scripts/bump-openclaw.sh [--no-tests]
#   scripts/bump-openclaw.sh --help
#
# "Latest stable" is npm's `latest` tag for the openclaw package, the same
# release OpenClaw's stable update channel installs. The script also checks
# that the matching container image exists before writing anything, pins that
# image's digest in config/openclaw-image-digest, and moves the sandbox image's
# pinned Debian base to the one that release uses.
# --no-tests skips the static tests; the CVE workflow uses it and has the pull
# request run them instead.

set -euo pipefail

HELP_ARG=${1:-}
[[ "$HELP_ARG" != -h && "$HELP_ARG" != --help ]] || { awk 'NR<=2{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0; }

ROOT=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
cd "$ROOT"
PIN=config/openclaw-version
DIGEST_PIN=config/openclaw-image-digest
run_tests=true
[[ "${1:-}" == --no-tests ]] && run_tests=false

latest=$(curl -fsS https://registry.npmjs.org/openclaw |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["dist-tags"]["latest"])')
[[ "$latest" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]] || { echo "unexpected stable version: $latest" >&2; exit 1; }

# Anonymous pull token, then ask the registry whether the tag exists.
token=$(curl -fsS "https://ghcr.io/token?scope=repository:openclaw/openclaw:pull" |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["token"])')
# The digest the tag points at today is what the gateway image is built from
# from now on, whatever the tag later points at.
if ! headers=$(curl -fsS -o /dev/null -D - -H "Authorization: Bearer $token" \
  -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json' \
  "https://ghcr.io/v2/openclaw/openclaw/manifests/$latest"); then
  echo "ghcr.io/openclaw/openclaw:$latest is not published yet; try again later" >&2
  exit 1
fi
digest=$(tr -d '\r' <<<"$headers" | sed -nE 's/^[Dd]ocker-[Cc]ontent-[Dd]igest: *(sha256:[0-9a-f]{64})$/\1/p')
[[ -n "$digest" ]] || { echo "ghcr.io gave no digest for openclaw:$latest" >&2; exit 1; }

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
current_digest=$(tr -d '[:space:]' <"$DIGEST_PIN" 2>/dev/null || true)
if [[ "$current" == "$latest" && -n "$current_digest" && "$current_digest" != "$digest" ]]; then
  # Same version, other image: a re-pushed tag. Never follow it silently.
  echo "ghcr.io/openclaw/openclaw:$latest now points at $digest, but $DIGEST_PIN says $current_digest." >&2
  echo "A released tag should never move; find out why before changing $DIGEST_PIN by hand." >&2
  exit 1
fi
printf '%s\n' "$digest" >"$DIGEST_PIN"
if [[ "$current" == "$latest" ]]; then
  echo "already on the latest stable release, $current"
else
  printf '%s\n' "$latest" >"$PIN"
  echo "$PIN: $current → $latest"
  echo "release notes: https://github.com/openclaw/openclaw/releases/tag/v$latest"
fi

if $run_tests; then
  scripts/static-tests.sh
  echo "next: review and commit config/ (git diff config/), then scripts/push.sh and scripts/smoke-test.sh"
fi

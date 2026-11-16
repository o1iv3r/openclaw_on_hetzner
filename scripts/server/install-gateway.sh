#!/usr/bin/env bash
#
# Server half of scripts/push.sh: installs what the push copied over and
# (re)starts the gateway. Runs on the server as root (sudo), from the temporary
# directory the push unpacked into; everything it starts runs as the service user.
#
#   sudo bash install-gateway.sh <dir> <service-user> [yes|no]
#
# The third argument, "yes", rebuilds both images from scratch even when they
# exist (scripts/push.sh --rebuild), so the Debian packages inside them are
# today's, and restarts the gateway onto them.
#
# <dir> holds server.env, openclaw-version, openclaw-image-digest, gateway.Containerfile,
# sandbox.Containerfile, openclaw-gateway.container, openclaw.json5 and skills/. Running it twice with the same
# files changes nothing and does not restart the gateway.

set -euo pipefail

SRC=$1
SVC=$2
REBUILD=${3:-no}
VERSION=$(<"$SRC/openclaw-version")
DIGEST=$(<"$SRC/openclaw-image-digest")
HOME_DIR=$(getent passwd "$SVC" | cut -d: -f6)
UID_N=$(id -u "$SVC")
IMAGE=localhost/openclaw-gateway:$VERSION
SANDBOX_IMAGE=localhost/openclaw-sandbox:$VERSION
UNIT=openclaw-gateway.service
STATE=$HOME_DIR/.openclaw
CONF_DIR=$HOME_DIR/.config/openclaw
QUADLET_DIR=$HOME_DIR/.config/containers/systemd
VALIDATE_STATE=$HOME_DIR/.cache/openclaw-validate

step() { printf '▸ %s\n' "$1"; }

# Run a command as the service user, with its systemd and Podman reachable.
# cd / because sudo keeps the caller's directory, which the user cannot enter.
as_svc() { (cd / && sudo -u "$SVC" XDG_RUNTIME_DIR="/run/user/$UID_N" "$@"); }

# put SRC DEST MODE: copies a file owned by the service user.
put() { install -o "$SVC" -g "$SVC" -m "$3" "$1" "$2"; }

[[ "$VERSION" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]] || { echo "not an exact version: $VERSION" >&2; exit 1; }
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "not a sha256 digest: $DIGEST" >&2; exit 1; }

# Everything the gateway reads, the images it runs, and a fingerprint of it
# before. On a first push none of it exists yet.
fingerprint() {
  { cat "$CONF_DIR/server.env" "$STATE/openclaw.json" "$QUADLET_DIR/openclaw-gateway.container" \
    "$STATE"/skills/*/SKILL.md 2>/dev/null || true
    as_svc podman image inspect --format '{{.Id}}' "$IMAGE" "$SANDBOX_IMAGE" 2>/dev/null || true; } | sha256sum
}
before=$(fingerprint)

step "directories (owner-only)"
install -d -o "$SVC" -g "$SVC" -m 700 "$STATE" "$STATE/workspace" "$HOME_DIR/.config" "$CONF_DIR" \
  "$HOME_DIR/.config/containers" "$QUADLET_DIR"

step "Podman socket for the gateway"
as_svc systemctl --user enable --now podman.socket >/dev/null 2>&1

step "gateway image $IMAGE"
if [[ "$REBUILD" != yes ]] && as_svc podman image exists "$IMAGE"; then
  echo "already built"
else
  put "$SRC/gateway.Containerfile" "$CONF_DIR/gateway.Containerfile" 644
  as_svc podman build --quiet --no-cache --format docker \
    --build-arg "OPENCLAW_VERSION=$VERSION" --build-arg "OPENCLAW_DIGEST=$DIGEST" \
    -t "$IMAGE" -f "$CONF_DIR/gateway.Containerfile" "$CONF_DIR"
fi

step "sandbox image $SANDBOX_IMAGE"
# Prebuilt here, so a sandbox never needs network or root to start.
if [[ "$REBUILD" != yes ]] && as_svc podman image exists "$SANDBOX_IMAGE"; then
  echo "already built"
else
  put "$SRC/sandbox.Containerfile" "$CONF_DIR/sandbox.Containerfile" 644
  as_svc podman build --quiet --no-cache --format docker \
    -t "$SANDBOX_IMAGE" -f "$CONF_DIR/sandbox.Containerfile" "$CONF_DIR"
fi

step "config and secrets: validate with OpenClaw $VERSION, then install"
# Staged next to their final place, and moved in only if valid, so a bad push
# leaves the running gateway's files as they were.
trap 'rm -f "$STATE/openclaw.json.new" "$CONF_DIR/server.env.new"' EXIT
put "$SRC/server.env" "$CONF_DIR/server.env.new" 600
sed "s/{{OPENCLAW_VERSION}}/$VERSION/g" "$SRC/openclaw.json5" >"$SRC/openclaw.rendered"
put "$SRC/openclaw.rendered" "$STATE/openclaw.json.new" 600
# Validated against a scratch state directory: the running gateway holds the
# real one. OpenClaw 2026.10 sometimes fails to read a brand-new state database
# ("read failed at ..."), so that one error is retried; once the scratch state
# exists it no longer happens. A schema error fails at once.
install -d -o "$SVC" -g "$SVC" -m 700 "$HOME_DIR/.cache" "$VALIDATE_STATE"
validate() {
  as_svc podman run --rm --userns=keep-id:uid=1000,gid=1000 --user 1000:1000 --network none \
    --env-file "$CONF_DIR/server.env.new" -e HOME=/home/node -e OPENCLAW_STATE_DIR=/v/state \
    -e OPENCLAW_CONFIG_PATH=/v/openclaw.json -e OPENCLAW_CONFIG_READONLY=1 \
    -v "$VALIDATE_STATE:/v/state" -v "$STATE/openclaw.json.new:/v/openclaw.json:ro" \
    "$IMAGE" openclaw config validate 2>&1
}
for attempt in 1 2 3 4 5; do
  if out=$(validate); then echo "$out"; break; fi
  if ! grep -q 'read failed at' <<<"$out" || ((attempt == 5)); then echo "$out" >&2; exit 1; fi
done
mv "$CONF_DIR/server.env.new" "$CONF_DIR/server.env"
mv "$STATE/openclaw.json.new" "$STATE/openclaw.json"

step "skills"
# The repo's own skills (config/skills), in OpenClaw's managed skills folder.
# agents.defaults.skills decides which ones reach the prompt.
for skill in "$SRC"/skills/*/; do
  name=$(basename "$skill")
  install -d -o "$SVC" -g "$SVC" -m 700 "$STATE/skills" "$STATE/skills/$name"
  put "$skill/SKILL.md" "$STATE/skills/$name/SKILL.md" 600
  echo "$name"
done

step "systemd unit"
sed "s/{{OPENCLAW_VERSION}}/$VERSION/g" "$SRC/openclaw-gateway.container" >"$SRC/unit.rendered"
put "$SRC/unit.rendered" "$QUADLET_DIR/openclaw-gateway.container" 644
as_svc systemctl --user daemon-reload

# The Slack channel is a plugin OpenClaw installs from npm into its state
# directory, so it is not in the image and a Rebuild loses it. Pinned to the
# OpenClaw version; the config's plugins.entries.slack trusts it.
SLACK_PLUGIN=@openclaw/slack@$VERSION
slack_installed() {
  local pkg
  for pkg in "$STATE"/npm/projects/openclaw-slack-*/node_modules/@openclaw/slack/package.json; do
    [[ -f "$pkg" ]] && python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$pkg"
  done
}
slack_ok() { slack_installed | grep -qxF "$VERSION"; }

if [[ "$(fingerprint)" == "$before" ]] && slack_ok && as_svc systemctl --user is-active --quiet "$UNIT"; then
  step "nothing changed; gateway keeps running"
else
  step "restart $UNIT, removing sandboxes made with the old settings"
  as_svc systemctl --user stop "$UNIT"
  if ! slack_ok; then
    step "Slack plugin $SLACK_PLUGIN"
    # The gateway's config is read-only, and installing writes to the config,
    # so the install gets a throwaway copy; the real config already enables it.
    scratch=$(as_svc mktemp -d -p "$HOME_DIR/.cache")
    as_svc cp "$STATE/openclaw.json" "$scratch/openclaw.json"
    as_svc podman run --rm --userns=keep-id:uid=1000,gid=1000 --user 1000:1000 \
      --env-file "$CONF_DIR/server.env" -e HOME=/home/node -e OPENCLAW_STATE_DIR="$STATE" \
      -e OPENCLAW_CONFIG_PATH=/v/openclaw.json -e NPM_CONFIG_CACHE="$STATE/.npm" \
      -v "$STATE:$STATE" -v "$scratch:/v" \
      "$IMAGE" openclaw plugins install "npm:$SLACK_PLUGIN" 2>&1 | grep -vF 'Config write will strip'
    rm -rf "$scratch"
    slack_ok || { echo "Slack plugin not at $VERSION after install" >&2; exit 1; }
  fi
  # Running sandboxes keep the image and settings they were made with, so they
  # go; the next tool call makes a new one. Only containers are removed, the
  # workspace stays. OpenClaw does this only while the gateway is stopped, from
  # the gateway image with the same state, socket and paths as the unit.
  as_svc podman run --rm --userns=keep-id:uid=1000,gid=1000 --user 1000:1000 --network none \
    --env-file "$CONF_DIR/server.env" -e HOME=/home/node -e OPENCLAW_STATE_DIR="$STATE" \
    -e OPENCLAW_CONFIG_READONLY=1 -e CONTAINER_HOST=unix:///run/podman/podman.sock \
    -v "$STATE:$STATE" -v "/run/user/$UID_N/podman/podman.sock:/run/podman/podman.sock" \
    "$IMAGE" openclaw sandbox recreate --all --force
  # An index built under other memory settings (an embedding provider before
  # memory.search.provider was "none", or an older index format) pauses memory
  # search until it is rebuilt. --index rebuilds only then; with provider "none"
  # the rebuild is keywords only and calls no embedding provider. Since
  # 2026.11.2 it needs the gateway stopped, so it runs here, offline; settings
  # and versions only change together with a restart.
  step "memory index matches the config"
  as_svc podman run --rm --userns=keep-id:uid=1000,gid=1000 --user 1000:1000 --network none \
    --env-file "$CONF_DIR/server.env" -e HOME=/home/node -e OPENCLAW_STATE_DIR="$STATE" \
    -e OPENCLAW_CONFIG_READONLY=1 -v "$STATE:$STATE" \
    "$IMAGE" openclaw memory status --index --agent main >/dev/null
  as_svc systemctl --user start "$UNIT"
fi

step "wait for the gateway to answer on 127.0.0.1:18789"
for _ in $(seq 1 60); do
  curl -fs -o /dev/null http://127.0.0.1:18789/healthz && break
  sleep 3
done
if ! curl -fsS -o /dev/null http://127.0.0.1:18789/healthz; then
  echo "gateway did not become healthy; logs:" >&2
  as_svc journalctl --user -u "$UNIT" -n 40 --no-pager >&2 || true
  exit 1
fi
echo "healthy: $(as_svc podman exec openclaw-gateway openclaw --version)"

step "remove images of other versions"
old_images=$(as_svc podman images --format '{{.Repository}}:{{.Tag}}' |
  grep -E '^(localhost/openclaw-(gateway|sandbox)|ghcr.io/openclaw/openclaw):' |
  grep -vxF -e "$IMAGE" -e "$SANDBOX_IMAGE" -e "ghcr.io/openclaw/openclaw:$VERSION" || true)
for old in $old_images; do as_svc podman rmi "$old" >/dev/null && echo "removed $old"; done
as_svc podman image prune -f >/dev/null

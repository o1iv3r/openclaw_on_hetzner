#!/usr/bin/env bash
#
# Server half of scripts/push.sh: installs what the push copied over and
# (re)starts the gateway. Runs on the server as root (sudo), from the temporary
# directory the push unpacked into; everything it starts runs as the service user.
#
#   sudo bash install-gateway.sh <dir> <service-user> [--rebuild] [--allow-downgrade] [--dry-run] [--test-fail-after-plugin]
#
# --rebuild rebuilds both images from scratch even when they exist
# (scripts/push.sh --rebuild), so the Debian packages inside them are
# today's, and restarts the gateway onto them.
#
# <dir> holds server.env, openclaw-version, openclaw-image-digest, gateway.Containerfile,
# sandbox.Containerfile, openclaw-gateway.container, openclaw.json5 and skills/. Running it twice with the same
# files changes nothing and does not restart the gateway.
#
# A version change is one-way for the state: the first command of the new
# version may migrate its databases so the old one refuses them (2026-11-09).
# So when the pin differs from the deployed version, the gateway is stopped,
# the old version backs its own state up into ~/.openclaw-backups/ (last 3
# kept), and any failure from then on restores that backup and starts the old
# version again. A pin older than the deployed version is refused before
# anything stops; --allow-downgrade restores the newest backup made by the
# pinned version instead. --test-fail-after-plugin fails on purpose after the
# new version has opened the state, to test the rollback.
#
# Before it changes anything it prints its plan: the version running and the
# pinned one, whether a backup and rollback are armed, which images get built,
# and whether the gateway restarts. --dry-run (scripts/push.sh --dry-run) stops
# right after the plan. The steps after it are numbered; how many there are
# depends on what the server finds (a version change adds backup and migration).

set -euo pipefail

HELP_ARG=${1:-}
[[ "$HELP_ARG" != -h && "$HELP_ARG" != --help ]] || { awk 'NR<=2{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0; }

SRC=$1
SVC=$2
shift 2
REBUILD=no
ALLOW_DOWNGRADE=no
TEST_FAIL=no
DRY_RUN=no
for opt in "$@"; do
  case $opt in
    --rebuild) REBUILD=yes ;;
    --allow-downgrade) ALLOW_DOWNGRADE=yes ;;
    --test-fail-after-plugin) TEST_FAIL=yes ;;
    --dry-run) DRY_RUN=yes ;;
    *) echo "unknown option: $opt" >&2; exit 1 ;;
  esac
done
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
DEPLOYED=$CONF_DIR/deployed-version
BACKUPS=$HOME_DIR/.openclaw-backups
KEEP_BACKUPS=3
TS=$(date -u +%Y%m%dT%H%M%SZ)

STEP_N=0
step() { STEP_N=$((STEP_N + 1)); printf '▸ %d. %s\n' "$STEP_N" "$1"; }

# Run a command as the service user, with its systemd and Podman reachable.
# cd / because sudo keeps the caller's directory, which the user cannot enter.
as_svc() { (cd / && sudo -u "$SVC" XDG_RUNTIME_DIR="/run/user/$UID_N" "$@"); }

# put SRC DEST MODE: copies a file owned by the service user.
put() { install -o "$SVC" -g "$SVC" -m "$3" "$1" "$2"; }

[[ "$VERSION" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]] || { echo "not an exact version: $VERSION" >&2; exit 1; }
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "not a sha256 digest: $DIGEST" >&2; exit 1; }

# The version running now: recorded after each healthy push, or, before the
# first push that records it, read from the installed unit. Empty on a first push.
OLD=$(cat "$DEPLOYED" 2>/dev/null || sed -n 's|^Image=localhost/openclaw-gateway:||p' "$QUADLET_DIR/openclaw-gateway.container" 2>/dev/null || true)
[[ -z "$OLD" || "$OLD" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]] || { echo "unreadable deployed version: $OLD" >&2; exit 1; }
# is_newer A B: A is a later release than B.
is_newer() { [[ "$1" != "$2" && "$(printf '%s\n' "$1" "$2" | sort -V | tail -1)" == "$1" ]]; }
# Backups are folders named <UTC time>-<version that wrote the state>, oldest first.
backups_by() { find "$BACKUPS" -mindepth 1 -maxdepth 1 -type d -name "*-$1" 2>/dev/null | sort; }

# Refuse a downgrade before anything is stopped or built: the deployed version
# may have migrated the state past what the pinned one can read.
RESTORE_FROM=
if [[ -n "$OLD" ]] && is_newer "$OLD" "$VERSION"; then
  RESTORE_FROM=$(backups_by "$VERSION" | tail -1)
  if [[ "$ALLOW_DOWNGRADE" != yes ]]; then
    {
      echo "✗ the server runs OpenClaw $OLD, newer than the pin $VERSION; nothing was changed."
      echo "  $OLD may have migrated the state to a form $VERSION cannot open."
      if [[ -n "$RESTORE_FROM" ]]; then
        echo "  Backups made by $VERSION (in $BACKUPS):"
        backups_by "$VERSION" | sed 's|^|    |'
        echo "  To go back to the newest of them, losing what changed since: scripts/push.sh --allow-downgrade"
      else
        echo "  There is no backup made by $VERSION in $BACKUPS. Pin $OLD again."
      fi
    } >&2
    exit 1
  fi
  [[ -n "$RESTORE_FROM" ]] || { echo "✗ --allow-downgrade: no backup made by $VERSION in $BACKUPS; nothing was changed" >&2; exit 1; }
fi
UPGRADE=no
[[ -n "$OLD" && "$OLD" != "$VERSION" && -z "$RESTORE_FROM" ]] && UPGRADE=yes
# The backup and a rollback both need the old version's image.
if [[ -n "$OLD" && "$OLD" != "$VERSION" ]] && ! as_svc podman image exists "localhost/openclaw-gateway:$OLD"; then
  echo "✗ the image of the running version $OLD is gone, so it could neither back up nor come back; nothing was changed" >&2
  exit 1
fi

# The plan, from what was decided above. Read-only up to here.
image_plan() {
  if [[ "$REBUILD" == yes ]]; then echo "rebuild from scratch (--rebuild)"
  elif as_svc podman image exists "$1"; then echo "already built, reused"
  else echo "build"; fi
}
{
  echo "Plan on the server:"
  if [[ -z "$OLD" ]]; then
    echo "  version:  nothing installed yet; first install of OpenClaw $VERSION"
  elif [[ "$OLD" == "$VERSION" ]]; then
    echo "  version:  OpenClaw $VERSION runs now, the same as the pin"
  elif [[ "$UPGRADE" == yes ]]; then
    echo "  version:  upgrade OpenClaw $OLD → $VERSION"
    echo "  backup:   the gateway stops, then OpenClaw $OLD backs up its state into $BACKUPS/ (last $KEEP_BACKUPS kept)"
    echo "  rollback: armed; any failure after the stop restores that backup and starts $OLD again"
    echo "  migrate:  OpenClaw $VERSION's doctor migrates the state, then the memory index is checked"
  else
    echo "  version:  downgrade OpenClaw $OLD → $VERSION (--allow-downgrade)"
    echo "  restore:  the state from $RESTORE_FROM; the $OLD state is kept as $STATE.newer-$TS"
    echo "  rollback: armed; any failure after the stop puts the $OLD state back and starts $OLD again"
  fi
  echo "  images:   gateway $(image_plan "$IMAGE"); sandbox $(image_plan "$SANDBOX_IMAGE")"
  if [[ "$OLD" != "$VERSION" || "$REBUILD" == yes ]]; then
    echo "  restart:  yes; running sandboxes are recreated, workspaces stay"
  else
    echo "  restart:  only if the config, secrets, skills or Slack plugin changed; otherwise the gateway keeps running"
  fi
  echo "  memory and workspaces stay in $STATE"
}
if [[ "$DRY_RUN" == yes ]]; then
  exit 0
fi
echo

# What the running gateway uses now, kept until the push ends so a failure can
# put it back. On a first push none of it exists.
PREV=$(mktemp -d)
for f in "$CONF_DIR/server.env" "$STATE/openclaw.json" "$QUADLET_DIR/openclaw-gateway.container"; do
  [[ -f "$f" ]] && cp -p "$f" "$PREV/"
done
STOPPED=no     # yes from the gateway stop until it answers again: failures roll back
NEW_BACKUP=    # this push's backup folder, from its first byte
BACKUP_DIR=    # the same, once the backup is verified and complete
STATE_MOVED=   # where the state that was live went, once it is replaced

# oc IMAGE [podman options] -- ARGS: one OpenClaw command, offline, with the
# live state at its real path (the gateway must be stopped).
oc() {
  local image=$1 opts=()
  shift
  while [[ "$1" != -- ]]; do opts+=("$1"); shift; done
  shift
  as_svc podman run --rm --userns=keep-id:uid=1000,gid=1000 --user 1000:1000 --network none \
    -e HOME=/home/node -e OPENCLAW_STATE_DIR="$STATE" -e OPENCLAW_CONFIG_READONLY=1 -v "$STATE:$STATE" \
    "${opts[@]}" "$image" openclaw "$@"
}

# restore_state BACKUP_DIR VERSION: replaces $STATE with the state in that
# backup, unpacked by the version that wrote it, plus the plugins that
# OpenClaw leaves out of its archive. The caller has moved $STATE away.
restore_state() {
  local dir=$1 version=$2 archive stage payload
  archive=$(find "$dir" -maxdepth 1 -name '*-openclaw-backup.tar.gz' | head -1)
  [[ -n "$archive" ]] || { echo "no archive in $dir" >&2; return 1; }
  stage=$(as_svc mktemp -d -p "$HOME_DIR/.cache" openclaw-restore.XXXXXX)
  # `backup restore` verifies the archive, then unpacks it into a fresh folder.
  as_svc podman run --rm --userns=keep-id:uid=1000,gid=1000 --user 1000:1000 --network none \
    -e HOME=/home/node -e OPENCLAW_STATE_DIR="$stage/scratch" -e OPENCLAW_CONFIG_PATH="$stage/scratch/openclaw.json" \
    -v "$stage:$stage" -v "$dir:$dir:ro" \
    "localhost/openclaw-gateway:$version" openclaw backup restore "$archive" --target "$stage/out" >/dev/null || return 1
  # The archive holds every path under its absolute name.
  payload=$(find "$stage/out" -mindepth 3 -maxdepth 3 -path '*/payload/posix' | head -1)
  [[ -d "$payload$STATE" ]] || { echo "no $STATE in $archive" >&2; return 1; }
  mv "$payload$STATE" "$STATE" && chmod 700 "$STATE" || return 1
  if [[ -f "$dir/plugins.tar.gz" ]]; then as_svc tar -C "$STATE" -xzf "$dir/plugins.tar.gz" || return 1; fi
  rm -rf "$stage"
}

wait_healthy() {
  for _ in $(seq 1 60); do
    curl -fs -o /dev/null http://127.0.0.1:18789/healthz && return 0
    sleep 3
  done
  curl -fsS -o /dev/null http://127.0.0.1:18789/healthz
}

# Runs when the push fails after the gateway was stopped: back to the state,
# config, unit and images the running gateway had, and start it again.
rollback() {
  local back=${OLD:-} ok=yes
  echo >&2
  echo "✗ the push failed after the gateway was stopped; putting OpenClaw ${back:-back} back" >&2
  as_svc systemctl --user stop "$UNIT" || true
  # A backup that did not finish is no backup: it must not be offered later.
  [[ -n "$NEW_BACKUP" && -z "$BACKUP_DIR" ]] && rm -rf "$NEW_BACKUP"
  if [[ -n "$STATE_MOVED" ]]; then
    # A downgrade: the state it replaced is still whole, next to it.
    rm -rf "$STATE.failed-$TS"
    mv "$STATE" "$STATE.failed-$TS" && mv "$STATE_MOVED" "$STATE" || ok=no
  elif [[ -n "$BACKUP_DIR" ]]; then
    # An upgrade: the new version may have migrated the state. Keep that copy
    # as evidence and restore the backup made before it ran.
    mv "$STATE" "$STATE.failed-$TS" && restore_state "$BACKUP_DIR" "$OLD" || ok=no
  fi
  [[ -f "$PREV/server.env" ]] && put "$PREV/server.env" "$CONF_DIR/server.env" 600
  [[ -f "$PREV/openclaw.json" && -d "$STATE" ]] && put "$PREV/openclaw.json" "$STATE/openclaw.json" 600
  [[ -f "$PREV/openclaw-gateway.container" ]] && put "$PREV/openclaw-gateway.container" "$QUADLET_DIR/openclaw-gateway.container" 644
  as_svc systemctl --user daemon-reload || ok=no
  if [[ "$ok" == yes ]] && as_svc systemctl --user start "$UNIT" && wait_healthy; then
    echo "✓ OpenClaw ${back:-the previous version} is running again, with the state, config and unit it had before this push." >&2
  else
    echo "✗ the rollback did not finish; the gateway is not running. Restore by hand: docs/runbook.md, \"Restore a backup by hand\"." >&2
    as_svc journalctl --user -u "$UNIT" -n 40 --no-pager >&2 || true
  fi
  [[ -n "$BACKUP_DIR" ]] && echo "  Backup made before the upgrade: $BACKUP_DIR" >&2
  if [[ -d "$STATE.failed-$TS" ]]; then
    echo "  The state as the failed push left it: $STATE.failed-$TS" >&2
    echo "  Copy it to the laptop to reproduce or report the failure:" >&2
    echo "    ssh <admin>@<server> sudo tar -C $HOME_DIR -czf - ${STATE##*/}.failed-$TS > openclaw-failed-$TS.tar.gz" >&2
  fi
}

on_exit() {
  local rc=$?
  trap - EXIT
  set +e
  rm -f "$STATE/openclaw.json.new" "$CONF_DIR/server.env.new"
  # On a first push there is nothing to go back to.
  if ((rc != 0)) && [[ "$STOPPED" == yes && -n "$OLD" ]]; then rollback; fi
  rm -rf "$PREV"
  exit "$rc"
}
trap on_exit EXIT

# Everything the gateway reads, the images it runs, and a fingerprint of it
# before. On a first push none of it exists yet.
fingerprint() {
  { cat "$CONF_DIR/server.env" "$STATE/openclaw.json" "$QUADLET_DIR/openclaw-gateway.container" \
    "$STATE"/skills/*/SKILL.md 2>/dev/null || true
    as_svc podman image inspect --format '{{.Id}}' "$IMAGE" "$SANDBOX_IMAGE" 2>/dev/null || true; } | sha256sum
}
before=$(fingerprint)

step "directories (owner-only)"
# One workspace per agent (ADR 0003), side by side, neither inside the other.
install -d -o "$SVC" -g "$SVC" -m 700 "$STATE" "$STATE/workspace" "$STATE/workspace-web" "$HOME_DIR/.config" "$CONF_DIR" \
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
install_skills() {
  local skill name
  for skill in "$SRC"/skills/*/; do
    name=$(basename "$skill")
    install -d -o "$SVC" -g "$SVC" -m 700 "$STATE/skills" "$STATE/skills/$name"
    put "$skill/SKILL.md" "$STATE/skills/$name/SKILL.md" 600
    echo "$name"
  done
}
install_skills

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
  STOPPED=yes
  as_svc systemctl --user stop "$UNIT"
  if [[ "$UPGRADE" == yes ]]; then
    # Made by the old version, which can still read its own state, before the
    # first command of the new one opens it. Its config is the one it ran with.
    NEW_BACKUP=$BACKUPS/$TS-$OLD
    step "backup by OpenClaw $OLD before $VERSION opens the state: $NEW_BACKUP"
    install -d -o "$SVC" -g "$SVC" -m 700 "$BACKUPS" "$NEW_BACKUP" "$NEW_BACKUP/previous"
    for f in "$PREV"/*; do put "$f" "$NEW_BACKUP/previous/${f##*/}" 600; done
    # npm's download cache: refilled on demand, and only bloats the archive.
    rm -rf "$STATE/.npm"
    oc "localhost/openclaw-gateway:$OLD" --env-file "$NEW_BACKUP/previous/server.env" \
      -e OPENCLAW_CONFIG_PATH="$NEW_BACKUP/previous/openclaw.json" -v "$NEW_BACKUP:$NEW_BACKUP" -- \
      backup create --output "$NEW_BACKUP" --verify >/dev/null
    archive=$(find "$NEW_BACKUP" -maxdepth 1 -name '*-openclaw-backup.tar.gz')
    [[ -n "$archive" ]] || { echo "backup create wrote no archive" >&2; exit 1; }
    oc "localhost/openclaw-gateway:$OLD" --env-file "$NEW_BACKUP/previous/server.env" \
      -e OPENCLAW_CONFIG_PATH="$NEW_BACKUP/previous/openclaw.json" -v "$NEW_BACKUP:$NEW_BACKUP:ro" -- \
      backup verify "$archive"
    # The archive leaves out installed plugins ("regenerable"); keep them, so
    # a rollback needs no network and gets the exact old Slack plugin.
    if [[ -d "$STATE/npm" ]]; then as_svc tar -C "$STATE" -czf "$NEW_BACKUP/plugins.tar.gz" npm; fi
    BACKUP_DIR=$NEW_BACKUP
    echo "$(du -sh "$BACKUP_DIR" | cut -f1) in $BACKUP_DIR"
    # Keep the newest $KEEP_BACKUPS; this one is the newest.
    backups_by '*' | head -n -"$KEEP_BACKUPS" | while read -r old_backup; do
      rm -rf "$old_backup" && echo "removed backup $old_backup"
    done
  elif [[ -n "$RESTORE_FROM" ]]; then
    step "downgrade: state from $RESTORE_FROM, kept the $OLD state as $STATE.newer-$TS"
    STATE_MOVED=$STATE.newer-$TS
    mv "$STATE" "$STATE_MOVED"
    restore_state "$RESTORE_FROM" "$VERSION"
    # The restored state carries the config and skills of its day; this push's go on top.
    put "$SRC/openclaw.rendered" "$STATE/openclaw.json" 600
    install_skills >/dev/null
  fi
  if ! slack_ok; then
    step "Slack plugin $SLACK_PLUGIN"
    # The gateway's config is read-only, and installing writes to the config,
    # so the install gets a throwaway copy; the real config already enables it.
    # A fresh install uses `plugins install`. Over another version it refuses
    # ("plugin already exists"), so that is `plugins update` with the pinned
    # spec, which pins the version (checked with 2026.10.6 -> 2026.11.2; both
    # versions' --help list the same flags). `update` exits 0 even when it
    # finds nothing to update, hence the version check after.
    if [[ -n "$(slack_installed)" ]]; then
      plugin_cmd=(plugins update "$SLACK_PLUGIN")
    else
      plugin_cmd=(plugins install "npm:$SLACK_PLUGIN")
    fi
    scratch=$(as_svc mktemp -d -p "$HOME_DIR/.cache")
    as_svc cp "$STATE/openclaw.json" "$scratch/openclaw.json"
    as_svc podman run --rm --userns=keep-id:uid=1000,gid=1000 --user 1000:1000 \
      --env-file "$CONF_DIR/server.env" -e HOME=/home/node -e OPENCLAW_STATE_DIR="$STATE" \
      -e OPENCLAW_CONFIG_PATH=/v/openclaw.json -e NPM_CONFIG_CACHE="$STATE/.npm" \
      -v "$STATE:$STATE" -v "$scratch:/v" \
      "$IMAGE" openclaw "${plugin_cmd[@]}" 2>&1 | grep -vF 'Config write will strip'
    rm -rf "$scratch"
    slack_ok || { echo "Slack plugin not at $VERSION after ${plugin_cmd[*]:0:2}" >&2; exit 1; }
  fi
  if [[ "$TEST_FAIL" == yes ]]; then
    echo "--test-fail-after-plugin: failing on purpose, after OpenClaw $VERSION opened the state" >&2
    exit 1
  fi
  if [[ "$UPGRADE" == yes ]]; then
    # A new version migrates the state's databases, but some only through
    # doctor: 2026.11.2 on 2026.10.6's state refuses `memory status` below
    # ("schema version 25; ... run openclaw doctor --fix"). Safe migrations
    # only, and it leaves the read-only config alone.
    step "OpenClaw $VERSION migrates the state (doctor --fix --non-interactive)"
    oc "$IMAGE" --env-file "$CONF_DIR/server.env" -- doctor --fix --non-interactive >/dev/null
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
    "$IMAGE" openclaw memory status --index >/dev/null # every agent's
  as_svc systemctl --user start "$UNIT"
fi

step "wait for the gateway to answer on 127.0.0.1:18789"
if ! wait_healthy; then
  echo "gateway did not become healthy; logs:" >&2
  as_svc journalctl --user -u "$UNIT" -n 40 --no-pager >&2 || true
  exit 1
fi
echo "healthy: $(as_svc podman exec openclaw-gateway openclaw --version)"
STOPPED=no # answered: from here on a failure leaves it running
printf '%s\n' "$VERSION" >"$PREV/deployed-version"
put "$PREV/deployed-version" "$DEPLOYED" 644

step "remove images of other versions"
old_images=$(as_svc podman images --format '{{.Repository}}:{{.Tag}}' |
  grep -E '^(localhost/openclaw-(gateway|sandbox)|ghcr.io/openclaw/openclaw):' |
  grep -vxF -e "$IMAGE" -e "$SANDBOX_IMAGE" -e "ghcr.io/openclaw/openclaw:$VERSION" || true)
for old in $old_images; do as_svc podman rmi "$old" >/dev/null && echo "removed $old"; done
as_svc podman image prune -f >/dev/null

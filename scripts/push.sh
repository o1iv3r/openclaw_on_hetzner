#!/usr/bin/env bash
#
# Push: installs or upgrades OpenClaw on the server, in one command. Copies the
# server-bound secrets file, the gateway's Podman unit, the gateway and sandbox
# image recipes, the OpenClaw config and its skills over SSH, builds the version pinned in
# config/openclaw-version, and restarts the gateway. Agent memory and workspace
# stay. Running it again with nothing changed is harmless.
#
#   scripts/push.sh            # address from `terraform output`
#   scripts/push.sh 203.0.113.7
#   scripts/push.sh --rebuild  # also rebuild both images from scratch, so the
#                              # Debian packages inside them get today's fixes
#   scripts/push.sh --allow-downgrade   # pin older than the server's version:
#                                       # restore the newest backup that version made
#   scripts/push.sh --dry-run  # print the plan (versions, backup, images,
#                              # restart) and stop; nothing on the server changes
#   scripts/push.sh --help     # this text
#
# Every push prints its plan first, then numbered steps, then what to run next.
#
# A push that changes the OpenClaw version first backs up the state with the
# version that wrote it (on the server, ~openclaw/.openclaw-backups/, last 3),
# and if anything fails after the gateway stopped, restores that backup and
# starts the old version again. A pin older than the server's version is
# refused before anything stops. OPENCLAW_PUSH_TEST_FAIL=1 makes the push
# fail on purpose after the new version opened the state, to see the rollback.
#
# Refuses to run if the file it would push contains the Hetzner token.

set -euo pipefail

HELP_ARG=${1:-}
[[ "$HELP_ARG" != -h && "$HELP_ARG" != --help ]] || { awk 'NR<=2{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0; }

ROOT=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
cd "$ROOT"
SERVER_ENV=secrets/server.env
LAPTOP_ENV=secrets/laptop.env
SERVER_OPTS=()
DRY_RUN=no
while [[ "${1:-}" == --* ]]; do
  case $1 in
    --rebuild) SERVER_OPTS+=(--rebuild) ;;
    --allow-downgrade) SERVER_OPTS+=(--allow-downgrade) ;;
    --dry-run) DRY_RUN=yes; SERVER_OPTS+=(--dry-run) ;;
    *) printf '✗ unknown option %s\n' "$1" >&2; exit 1 ;;
  esac
  shift
done
[[ -z "${OPENCLAW_PUSH_TEST_FAIL:-}" ]] || SERVER_OPTS+=(--test-fail-after-plugin)

die() { printf '✗ %s\n' "$1" >&2; exit 1; }

[[ -f "$LAPTOP_ENV" ]] || die "$LAPTOP_ENV not found; run scripts/wizard.sh"
[[ -f "$SERVER_ENV" ]] || die "$SERVER_ENV not found; run scripts/wizard.sh"
# shellcheck disable=SC1090
HCLOUD_TOKEN=$(. "$LAPTOP_ENV" && printf '%s' "${HCLOUD_TOKEN:-}")
# shellcheck disable=SC1090
KEY=$(. "$LAPTOP_ENV" && printf '%s' "${SSH_KEY_PATH:-secrets/id_ed25519}")

# The one rule this script exists to keep: the Hetzner token never leaves the laptop.
[[ "$(realpath "$SERVER_ENV")" != "$(realpath "$LAPTOP_ENV")" ]] || die "refusing to push the laptop-only file"
if grep -qE '^[[:space:]]*(export[[:space:]]+)?HCLOUD_' "$SERVER_ENV" ||
  { [[ -n "$HCLOUD_TOKEN" ]] && grep -qF -- "$HCLOUD_TOKEN" "$SERVER_ENV"; }; then
  die "$SERVER_ENV contains the Hetzner token; remove it before pushing (nothing was copied)"
fi
grep -qE '^OPENCLAW_GATEWAY_TOKEN=.{24,}' "$SERVER_ENV" || die "$SERVER_ENV has no OPENCLAW_GATEWAY_TOKEN; run scripts/wizard.sh"

VERSION=$(tr -d '[:space:]' <config/openclaw-version)
[[ "$VERSION" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]] || die "config/openclaw-version must be an exact stable release like 2026.10.6, not '$VERSION'"
DIGEST=$(tr -d '[:space:]' <config/openclaw-image-digest)
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || die "config/openclaw-image-digest must be a sha256 digest; run scripts/bump-openclaw.sh"

HOST=${1:-$(terraform -chdir=terraform output -raw ipv4_address)}
ADMIN=$(terraform -chdir=terraform output -raw admin_user 2>/dev/null || echo admin)
SVC=$(terraform -chdir=terraform output -raw service_user 2>/dev/null || echo openclaw)
[[ "$KEY" == /* ]] || KEY="$ROOT/$KEY"
# This key is root on the server (the admin user has passwordless sudo), so
# warn while it opens without a passphrase. A hardware-token key (sk-...)
# needs its token anyway, so it is not warned about.
if ! grep -q '^sk-' "$KEY.pub" 2>/dev/null && ssh-keygen -y -P '' -f "$KEY" >/dev/null 2>&1; then
  printf '⚠ %s has no passphrase; anyone who copies it is root on the server. Add one: ssh-keygen -p -f %s\n' "$KEY" "$KEY" >&2
fi

# Bundle exactly these files; nothing else in secrets/ is read.
bundle=$(mktemp -d)
trap 'rm -rf "$bundle"' EXIT
install -m 600 "$SERVER_ENV" "$bundle/server.env"
printf '%s\n' "$VERSION" >"$bundle/openclaw-version"
printf '%s\n' "$DIGEST" >"$bundle/openclaw-image-digest"
cp config/gateway.Containerfile config/sandbox.Containerfile config/openclaw-gateway.container config/openclaw.json5 \
  scripts/server/install-gateway.sh "$bundle/"
cp -r config/skills "$bundle/"

skills=$(find config/skills -mindepth 1 -maxdepth 1 -type d -printf '%f ' | sed 's/ $//')
cat <<PLAN
Push to $ADMIN@$HOST$([[ "$DRY_RUN" == yes ]] && printf ' (dry run)')
  pin:      OpenClaw $VERSION, image ${DIGEST:0:19}…
  copies:   $SERVER_ENV, config/openclaw.json5, the gateway unit and both Containerfiles,
            skills ($skills), scripts/server/install-gateway.sh
  options:  ${SERVER_OPTS[*]:-none}
  The server decides the rest from what it runs now:
PLAN
# Unpack into a private temporary directory on the server, install as root,
# and delete the copy whatever happens.
tar -C "$bundle" -cf - . |
  ssh -i "$KEY" -o IdentitiesOnly=yes "$ADMIN@$HOST" \
    "set -e; d=\$(mktemp -d); trap 'rm -rf \"\$d\"' EXIT; tar -xf - -C \"\$d\"; sudo bash \"\$d/install-gateway.sh\" \"\$d\" $SVC ${SERVER_OPTS[*]:-}"

if [[ "$DRY_RUN" == yes ]]; then
  echo "✓ dry run: nothing on the server changed. Run without --dry-run to do the above."
else
  echo "✓ pushed OpenClaw $VERSION"
  echo "next: scripts/smoke-test.sh   (web UI: scripts/tunnel.sh, then http://localhost:18789/)"
fi

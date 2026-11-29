#!/usr/bin/env bash
#
# Opens an SSH tunnel to the gateway: port 18789 on this laptop leads to port
# 18789 on the server's loopback. Then browse to http://localhost:18789/ and
# enter OPENCLAW_GATEWAY_TOKEN from secrets/server.env. Ctrl-C closes it.
#
#   scripts/tunnel.sh            # address from `terraform output`
#   scripts/tunnel.sh 203.0.113.7
#   scripts/tunnel.sh --help

set -euo pipefail

HELP_ARG=${1:-}
[[ "$HELP_ARG" != -h && "$HELP_ARG" != --help ]] || { awk 'NR<=2{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0; }

ROOT=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
# shellcheck disable=SC1091
[[ -f "$ROOT/secrets/laptop.env" ]] && . "$ROOT/secrets/laptop.env"
KEY=${SSH_KEY_PATH:-secrets/id_ed25519}
[[ "$KEY" == /* ]] || KEY="$ROOT/$KEY"

HOST=${1:-$(terraform -chdir="$ROOT/terraform" output -raw ipv4_address)}
ADMIN=$(terraform -chdir="$ROOT/terraform" output -raw admin_user 2>/dev/null || echo admin)

echo "Tunnel open: http://localhost:18789/  (Ctrl-C to close)"
exec ssh -i "$KEY" -o IdentitiesOnly=yes -o ExitOnForwardFailure=yes -N \
  -L 127.0.0.1:18789:127.0.0.1:18789 "$ADMIN@$HOST"

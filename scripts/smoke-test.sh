#!/usr/bin/env bash
#
# Live smoke test: run from the laptop against the server after every Rebuild.
# Exits non-zero if any check fails.
#
#   scripts/smoke-test.sh            # address from `terraform output`
#   scripts/smoke-test.sh 203.0.113.7
#
# Needs the SSH key from secrets/laptop.env loaded in your agent (ssh-add) if it
# has a passphrase. PORTS overrides the list of TCP ports probed from outside.

set -uo pipefail

ROOT=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
# shellcheck disable=SC1091
[[ -f "$ROOT/secrets/laptop.env" ]] && . "$ROOT/secrets/laptop.env"
KEY=${SSH_KEY_PATH:-secrets/id_ed25519}
[[ "$KEY" == /* ]] || KEY="$ROOT/$KEY"

HOST=${1:-$(terraform -chdir="$ROOT/terraform" output -raw ipv4_address)}
ADMIN=$(terraform -chdir="$ROOT/terraform" output -raw admin_user 2>/dev/null || echo admin)
# Every well-known port, plus the gateway's and other common service ports.
PORTS=${PORTS:-"$(seq -s ' ' 1 1024) 2222 3000 5432 6379 8000 8080 8443 9090 18789"}

failures=0
pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; failures=$((failures + 1)); }

# A fresh server has a fresh host key, so trust whatever answers first, in a
# throwaway file. This test checks the server's behaviour, not its identity.
KNOWN_HOSTS=$(mktemp)
trap 'rm -f "$KNOWN_HOSTS"' EXIT
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new
  -o UserKnownHostsFile="$KNOWN_HOSTS" -o IdentitiesOnly=yes -i "$KEY")
as_admin() { ssh "${SSH_OPTS[@]}" "$ADMIN@$HOST" "$@"; }

echo "Smoke test against $HOST"

echo "▸ waiting for SSH and cloud-init (a new server needs a minute or two)"
for _ in $(seq 1 30); do as_admin true 2>/dev/null && break; sleep 10; done
if as_admin 'cloud-init status --wait >/dev/null; cloud-init status' 2>/dev/null | grep -q 'status: done'; then
  pass "cloud-init finished without errors"
else
  fail "cloud-init did not finish cleanly (ssh $ADMIN@$HOST 'cloud-init status --long')"
fi

echo "▸ from outside: only port 22 answers"
# A port the firewall drops times out; one it lets through either accepts or
# refuses at once. Both of those count as answering.
probe() { timeout 3 bash -c "exec 3<>/dev/tcp/$HOST/$1" 2>/dev/null; [[ $? -ne 124 ]] && echo "$1"; }
export -f probe
export HOST
# shellcheck disable=SC2086
answering=$(printf '%s\n' $PORTS | xargs -P 128 -I{} bash -c 'probe {}' | sort -n | tr '\n' ' ')
if [[ "$answering" == "22 " ]]; then
  pass "only TCP 22 answers ($(wc -w <<<"$PORTS") ports probed)"
else
  fail "ports answering: ${answering:-none} (expected exactly 22)"
fi

echo "▸ SSH"
if as_admin 'sudo -n true'; then
  pass "$ADMIN logs in with the key and has sudo"
else
  fail "$ADMIN cannot log in with $KEY, or has no sudo"
fi

if ssh "${SSH_OPTS[@]}" "root@$HOST" true 2>/dev/null; then
  fail "root can log in over SSH"
else
  pass "root login is refused"
fi

# Ask the server which methods it offers before any key is tried.
methods=$(ssh -v -o BatchMode=yes -o PreferredAuthentications=none -o PubkeyAuthentication=no \
  -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$KNOWN_HOSTS" \
  "nobody@$HOST" true 2>&1 | sed -n 's/.*Authentications that can continue: //p' | head -1 | tr -d '[:space:]')
if [[ "$methods" == "publickey" ]]; then
  pass "server offers public-key authentication only"
else
  fail "server offers: ${methods:-unknown} (expected publickey only)"
fi

effective=$(as_admin 'sudo sshd -T' 2>/dev/null)
for want in "permitrootlogin no" "passwordauthentication no" "kbdinteractiveauthentication no"; do
  if grep -qx "$want" <<<"$effective"; then pass "sshd: $want"; else fail "sshd is not set to: $want"; fi
done

echo "▸ updates"
if as_admin 'systemctl is-enabled --quiet unattended-upgrades && apt-config dump | grep -q "APT::Periodic::Unattended-Upgrade \"1\""'; then
  pass "unattended security upgrades enabled"
else
  fail "unattended-upgrades is not enabled"
fi

echo "▸ runtime: rootless Podman, no Docker"
SVC=$(terraform -chdir="$ROOT/terraform" output -raw service_user 2>/dev/null || echo openclaw)
# as_svc CMD: runs CMD on the server as the service user, with its systemd and Podman.
as_svc() { as_admin "cd / && sudo -u $SVC XDG_RUNTIME_DIR=/run/user/\$(id -u $SVC) $1"; }

if as_admin 'command -v docker dockerd >/dev/null || systemctl list-unit-files "docker*" --no-legend | grep -q .'; then
  fail "Docker is installed"
else
  pass "no Docker binary or service"
fi
if [[ "$(as_svc 'podman info --format "{{.Host.Security.Rootless}}"' 2>/dev/null)" == "true" ]]; then
  pass "Podman runs rootless as $SVC"
else
  fail "Podman is not rootless under $SVC"
fi
if [[ "$(as_admin "loginctl show-user $SVC -p Linger --value" 2>/dev/null)" == "yes" ]]; then
  pass "$SVC has lingering (its services run without a login)"
else
  fail "$SVC has no lingering"
fi

echo "▸ gateway"
if as_svc 'systemctl --user is-active --quiet openclaw-gateway.service'; then
  pass "gateway unit is active"
else
  fail "gateway unit is not active (run scripts/push.sh; logs: journalctl --user -u openclaw-gateway)"
fi
listeners=$(as_admin "ss -Hltn 'sport = :18789'" 2>/dev/null | awk '{print $4}' | sort -u | xargs)
public=$(tr ' ' '\n' <<<"$listeners" | grep -vE '^(127\.0\.0\.1|\[::1\]):18789$' || true)
if [[ -n "$listeners" && -z "$public" ]]; then
  pass "gateway listens on loopback only ($listeners)"
else
  fail "gateway listeners on port 18789: ${listeners:-none} (expected 127.0.0.1 or [::1] only)"
fi
if as_admin 'curl -fs -o /dev/null http://127.0.0.1:18789/healthz'; then
  pass "gateway answers on the server's loopback"
else
  fail "gateway does not answer on 127.0.0.1:18789"
fi
# Port 18789 was probed from outside above with every other port.
if as_svc 'podman exec openclaw-gateway podman --remote ps --format "{{.Names}}"' 2>/dev/null | grep -qx openclaw-gateway; then
  pass "gateway reaches Podman (lists containers, itself included)"
else
  fail "gateway cannot list Podman containers"
fi
want=$(tr -d '[:space:]' <"$ROOT/config/openclaw-version")
running=$(as_svc 'podman exec openclaw-gateway openclaw --version' 2>/dev/null | grep -oE '[0-9]{4}\.[0-9]+\.[0-9]+' | head -1)
if [[ "$running" == "$want" ]]; then
  pass "gateway runs the pinned version $want"
else
  fail "gateway runs ${running:-unknown}, config/openclaw-version says $want"
fi

echo "▸ no Hetzner token on the server"
# The token goes over stdin and into grep through a file descriptor, so it never
# appears in a command line on either machine.
HCLOUD=$(. "$ROOT/secrets/laptop.env" 2>/dev/null && printf '%s' "${HCLOUD_TOKEN:-}")
if [[ -z "$HCLOUD" ]]; then
  fail "no HCLOUD_TOKEN in secrets/laptop.env to search for"
else
  found=$(printf '%s\n' "$HCLOUD" | as_admin "read -r t; svc=$SVC"'
    sudo grep -rlsF -f <(printf "%s\n" "$t") "/home/$svc" /etc /var/lib/cloud 2>/dev/null
    pid=$(cd / && sudo -u $svc XDG_RUNTIME_DIR=/run/user/$(id -u $svc) podman inspect -f "{{.State.Pid}}" openclaw-gateway 2>/dev/null)
    [[ -n "$pid" ]] && sudo cat /proc/$pid/environ | tr "\0" "\n" | grep -qF -f <(printf "%s\n" "$t") && echo "gateway environment"
    sudo grep -rlsE "^(export )?HCLOUD_" "/home/$svc" 2>/dev/null
    true')
  if [[ -z "$found" ]]; then
    pass "Hetzner token found nowhere in $SVC's home, the gateway environment, /etc or cloud-init data"
  else
    fail "Hetzner token found in: $(tr '\n' ' ' <<<"$found")"
  fi
fi

echo
if ((failures)); then
  echo "✗ $failures check(s) failed"
  exit 1
fi
echo "✓ all checks passed"

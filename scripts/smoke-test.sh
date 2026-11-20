#!/usr/bin/env bash
#
# Live smoke test: run from the laptop against the server after every Rebuild.
# Exits non-zero if any check fails.
#
#   scripts/smoke-test.sh            # address from `terraform output`
#   scripts/smoke-test.sh 203.0.113.7
#   scripts/smoke-test.sh --help
#
# Needs the SSH key from secrets/laptop.env loaded in your agent (ssh-add) if it
# has a passphrase. PORTS overrides the list of TCP ports probed from outside.

set -uo pipefail

HELP_ARG=${1:-}
[[ "$HELP_ARG" != -h && "$HELP_ARG" != --help ]] || { awk 'NR<=2{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0; }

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
# Waits only while the server is not up yet. A refused key will not get better,
# and every further try counts against this laptop in sshd's penalties for
# failed logins, which then resets its connections; so that stops the test.
ssh_ok=
for _ in $(seq 1 30); do
  if err=$(as_admin true 2>&1); then ssh_ok=1; break; fi
  grep -q 'Permission denied' <<<"$err" && break
  sleep 10
done
if [[ -z "$ssh_ok" ]]; then
  if grep -q 'Permission denied' <<<"$err"; then
    echo "✗ $ADMIN@$HOST refused the key $KEY. If it has a passphrase, load it first: ssh-add $KEY" >&2
  else
    echo "✗ no SSH login to $ADMIN@$HOST after 5 minutes: $err" >&2
  fi
  exit 1
fi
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
for want in "permitrootlogin no" "passwordauthentication no" "kbdinteractiveauthentication no" "allowusers $ADMIN"; do
  if grep -qx "$want" <<<"$effective"; then pass "sshd: $want"; else fail "sshd is not set to: $want"; fi
done

echo "▸ updates"
if as_admin 'systemctl is-enabled --quiet unattended-upgrades && apt-config dump | grep -q "APT::Periodic::Unattended-Upgrade \"1\""'; then
  pass "unattended security upgrades enabled"
else
  fail "unattended-upgrades is not enabled"
fi
if as_admin 'apt-config dump | grep -q "Unattended-Upgrade::Automatic-Reboot \"true\""'; then
  pass "reboots at night when an upgrade needs one"
else
  fail "Unattended-Upgrade::Automatic-Reboot is not on; kernel fixes wait for a manual reboot"
fi

echo "▸ host firewall"
if as_admin 'systemctl is-active --quiet nftables && sudo nft list chain inet filter input | grep -q "policy drop"'; then
  pass "nftables drops inbound by default"
else
  fail "nftables is not active with a default-drop input chain"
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

echo "▸ sandbox and tool policy"
# oc ARGS: runs the openclaw command line inside the gateway container.
oc() { as_svc "podman exec -i openclaw-gateway openclaw $*"; }
# json EXPR: reads the first JSON object on stdin, prints EXPR evaluated on it as j.
# EXPR is always a literal written in this script; the server's data is only parsed.
json() { python3 -c 'import json, sys; r = sys.stdin.read(); j = json.loads(r[r.index("{"):r.rindex("}") + 1]); print(eval(sys.argv[1]))' "$1" 2>/dev/null; }

explain=$(oc sandbox explain --json 2>/dev/null)
got=$(json '"/".join([j["sandbox"]["mode"], j["sandbox"]["backend"], str(j["sandbox"]["sessionIsSandboxed"]), str(j["elevated"]["enabled"])])' <<<"$explain")
if [[ "$got" == "all/podman/True/False" ]]; then
  pass "OpenClaw reports: sandbox mode all, Podman backend, main session sandboxed, elevated off"
else
  fail "openclaw sandbox explain: mode/backend/sandboxed/elevated = ${got:-unreadable} (expected all/podman/True/False)"
fi

# OpenClaw's own status card for the main session, from the gateway itself.
status=$(as_admin "t=\$(sudo grep -oP '^OPENCLAW_GATEWAY_TOKEN=\K.*' /home/$SVC/.config/openclaw/server.env)
  printf 'Authorization: Bearer %s\n' \"\$t\" | curl -fsS -H @- -H 'Content-Type: application/json' \
    --data '{\"tool\":\"session_status\",\"args\":{}}' http://127.0.0.1:18789/tools/invoke" 2>/dev/null |
  json 'j["result"]["content"][0]["text"]')
if grep -q "OpenClaw $want " <<<"$status" && grep -qE 'Execution: [a-z]+/all' <<<"$status"; then
  pass "status reports OpenClaw $want and sandboxed execution ($(grep -oE 'Execution: \S+' <<<"$status"))"
else
  fail "status does not report OpenClaw $want with execution sandboxed: $(grep -E 'OpenClaw|Execution' <<<"$status" | tr '\n' ' ')"
fi

# Each agent's tools (ADR 0003): common_ex everywhere, plus each agent's own.
# The Web Agent's tools are read on a throwaway session, deleted afterwards.
oc gateway call sessions.patch --json --params "'{\"key\":\"agent:web:smoke-test-tools\",\"model\":\"openai/gpt-6-luna\"}'" >/dev/null 2>&1
common_ex="browser screen terminal canvas nodes computer gateway plugins sessions_spawn sessions_send subagents
  sessions sessions_list sessions_history secrets skill_workshop image_generate video_generate ask_user message agents_list"
tools_check() { # tools_check AGENT SESSION "excluded tools" "available tools"
  local effective access tool
  effective=$(oc gateway call tools.effective --json --params "'{\"sessionKey\":\"$2\"}'" 2>&1)
  access=$(json '" ".join(t["id"] + "=" + t["status"] for t in j["toolAccess"]["tools"])' <<<"$effective")
  if [[ -z "$access" ]]; then
    # One line with the call's own error instead of one failure per tool.
    fail "$1: tools.effective unreadable: $(tail -1 <<<"$effective")"
    return
  fi
  for tool in $3; do
    if grep -qw "$tool=excluded" <<<"$access"; then pass "$1: tool $tool is excluded"; else fail "$1: tool $tool is not excluded ($(grep -oE "\b$tool=\w+" <<<"$access" || echo missing))"; fi
  done
  for tool in $4; do
    if grep -qw "$tool=available" <<<"$access"; then pass "$1: tool $tool is available"; else fail "$1: tool $tool is not available"; fi
  done
}
tools_check "Internal Agent" agent:main:main "$common_ex web_fetch web_search automations" "exec read write music_generate"
tools_check "Web Agent" agent:web:smoke-test-tools "$common_ex music_generate" "automations web_fetch exec read write"
oc gateway call sessions.delete --json --params "'{\"key\":\"agent:web:smoke-test-tools\"}'" >/dev/null 2>&1 ||
  fail "could not delete the session agent:web:smoke-test-tools"
# Keyword-only memory search: no embedding model, so nothing to pause on. Asked
# through the running gateway: since 2026.11.2 the memory CLI needs it stopped.
for agent in main web; do
  memory=$(oc gateway call memory.status --json --params "'{\"agentId\":\"$agent\"}'" 2>/dev/null)
  got=$(json '"/".join([j["status"], j["details"]["legacy"]["provider"], j["details"]["legacy"]["custom"]["indexIdentity"]["status"]])' <<<"$memory")
  if [[ "$got" == "ready/none/valid" ]]; then
    pass "$agent: memory search runs (keywords only, no embedding model)"
  else
    fail "$agent: memory search status/provider/index = ${got:-unreadable} (expected ready/none/valid; fix: scripts/push.sh)"
  fi
done
# OpenClaw keeps the Heartbeat's job when it is turned off, but disabled.
heartbeats=$(oc automations list --all --json 2>/dev/null |
  json '" ".join(x["name"] for x in j["jobs"] if x["payload"]["kind"] == "heartbeat" and x["enabled"]) or "none"')
if [[ "$heartbeats" == "none" ]]; then
  pass "no Heartbeat runs on a schedule"
else
  fail "Heartbeat jobs enabled: ${heartbeats:-unreadable} (expected none; agents.defaults.heartbeat.every is \"0m\")"
fi
visible=$(oc skills list --json 2>/dev/null | json '" ".join(sorted(s["name"] for s in j["skills"] if s["modelVisible"]))')
if [[ "$visible" == "block-kit slack song weather" ]]; then
  pass "the prompt lists only the block-kit, slack, song and weather skills"
else
  fail "skills in the prompt: ${visible:-unreadable} (expected block-kit slack song weather)"
fi

# A real tool call through the gateway, without a model: a disabled Routine
# whose script calls the agent's own exec and read tools, run once by hand and
# deleted afterwards. The gateway puts exec in the agent's sandbox.
probe=$(cat <<'JS'
const sh = await exec({ command: [
  "echo uid=$(id -u)",
  "echo caps=$(awk '/^CapEff/ {print $2}' /proc/self/status)",
  "curl -s -m 5 -o /dev/null http://1.1.1.1 && echo internet=yes || echo internet=no",
  "test -e /home/openclaw/.config/openclaw/server.env && echo secrets=yes || echo secrets=no",
  "touch /rootfs-probe 2>/dev/null && echo rootfs=writable || echo rootfs=readonly",
  "touch /workspace/.smoke && rm /workspace/.smoke && echo workspace=writable || echo workspace=no",
].join("; ") });
let outside;
try { await read({ path: "/home/openclaw/.config/openclaw/server.env" }); outside = "read"; }
catch (e) { outside = "refused"; }
return { notify: sh.aggregated + "\nread-outside=" + outside };
JS
)
job=$(oc automations add smoke-test-sandbox-probe --agent main --every 24h --disabled --session isolated \
  --no-deliver --script - <<<"$probe" 2>/dev/null | json 'j["id"]')
report=
if [[ -n "$job" ]]; then
  oc automations run "$job" --wait --wait-timeout 2m >/dev/null 2>&1
  report=$(oc automations runs --id "$job" 2>/dev/null | json 'j["entries"][0]["summary"]')
  oc automations rm "$job" >/dev/null 2>&1 || fail "could not remove the probe Routine $job; remove it: openclaw automations rm $job"
fi
check() { # check KEY EXPECTED "what"
  if grep -qx "$1=$2" <<<"$report"; then pass "sandboxed shell: $3"; else fail "sandboxed shell: expected $1=$2, got $(grep -oE "^$1=.*" <<<"$report" || echo nothing)"; fi
}
if [[ -z "$report" ]]; then
  fail "the sandbox probe did not run (job ${job:-not created}); see journalctl --user -u openclaw-gateway"
else
  check internet no "cannot reach the internet"
  check secrets no "cannot see server.env outside the workspace"
  check read-outside refused "file tool refuses a path outside the workspace"
  if [[ "$(grep -oP '^uid=\K.*' <<<"$report")" =~ ^[1-9][0-9]*$ ]]; then pass "sandboxed shell: runs as a non-root user"; else fail "sandboxed shell: runs as $(grep '^uid=' <<<"$report")"; fi
  check caps 0000000000000000 "has no capabilities"
  check rootfs readonly "root filesystem is read-only"
  check workspace writable "can write its workspace"
fi

echo "▸ agent split: the Internal Agent and the Web Agent (ADR 0003)"
routes=$(oc agents bindings --json 2>/dev/null | python3 -c 'import json, sys; r = sys.stdin.read(); print("; ".join(b["agentId"] + " <- " + b["description"] for b in json.loads(r[r.index("["):])))' 2>/dev/null)
if [[ "$routes" == "web <- slack accountId=* peer=channel:*; main <- slack accountId=*" ]]; then
  pass "Slack channels go to the Web Agent, DMs to the Internal Agent"
else
  fail "routing: ${routes:-unreadable} (expected Slack channels to web, the rest to main)"
fi
# A file in the Internal Agent's workspace, then a disabled Routine on the Web
# Agent that looks for it with its shell and its file tool; both must miss it.
web_probe=$(cat <<'JS'
const sh = await exec({ command: [
  "test -e /workspace/.smoke-internal && echo sees-internal=yes || echo sees-internal=no",
  "ls -A /home/openclaw/.openclaw 2>/dev/null | grep -qx workspace && echo sees-state=yes || echo sees-state=no",
  "curl -s -m 5 -o /dev/null http://1.1.1.1 && echo internet=yes || echo internet=no",
].join("; ") });
let outside;
try { await read({ path: "/home/openclaw/.openclaw/workspace/.smoke-internal" }); outside = "read"; }
catch (e) { outside = "refused"; }
return { notify: sh.aggregated + "\nread-internal=" + outside };
JS
)
as_svc 'touch /home/openclaw/.openclaw/workspace/.smoke-internal' 2>/dev/null
job=$(oc automations add smoke-test-web-probe --agent web --every 24h --disabled --session isolated \
  --no-deliver --script - <<<"$web_probe" 2>/dev/null | json 'j["id"]')
report=
if [[ -n "$job" ]]; then
  oc automations run "$job" --wait --wait-timeout 2m >/dev/null 2>&1
  report=$(oc automations runs --id "$job" 2>/dev/null | json 'j["entries"][0]["summary"]')
  oc automations rm "$job" >/dev/null 2>&1 || fail "could not remove the probe Routine $job; remove it: openclaw automations rm $job"
fi
as_svc 'rm -f /home/openclaw/.openclaw/workspace/.smoke-internal' 2>/dev/null
web_check() { # web_check KEY EXPECTED "what"
  if grep -qx "$1=$2" <<<"$report"; then pass "Web Agent: $3"; else fail "Web Agent: expected $1=$2, got $(grep -oE "^$1=.*" <<<"$report" || echo nothing)"; fi
}
if [[ -z "$report" ]]; then
  fail "the Web Agent probe did not run (job ${job:-not created}); see journalctl --user -u openclaw-gateway"
else
  web_check sees-internal no "its sandbox does not see the Internal Agent's workspace"
  web_check sees-state no "its sandbox does not see OpenClaw's state folder"
  web_check read-internal refused "its file tool refuses the Internal Agent's workspace"
  web_check internet no "its shell has no internet (web_fetch runs on the gateway)"
fi
# The Internal Agent cannot create Routines, but an operator turn on the Web
# Agent can move one onto it; any such Routine is a gap (ADR 0003, "Routines").
moved=$(oc automations list --all --json 2>/dev/null |
  json '" ".join(x["name"].replace(" ", "_") for x in j["jobs"] if x.get("effectiveAgentId") == "main" and not x.get("declarationKey") and x["payload"]["kind"] != "heartbeat") or "none"')
if [[ "$moved" == "none" ]]; then
  pass "no Routine of yours runs on the Internal Agent"
else
  fail "Routines on the Internal Agent: ${moved:-unreadable} (expected none; runbook, 'Routines after the agent split')"
fi

echo "▸ Slack and model"
# None of these calls the model, so they spend no tokens.
slack=$(oc channels status --json 2>/dev/null | json '"/".join([j["channels"]["slack"]["mode"], str(j["channels"]["slack"]["running"]), str(j["channels"]["slack"]["connected"])])')
if [[ "$slack" == "socket/True/True" ]]; then
  pass "Slack is connected in Socket Mode (outbound only; port 22 is still the only one answering)"
else
  fail "Slack mode/running/connected = ${slack:-unreadable} (expected socket/True/True; openclaw channels status)"
fi
# $status is the session status card read in the sandbox checks above.
# A /model in chat pins the session to another model; the card then shows the
# configured default as "config primary", which is what this checks.
if grep -qE "Model: openai/gpt-6-luna|config primary openai/gpt-6-luna" <<<"$status"; then
  pass "status reports the default model openai/gpt-6-luna$(grep -q 'pinned session' <<<"$status" && echo " (the Slack session is switched to $(grep -oP 'Model: \K\S+' <<<"$status"))")"
else
  fail "status does not report the default model openai/gpt-6-luna"
fi
for want_line in "Runtime: OpenClaw Default" "think medium"; do
  if grep -qF "$want_line" <<<"$status"; then pass "status reports: $want_line"; else fail "status does not report: $want_line"; fi
done
# A model switch on a throwaway session: one outside the allowlist is refused,
# the other allowed model is accepted. The session is deleted afterwards.
patch() { oc gateway call sessions.patch --json --params "'{\"key\":\"agent:main:smoke-test-model\",\"model\":\"$1\"}'" 2>&1; }
refused=$(patch openai/gpt-6-sol)
if grep -qF 'model not allowed: openai/gpt-6-sol' <<<"$refused"; then
  pass "switching to a model outside the allowlist is refused"
else
  fail "a switch to openai/gpt-6-sol was not refused with 'model not allowed'"
fi
if [[ "$(patch openai/gpt-6.1-sol | json 'j["ok"]')" == "True" ]]; then
  pass "switching to openai/gpt-6.1-sol is accepted"
else
  fail "a switch to openai/gpt-6.1-sol was not accepted"
fi
oc gateway call sessions.delete --json --params "'{\"key\":\"agent:main:smoke-test-model\"}'" >/dev/null 2>&1 ||
  fail "could not delete the session agent:main:smoke-test-model"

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
echo "next: if you pushed from a branch (a bump pull request, say), merge it now"

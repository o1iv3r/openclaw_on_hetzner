#!/usr/bin/env bash
#
# Static tests: run on the laptop before a server exists, and before every
# commit. They need Terraform and cloud-init installed, no token, and create
# nothing. Exits non-zero on the first failure.
#
#   scripts/static-tests.sh
#   scripts/static-tests.sh --help

set -euo pipefail

HELP_ARG=${1:-}
[[ "$HELP_ARG" != -h && "$HELP_ARG" != --help ]] || { awk 'NR<=2{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0; }

cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/terraform"
FIXTURE_KEY=tests/fixtures/id_ed25519.pub
USER_DATA_LIMIT=32768 # Hetzner: "limited to 32KiB"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

step() { printf '\n▸ %s\n' "$1"; }

step "terraform fmt"
terraform fmt -recursive -check -diff

step "terraform init (downloads the pinned provider once)"
terraform init -input=false -backend=false >/dev/null

step "terraform validate"
terraform validate

step "terraform test (mocked provider, plan only)"
terraform test

step "render cloud-init user data"
echo 'jsonencode(local.user_data)' |
  terraform console -var "ssh_public_key_path=$FIXTURE_KEY" |
  python3 -c 'import json, sys; sys.stdout.write(json.loads(json.loads(sys.stdin.read())))' \
    >"$work/user-data.yaml"
size=$(wc -c <"$work/user-data.yaml")
echo "rendered $size bytes"
if ((size >= USER_DATA_LIMIT)); then
  echo "user data is $size bytes; Hetzner's limit is $USER_DATA_LIMIT" >&2
  exit 1
fi

step "cloud-init schema"
# On a laptop that runs cloud-init itself it warns about its own files; only
# show that noise when validation fails.
if ! cloud-init schema --config-file "$work/user-data.yaml" 2>"$work/schema.err"; then
  cat "$work/schema.err" >&2
  exit 1
fi

cd ..

step "pinned OpenClaw version"
version=$(tr -d '[:space:]' <config/openclaw-version)
if [[ ! "$version" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]]; then
  echo "config/openclaw-version must be an exact stable release like 2026.10.6, not '$version'" >&2
  exit 1
fi
echo "$version"
digest=$(tr -d '[:space:]' <config/openclaw-image-digest)
if [[ ! "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "config/openclaw-image-digest must be a sha256 digest, not '$digest'; run scripts/bump-openclaw.sh" >&2
  exit 1
fi
echo "$digest"

step "gateway unit and image use the pinned version"
grep -q '^Image=localhost/openclaw-gateway:{{OPENCLAW_VERSION}}$' config/openclaw-gateway.container
grep -q '^FROM ghcr.io/openclaw/openclaw:${OPENCLAW_VERSION}@${OPENCLAW_DIGEST}$' config/gateway.Containerfile
if grep -qiE '(:latest|docker\.sock)' config/openclaw-gateway.container config/gateway.Containerfile; then
  echo "no moving tags and no Docker socket in the gateway unit or image" >&2
  exit 1
fi
echo "ok"

step "OpenClaw config: validated by OpenClaw $version itself, in a local container"
# The same check the push runs on the server, so a wrong key fails here first.
# The config is rendered as the push renders it; the secrets are placeholders.
if command -v podman >/dev/null; then
  # shellcheck disable=SC2054 # the comma belongs to keep-id's own syntax
  engine=(podman run --userns=keep-id:uid=1000,gid=1000 --user 1000:1000)
elif command -v docker >/dev/null; then
  engine=(docker run --user "$(id -u):$(id -g)")
else
  echo "needs Podman (or Docker) on this laptop to run OpenClaw's validator: sudo apt install podman" >&2
  exit 1
fi
mkdir -p "$work/state"
sed "s/{{OPENCLAW_VERSION}}/$version/g" config/openclaw.json5 >"$work/openclaw.json"
# OpenClaw 2026.10 sometimes fails to read a brand-new state database; the
# push retries that one error, and so does this.
for attempt in 1 2 3 4 5; do
  if out=$("${engine[@]}" --rm --network none \
    -e OPENCLAW_GATEWAY_TOKEN=static-test-placeholder-not-a-secret -e OPENAI_API_KEY=sk-proj-placeholder -e FAL_KEY=fal-placeholder \
    -e SLACK_APP_TOKEN=xapp-placeholder -e SLACK_BOT_TOKEN=xoxb-placeholder -e SLACK_OPERATOR_USER_ID=U0PLACEHOLD \
    -e HOME=/home/node \
    -e OPENCLAW_STATE_DIR=/v/state -e OPENCLAW_CONFIG_PATH=/v/openclaw.json -e OPENCLAW_CONFIG_READONLY=1 \
    -v "$work/state:/v/state" -v "$work/openclaw.json:/v/openclaw.json:ro" \
    "ghcr.io/openclaw/openclaw:$version@$digest" openclaw config validate 2>&1); then
    echo "$out"
    break
  fi
  if ! grep -q 'read failed at' <<<"$out" || ((attempt == 5)); then echo "$out" >&2; exit 1; fi
done

step "OpenClaw config: sandbox, tool policy, model, Slack and the two agents as decided"
# Validation proves the keys exist; this proves the settings are the ones
# decided in the spec, so a well-formed weakening or a model swap also fails.
python3 - "$work/openclaw.json" <<'EOF'
import json, re, sys
text = open(sys.argv[1]).read()
# JSON5 to JSON, enough for this file: comments, unquoted keys, trailing commas.
text = re.sub(r'^\s*//.*$|\s//[^"\n]*$', "", text, flags=re.M)
text = re.sub(r'([{,]\s*)([A-Za-z_][A-Za-z0-9_]*)\s*:', r'\1"\2":', text)
text = re.sub(r',(\s*[}\]])', r'\1', text)
c = json.loads(text)
sb = c["agents"]["defaults"]["sandbox"]
t = c["tools"]
want = [
    (sb["mode"] == "all", 'sandbox.mode is "all"'),
    (sb["backend"] == "podman", 'sandbox.backend is "podman"'),
    (sb["scope"] == "agent", 'sandbox.scope is "agent"'),
    (sb["workspaceAccess"] == "rw", 'sandbox.workspaceAccess is "rw" (the agent workspace only)'),
    (sb["docker"]["network"] == "none", 'sandbox network is "none"'),
    (sb["docker"]["readOnlyRoot"] is True, "sandbox root is read-only"),
    (sb["docker"]["capDrop"] == ["ALL"], "sandbox drops all capabilities"),
    (not sb["docker"].get("binds"), "no extra host folders bound into the sandbox"),
    (re.fullmatch(r"localhost/openclaw-sandbox:\d{4}\.\d+\.\d+", sb["docker"]["image"]), "sandbox image is the prebuilt, pinned one"),
    (sb["browser"]["enabled"] is False, "sandboxed browser off"),
    (t["profile"] == "coding", 'tools.profile is "coding"'),
    (not t.get("allow") and not t.get("alsoAllow"), "no tools added on top of the profile"),
    (t["exec"]["host"] == "sandbox", "shell runs in the sandbox only"),
    (t["elevated"]["enabled"] is False, "elevated host escape off"),
    (t["agentToAgent"]["enabled"] is False, "agent-to-agent off"),
    (t["sessions"]["visibility"] == "self", "session tools see the current session only"),
    (t["swarm"]["enabled"] is False, "swarm off"),
    (set(t["sandbox"]["tools"]) == {"alsoAllow"}, "sandbox tool gate only widened by alsoAllow, its default deny kept"),
    (set(t["sandbox"]["tools"]["alsoAllow"]) <= {"cron", "web_fetch", "web_search", "memory_search", "memory_get", "music_generate"},
     "sandbox tool gate opens only Routines, web, memory and songs"),
]
d = c["agents"]["defaults"]
models = ["openai/gpt-6-luna", "openai/gpt-6.1-sol"]
want += [
    (d["model"] == {"primary": "openai/gpt-6-luna"}, "primary model is openai/gpt-6-luna, with no fallbacks"),
    (d["utilityModel"] == "openai/gpt-6-luna", "utility model is openai/gpt-6-luna"),
    (d["thinkingDefault"] == "medium", 'thinking default is "medium"'),
    (d["modelPolicy"]["allow"] == models, "model allowlist is exactly gpt-6-luna and gpt-6.1-sol"),
    (set(d["models"]) == set(models), "per-model settings only for the two allowed models"),
    (all(m["agentRuntime"] == {"id": "openclaw"} for m in d["models"].values()),
     "both models run on OpenClaw's own runtime (not the Codex harness)"),
    (not d.get("modelSelectionScope"), "/model changes only the session"),
    (d["heartbeat"] == {"every": "0m"}, "the built-in Heartbeat is off"),
    (d["mediaModels"] == {"music": {"primary": "fal/google/lyria-3.5", "timeoutMs": 300000}},
     "songs only from Lyria 3.5 through fal, no fallbacks, 5-minute wait"),
    (set(d["mediaModels"]) == {"music"}, "no other media generation model configured"),
]
slack = c["channels"]["slack"]
want += [
    (slack["enabled"] is True and slack["mode"] == "socket", "Slack on, in Socket Mode (no inbound port)"),
    (slack["dmPolicy"] == "allowlist", 'Slack DM policy is "allowlist"'),
    (slack["allowFrom"] == ["${SLACK_OPERATOR_USER_ID}"], "Slack DM allowlist holds only the operator's ID"),
    (slack["groupPolicy"] == "allowlist", 'Slack channels by allowlist only ("allowlist")'),
    (slack.get("channels") == {"*": {"requireMention": False, "users": ["${SLACK_OPERATOR_USER_ID}"], "allowBots": False}},
     "in Slack channels only the operator starts turns (the Web Agent's route), no bots"),
    (slack.get("historyLimit") == 0 and slack.get("thread") == {"initialHistoryLimit": 0},
     "no Slack room or thread history in a turn"),
    (not slack.get("dmHistoryLimit") and not slack.get("dms"), "no Slack DM history in a turn"),
    (not slack.get("dm", {}).get("groupEnabled"), "Slack group DMs off"),
    (not slack.get("accounts"), "no extra Slack accounts"),
    (slack["botToken"]["source"] == "env" and slack["appToken"]["source"] == "env", "Slack tokens come from server.env, not this file"),
    (c["plugins"] == {"entries": {"slack": {"enabled": True}}}, "the Slack plugin is the only plugin the config trusts"),
    (not c.get("commands", {}).get("allowFrom"), "no extra command senders"),
    (c["commands"]["ownerAllowFrom"] == ["slack:${SLACK_OPERATOR_USER_ID}"], "the operator's Slack account is the only command owner"),
]
for tool in ["group:ui", "group:nodes", "gateway", "plugins", "sessions_spawn", "sessions_send", "subagents",
             "secrets", "skill_workshop", "image_generate", "video_generate"]:
    want.append((tool in t["deny"], f"{tool} denied"))
want += [
    (c["skills"]["allowBundled"] == ["weather"], "the only bundled skill is weather"),
    (d["skills"] == ["weather", "slack", "block-kit", "song"], "the Internal Agent's skills are weather, slack, block-kit and song"),
]
for tool in ["cron", "web_fetch", "web_search", "music_generate", "group:automation", "group:web", "group:media"]:
    want.append((tool not in t["deny"], f"{tool} not denied"))
# The agent split (ADR 0003, #21): two agents, own workspaces, own tool policy.
a = c["agents"]
e = a["entries"]
ws = {k: v.get("workspace", "") for k, v in e.items()}
want += [
    (set(e) == {"main", "web"}, "exactly two agents: main (Internal) and web"),
    (a.get("ownership") == "explicit" and d.get("systemAgent") == {"agentId": "main"},
     "explicit roster; OpenClaw's own background work runs as the Internal Agent"),
    (not d.get("workspace"), "no shared default workspace"),
    (ws == {"main": "/home/openclaw/.openclaw/workspace", "web": "/home/openclaw/.openclaw/workspace-web"},
     "each agent has its own workspace, side by side"),
    (not any(p != q and (q + "/").startswith(p + "/") for p in ws.values() for q in ws.values()),
     "neither workspace is inside the other"),
    (all(not v.get("agentDir") for v in e.values()), "each agent keeps OpenClaw's own state directory"),
    (all(set(v) <= {"name", "workspace", "skills", "tools"} for v in e.values()),
     "agents override only name, workspace, skills and tools (sandbox, model and the rest from defaults)"),
    (all(set(v.get("tools", {})) <= {"deny"} for v in e.values()),
     "per-agent tool policy only denies; it grants nothing back"),
    (set(e["main"]["tools"]["deny"]) == {"group:web", "cron"}, "Internal Agent: no web tools and no Routines"),
    (e["web"]["tools"]["deny"] == ["music_generate"], "Web Agent: web and Routines, no songs"),
    (e["web"].get("skills") == ["weather"], "Web Agent's only skill is weather"),
    (not e["main"].get("skills"), "Internal Agent keeps the default skills"),
    (c["bindings"] == [
        {"agentId": "web", "match": {"channel": "slack", "accountId": "*", "peer": {"kind": "channel", "id": "*"}}},
        {"agentId": "main", "match": {"channel": "slack", "accountId": "*"}},
    ], "Slack channels route to the Web Agent, everything else to the Internal Agent"),
    (not c.get("broadcast"), "no broadcast groups (one message, one agent)"),
    (c.get("session", {}).get("dmScope", "main") == "main" and not c.get("session", {}).get("groupScope"),
     "default session scopes: a channel never shares the DM's session"),
    (t["links"] == {"enabled": False}, "no automatic link fetching"),
    (not c.get("memory", {}).get("search", {}).get("extraPaths"), "no memory folder shared between agents"),
]
for tool in ["group:messaging", "agents_list"]:
    want.append((tool in t["deny"], f"{tool} denied"))
bad = [msg for ok, msg in want if not ok]
for msg in bad:
    print(f"expected: {msg}", file=sys.stderr)
if bad:
    sys.exit(1)
print(f"ok ({len(want)} settings)")
EOF

step "repo skills: one SKILL.md each, named as its folder, and listed in the config"
for f in config/skills/*/SKILL.md; do
  name=$(basename "$(dirname "$f")")
  grep -qx "name: $name" "$f" || { echo "$f: frontmatter name is not $name" >&2; exit 1; }
  grep -qE '^description: .+' "$f" || { echo "$f: no description" >&2; exit 1; }
  grep -q "\"$name\"" config/openclaw.json5 || { echo "$name is not in agents.defaults.skills" >&2; exit 1; }
  echo "$name"
done

step "sandbox image is pinned"
grep -qE '^FROM docker\.io/library/debian:bookworm-slim@sha256:[0-9a-f]{64}$' config/sandbox.Containerfile
echo "ok"

step "both images take Debian's security fixes at build"
for f in config/gateway.Containerfile config/sandbox.Containerfile; do
  grep -qE 'apt-get upgrade -y' "$f" || { echo "$f does not run apt-get upgrade" >&2; exit 1; }
done
echo "ok"

step "push is upgrade-safe (#38)"
# What can be checked without a server; the rollback itself was tested
# against the real OpenClaw CLIs (see the pull request for #38).
g=scripts/server/install-gateway.sh
line() { grep -nF -- "$1" "$g" | head -1 | cut -d: -f1; }
for want in 'trap on_exit EXIT' 'backup create --output' 'backup verify' 'plugins.tar.gz' 'plugins update' \
  'restore_state "$BACKUP_DIR" "$OLD"' 'is_newer "$OLD" "$VERSION"' 'KEEP_BACKUPS=3'; do
  [[ -n "$(line "$want")" ]] || { echo "$g lost: $want" >&2; exit 1; }
done
# Order: refuse a downgrade before the stop; back up after the stop and
# before the new version's first command on the state; forget the rollback
# only once the gateway answers; remove old images only after that.
order=(
  'is_newer "$OLD" "$VERSION"' 'trap on_exit EXIT' 'STOPPED=yes'
  'backup create --output' 'backup verify' 'BACKUP_DIR=$NEW_BACKUP' 'plugin_cmd=(plugins update'
  'doctor --fix' 'sandbox recreate' 'memory status --index' 'if ! wait_healthy' 'STOPPED=no # answered'
  'remove images of other versions'
)
prev=0
for want in "${order[@]}"; do
  n=$(line "$want")
  ((n > prev)) || { echo "$g: '$want' (line ${n:-missing}) must come after line $prev" >&2; exit 1; }
  prev=$n
done
grep -q 'install -d -o "$SVC" -g "$SVC" -m 700 "$BACKUPS"' "$g" || { echo "backups must be owner-only" >&2; exit 1; }
echo "ok"

step "shell scripts parse"
for f in scripts/*.sh scripts/ci/*.sh scripts/server/*.sh .github/scripts/*.sh; do bash -n "$f"; done
if command -v shellcheck >/dev/null; then
  # Warnings and errors; its "info" notes flag deliberate quoting in this repo.
  shellcheck -x -S warning scripts/*.sh scripts/ci/*.sh scripts/server/*.sh .github/scripts/*.sh
else
  echo "(shellcheck not installed; syntax check only)"
fi

printf '\n✓ all static tests passed\n'
echo "next: commit, then scripts/push.sh and scripts/smoke-test.sh"

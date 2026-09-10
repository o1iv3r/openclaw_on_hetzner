# OpenClaw: sandboxing, tool scoping, and data reach

Research date: 2026-09-10. All doc pages were read from the `docs/` tree on the `main` branch of
github.com/openclaw/openclaw (the source of docs.openclaw.ai); release/version facts come from the
GitHub Releases API and the npm registry. Anything not traceable to those is marked UNVERIFIED.

## Summary

1. OpenClaw is a single long-lived **Gateway** daemon (Node) that owns every chat channel, a WebSocket control plane and a browser Control UI on one port (default `127.0.0.1:18789`); the agent loop and tools run inside that process by default [1][2].
2. Sandboxing is **off by default** and, when enabled, moves **only tool execution** (`exec`, `read`, `write`, `edit`, `apply_patch`, `process`, optional browser) into a Docker/Podman/SSH/OpenShell backend; the Gateway itself always stays on the host [3][4].
3. Keys: `agents.defaults.sandbox.{mode,scope,backend,workspaceAccess,docker.*}` with defaults `off`/`agent`/`docker`/`none`; Docker containers default to `network: "none"`, `readOnlyRoot: true`, `capDrop: ["ALL"]`, `no-new-privileges` [5][6].
4. Tool reach is governed separately by `tools.profile` + `tools.allow`/`tools.deny` (deny wins; `group:*` shorthands), per-agent `agents.entries.*.tools.*`, and a sandbox-only gate `tools.sandbox.tools.*`; `tools.elevated` is the explicit escape hatch to run `exec` on the host [7][8].
5. There is **no built-in hard spend/budget cap**: OpenClaw tracks tokens and estimated USD and displays provider-reported quotas, but the docs describe no enforcement; use `modelPolicy.allow`, small models, `contextTokens`, and provider-side limits instead [9][10]. Current stable is **2026.9.3** (2026-09-08); the project ships several stable releases per month plus a trailing `extended-stable` line (latest 2026.6.35, 2026-09-10) [11][12].

## 1. Architecture

- "A single long-lived **Gateway** owns all messaging surfaces (WhatsApp via Baileys, Telegram via grammY, Slack, Discord, Signal, iMessage, WebChat)." Control-plane clients (macOS app, CLI, web UI, automations) and **nodes** (macOS/iOS/Android/headless devices exposing `camera.*`, `screen.record`, `system.run`, ...) all connect over WebSocket to the configured bind host, default `127.0.0.1:18789`. "One Gateway per host." [1]
- The Gateway's HTTP server on the same port also serves the **Control UI** (Vite + Lit SPA at `http://<host>:18789/`), hosted widget documents (`/__openclaw__/canvas/`), A2UI assets, health probes and HTTP APIs (`/v1/chat/completions`, `/tools/invoke`, ...) [2][13].
- Channels are plugins. The channel index lists 30+ (WhatsApp, Telegram, Discord, Slack, Signal, iMessage, Matrix, Mattermost, MS Teams, Google Chat, IRC, LINE, SMS/Twilio, Nostr, Twitch, WebChat, and more) [14].
- Config is a JSON5 file at `~/.openclaw/openclaw.json`; `openclaw config schema` prints the live JSON Schema [15].
- Trust model: "one trust boundary per gateway" — a single operator or mutually trusting team. "OpenClaw is not a hostile multi-tenant security boundary"; for mixed trust, run separate gateways/OS users/hosts [16].
- What runs where by default: the agent loop, tool execution and plugins run in-process in the Gateway on the host ("Plugins run in-process with the Gateway - treat them as trusted code") [17]. Each agent's workspace is "the default cwd, not a hard sandbox ... absolute paths can reach other host locations unless sandboxing is enabled" [18].

## 2. Sandboxing

**What is and is not sandboxed.** "Sandboxing is off by default ... The Gateway process always stays on the host; only tool execution moves into the sandbox when enabled." Sandboxed: `exec`, `ls`, `read`, `write`, `edit`, `apply_patch`, `process`, and the optional sandboxed browser. Not sandboxed: the Gateway process itself, and anything run via `tools.elevated`. The docs call this "not a perfect security boundary, but it materially limits filesystem and process access" [3][4].

**Core keys** (`agents.defaults.sandbox.*`, per-agent `agents.entries.*.sandbox.*`) [5][6]:

| Key | Values | Default |
|---|---|---|
| `mode` | `off`, `non-main`, `all` | `off` |
| `scope` | `agent`, `session`, `shared` | `agent` |
| `backend` | `docker`, `podman`, `ssh`, `openshell` | `docker` |
| `workspaceAccess` | `none`, `ro`, `rw` | `none` |
| `workspaceRoot` | path for isolated sandbox workspaces | `~/.openclaw/sandboxes` |

- `non-main` sandboxes every session except `agent:<id>:main`; group/channel sessions are always non-main. `all` sandboxes everything [5].
- A named operator role can set `sandbox: "required"`, which overrides agent mode, fails closed if the backend is unavailable, and cannot be escaped by elevated exec [5][19].
- **Docker backend defaults**: `network: "none"` (no egress), `readOnlyRoot: true`, `capDrop: ["ALL"]`, image `openclaw-sandbox:bookworm-slim`, init process and `no-new-privileges`; `network: "host"` is blocked and `container:<id>` requires `dangerouslyAllowContainerNamespaceJoin` [6][20]. Full `docker.*` surface: `image`, `user`, `tmpfs`, `pidsLimit`, `memory`, `memorySwap`, `cpus`, `gpus`, `ulimits`, `seccompProfile`, `apparmorProfile`, `dns`, `extraHosts`, `binds`, `setupCommand`, `env` [21].
- Sandbox images must be built (`scripts/sandbox-setup.sh`) or pinned via `docker.image`; a `-browser` sandbox image exists for the sandboxed Chromium (`sandbox.browser.enabled`, default `false`; `allowHostControl` default `false`) [21][22].
- Debug: `openclaw sandbox explain`, `openclaw sandbox list`, `openclaw sandbox recreate` [3].
- Gateway-in-Docker + sandbox = Docker-out-of-Docker: the Gateway container needs the host Docker socket and `workspace` paths must be **host** absolute paths with an identical volume map. "Never mount the host Docker socket into agent sandbox containers." [6][23]

Minimal enable example [3]:

```json5
{ agents: { defaults: { sandbox: { mode: "non-main", scope: "session", workspaceAccess: "none" } } } }
```

## 3. Tool allow/deny and per-agent policy

Three layers: sandbox decides **where** tools run; tool policy decides **which** tools exist; elevated is an exec-only host escape [8].

- `tools.profile`: `minimal` (only `session_status`), `coding` (fs, runtime, web, sessions, memory, cron, goals, media gen), `messaging`, `full` (= unset). Local onboarding defaults new configs to `coding` [7].
- `tools.allow` / `tools.deny`: "deny wins", case-insensitive, `*` wildcards, "applied even when Docker sandbox is off". If `allow` is non-empty everything else is blocked [7][8].
- Groups: `group:runtime` (`exec`, `process`, `code_execution`), `group:fs` (`read`, `write`, `edit`, `apply_patch`), `group:web` (`web_search`, `x_search`, `web_fetch`), `group:ui` (`browser`, `screen`, `terminal`, `canvas`, ...), `group:automation` (`heartbeat_respond`, `cron`, `gateway`), `group:messaging`, `group:nodes`, `group:sessions`, `group:memory`, `group:media`, `group:plugins` [8].
- Per-agent: `agents.entries.<id>.tools.{profile,allow,deny,byProvider,toolsBySender,elevated,sandbox.tools}`. Filtering order: profile -> provider profile -> global allow/deny -> provider allow/deny -> agent allow/deny -> agent provider policy -> sandbox tool policy -> subagent policy; "each level can further restrict tools, but cannot grant back denied tools" [24].
- Sandbox-only gate: `tools.sandbox.tools.allow/deny` (defaults allow `exec`, `process`, `read`, `write`, `edit`, `apply_patch`, `sessions_*`; deny `browser`, `canvas`, `nodes`, `cron`, `discord`, `gateway`) [21].
- Important caveat: "Tool policy filters tool availability by name; it does not inspect side effects inside `exec`. If `exec` is allowed, denying `write`... does not make shell commands read-only." [8]
- Shell: `tools.exec.mode` = `deny` | `allowlist` | `ask` | `auto` | `full`; "No-approval host exec is the default for gateway and node (`mode=full`)" [25]. Hardened baseline uses `exec: { security: "deny", ask: "always" }` and denies `group:runtime`, `group:fs`, `group:automation` [26].
- Browser: deny `browser` (or `group:ui`); the browser tool also has a strict-by-default SSRF policy (`browser.ssrfPolicy.dangerouslyAllowPrivateNetwork`) [27].
- Network from tools: deny `group:web`; inside a Docker sandbox, `docker.network: "none"` blocks egress for `exec` [6][8].
- Control-plane tools: docs recommend `tools.deny: ["gateway", "cron", "sessions_spawn", "sessions_send"]` for any surface handling untrusted content; non-owner senders can never use `cron`/`gateway` regardless of config [17][26].
- `tools.elevated.enabled` (+ `allowFrom.<channel>` sender allowlists) enables `/elevated on|full` to run `exec` on the host from a sandboxed session; per-agent override can only restrict further [8][28].
- `openclaw policy` inspects/tests effective tool policy; `openclaw logs` records `agents/tool-policy` audit entries [8][29].

## 4. Filesystem access

- `workspaceAccess: "none"` (default): tools see only an isolated sandbox workspace under `~/.openclaw/sandboxes`; the agent workspace is not exposed. `"ro"`: agent workspace mounted read-only at `/agent` (disables `write`/`edit`/`apply_patch`). `"rw"`: mounted read/write at `/workspace` [30].
- Extra host folders: `agents.defaults.sandbox.docker.binds` / per-agent `docker.binds` in `host:container:ro|rw` form; "Default is read-write if you omit the mode; prefer `:ro`". Binds "pierce the sandbox filesystem". Sources outside workspace roots require `dangerouslyAllowExternalBindSources: true`; OpenClaw blocks `/etc`, `/proc`, `/sys`, `/dev`, `/root`, `/boot`, `/run`, `/var/run`, `docker.sock`, and `~/.aws`, `~/.ssh`, `~/.gnupg`, `~/.docker`, `~/.npm`, `~/.config`, `~/.netrc`, `~/.cargo` by default, with symlink-parent resolution [31][17].
- Host-side (no sandbox) guards: `tools.fs.workspaceOnly: true` restricts `read`/`write`/`edit`/`apply_patch` to the workspace; `tools.exec.applyPatch.workspaceOnly: true` (default). Docs: "Keep filesystem roots narrow - avoid broad roots like your home directory ... which can expose ... `~/.openclaw`" [17].
- SSH/OpenShell backends rely on the remote host for filesystem restrictions; `workspaceAccess` alone does not make remote shell paths read-only [30].
- Secrets on disk: `openclaw.json`, `state/openclaw.sqlite` and per-agent `openclaw-agent.sqlite` hold OAuth/API-key material in plaintext; "Treat the config directory and its backups as credentials" [32].

## 5. Multi-agent / per-channel isolation

- Multiple isolated agents per Gateway under `agents.entries.<id>` (each with own `workspace`, `agentDir`, SQLite session store and auth profiles; "Never reuse `agentDir` across agents") [33].
- `bindings[]` route inbound messages by `channel`, `accountId`, and `peer` ("most-specific wins"); channels can run multiple accounts (`channels.<ch>.accounts`) [33].
- Each agent can override `sandbox.*` and `tools.*`, giving profiles like "personal (no sandbox) / family (sandboxed, read-only) / public (sandboxed, no fs/shell)" [17][24].
- Cross-agent reach is **on by default**: `tools.agentToAgent.enabled` defaults `true` and session visibility defaults to `all`; restrict with `tools.sessions.visibility: "agent"|"tree"|"self"`, `tools.agentToAgent.allow`, or `enabled: false`. "An unsandboxed agent can still read a sandboxed agent's sessions" [17][33]. Since 2026.9.2, swarm orchestration is enabled by default with opt-out [34].
- DM isolation: `session.dmScope: "per-channel-peer"`; DM policy `pairing` (default), `allowlist`, `open`, `disabled`; groups allowlisted behind mention gates [26][35].

## 6. Model provider configuration and budgets

- Model refs are `provider/model`; primary via `agents.defaults.model.primary` (or string `agents.defaults.model`), fallbacks in `agents.defaults.model.fallbacks`; per-agent `agents.entries.*.model`; CLI `openclaw models set <provider/model>`, `openclaw models list --provider <id>` [36][37].
- Anthropic: `env.vars.ANTHROPIC_API_KEY` (or `openclaw onboard --anthropic-api-key`); docs example `agents: { defaults: { model: { primary: "anthropic/claude-opus-5" } } }`. Anthropic auth is per agent [38][39]. The docs give no explicit Haiku ref; discover the exact id with `openclaw models list --provider anthropic` (UNVERIFIED which Haiku id is in the current catalog).
- OpenAI: `openai/<model>` (fresh default `openai/gpt-5.6-sol`); OpenRouter: `OPENROUTER_API_KEY`, refs `openrouter/<provider>/<model>` (onboarding default `openrouter/auto`); Ollama: native `baseUrl: "http://host:11434"` (not `/v1`), `host.docker.internal` from a container; other local servers via `models.providers.<id>` with a base URL [39][40][41][42].
- Cheap-model knobs: `agents.defaults.utilityModel` (lower-cost model for internal tasks), `agents.defaults.modelPolicy.allow` (allowlist, e.g. `"anthropic/*"`), `models.providers.*.models[].contextTokens` (cap active input) [36][37].
- **Budgets: no built-in hard spend limit.** Usage tracking "pulls provider usage/quota directly from each provider's usage endpoint" and shows tokens and estimated USD via `/status`, `/usage off|tokens|full|cost`, `openclaw status --usage`, `openclaw models status`, and the Control UI Usage page; `messages.responseUsage` turns the per-reply footer on by default. Neither the usage-tracking nor token-use pages describe any enforcement of a daily/session spend cap [9][10]. The only "budgets" mentioned are (a) provider-side budgets that OpenClaw merely displays (Anthropic extra-usage, OpenRouter key limits, ClawRouter monthly budget) and (b) the runtime *context* budget (`contextTokens`, e.g. 272k default on GPT-5.5/5.6) [9][10]. Rate-limiting pages cover auth lockouts/control-plane throttles, not spend [43]. Recommended substitutes: provider-side spend limits/keys with caps, `modelPolicy.allow` + small primary/utility models, `contextTokens`, and monitoring via `openclaw status --usage` or OTel/Prometheus export [9][44].

## 7. Deployment

- Official images: `ghcr.io/openclaw/openclaw:latest` (primary) and Docker Hub mirror `openclaw/openclaw`; variants `slim`, `-browser`, `extended-stable*`, immutable version tags (e.g. `2026.9.3`) and dated `-rYYYYMMDD` refreshes rebuilt weekly for OS patches. Runs as non-root uid 1000 with `tini`; compose drops `NET_RAW`/`NET_ADMIN` and sets `no-new-privileges` [44][45].
- Setup: `scripts/docker/setup.sh` (from repo root) or the headless `openclaw onboard --non-interactive ... --gateway-auth token --gateway-token-ref-env OPENCLAW_GATEWAY_TOKEN` flow; Compose services `openclaw-gateway` and `openclaw-cli` [44].
- Port: one multiplexed port `18789` (`gateway.port`, `OPENCLAW_GATEWAY_PORT`); probes `/healthz`, `/startupz`, `/readyz` are unauthenticated [44].
- Env vars: `OPENCLAW_GATEWAY_TOKEN`, `OPENCLAW_GATEWAY_PORT`, `OPENCLAW_IMAGE`, `OPENCLAW_CONFIG_DIR` -> `/home/node/.openclaw`, `OPENCLAW_WORKSPACE_DIR`, `OPENCLAW_AUTH_PROFILE_SECRET_DIR`, `OPENCLAW_SANDBOX=1`, `OPENCLAW_DOCKER_SOCKET`, `OPENCLAW_EXTRA_MOUNTS`, `OPENCLAW_HOME_VOLUME`, `OPENCLAW_GATEWAY_BIND` (setup script defaults to `lan` for containers), `OPENCLAW_DISABLE_BONJOUR`, `OTEL_*`; plus provider keys such as `ANTHROPIC_API_KEY` [46][47].
- Hardening: `gateway.bind` = `loopback` (default) | `lan` | `tailnet` | `custom`; **container images default to an exposed bind — pair with auth**. Gateway auth is required by default and fail-closed; modes `token` (recommended), `password`, `trusted-proxy`, `none` (loopback only, not offered by onboarding). Tokens under 24 chars are flagged by `openclaw security audit`. Prefer Tailscale Serve (`tailscale.mode: "serve"`, `gateway.auth.allowTailscale`) or an SSH tunnel (`ssh -N -L 18789:127.0.0.1:18789`) over LAN binds; set `gateway.trustedProxies` behind a reverse proxy; enforce Docker port rules in the `DOCKER-USER` chain because published ports bypass host `INPUT` rules; `gateway.controlUi.allowedOrigins` required for non-loopback UI [48][49][50].
- Hetzner-specific page: cloud firewall admits only TCP 22, no public rule for 18789, reach the UI via SSH tunnel (`AllowTcpForwarding local`); default host paths `$HOME/.openclaw`, `$HOME/.openclaw/workspace`, `$HOME/.openclaw-auth-profile-secrets` [51].
- Copy/paste "hardened baseline in 60 seconds" is on the hardened-baseline page (loopback + token, `tools.profile: "messaging"`, deny runtime/fs/automation, `exec.security: "deny"`, `elevated.enabled: false`, `agentToAgent.enabled: false`, WhatsApp `dmPolicy: "pairing"`) [26].

## 8. Version, cadence, and recent breaking changes (as of 2026-09-10)

- npm dist-tags: `latest` = **2026.9.3**, `beta` = 2026.9.3, `extended-stable` = 2026.6.35. GitHub "latest" release: v2026.9.3 (2026-09-08) [11][12].
- Cadence observed from GitHub Releases: 2026.8.1 (Aug 31), 2026.8.2 (Sep 1), 2026.9.1 (Sep 3), 2026.9.2 (Sep 5), 2026.9.3 (Sep 8) — i.e. roughly every 2-3 days on the stable line, with betas in between; `extended-stable` is a trailing supported-month, package-only line ("final June 2026 Extended Stable (LTS) release" = 2026.6.35, Sep 10, security/reliability backports). Channels: `stable`, `extended-stable`, `beta`, `dev` via `update.channel` / `openclaw update --channel` [11][12][52].
- Breaking/migration notes relevant to a fresh install:
  - 2026.9.3: requires **Node >= 24.16.0 (24.x) or >= 26.1.0; Node 26 recommended**; policy tool vocabulary now uses core aliases + wildcard deny rules; local Gateway tokens generated by default; `skills.workshop.allowSymlinkTargetWrites` retired; several plugin-SDK import moves [53].
  - 2026.9.2: swarm orchestration enabled by default (opt-out); cross-agent session access defaults to all-session visibility [34].
  - 2026.8.1: `codex/*` and `openai-codex/*` model refs migrate to `openai/*`; OpenProse plugin removed; several providers moved from bundled to optional; run `openclaw doctor --fix` [54].
  - Older key renames still visible in docs: tool id `image` -> `view_image`, `update_plan` -> `progress_card`, `models.pricing` removed, legacy `bridge.*` removed (schema validation fails until stripped) — all handled by `openclaw doctor --fix` [7][36][55].

## Open questions / unverified

- Exact current Anthropic Haiku model id in OpenClaw's catalog: UNVERIFIED (docs only show `anthropic/claude-opus-5` and Sonnet/Opus 4.6 examples).
- Whether any plugin (e.g. ClawRouter) enforces a hard spend cap upstream of OpenClaw: not documented in OpenClaw docs; treat as UNVERIFIED.
- The 2026.9.1 and 2026.9.2 release pages had no dedicated "Breaking changes" section in the fetched content; the 9.2 defaults change is from the releases index summary [11][34].
- The `docker-compose.yml` itself was not read; port/volume claims come from the docs pages, not the compose file.
- ctx7 could not be used (read-only npm cache in this sandbox); all citations are direct doc/GitHub reads.

## Sources (all accessed 2026-09-10)

1. https://docs.openclaw.ai/concepts/architecture
2. https://docs.openclaw.ai/web/control-ui
3. https://docs.openclaw.ai/gateway/sandboxing
4. https://docs.openclaw.ai/gateway/sandboxing/what-gets-sandboxed
5. https://docs.openclaw.ai/gateway/sandboxing/modes-scope-and-backend
6. https://docs.openclaw.ai/gateway/sandboxing/docker-backend
7. https://docs.openclaw.ai/gateway/config-tools/tool-policy
8. https://docs.openclaw.ai/gateway/sandbox-vs-tool-policy-vs-elevated
9. https://docs.openclaw.ai/concepts/usage-tracking
10. https://docs.openclaw.ai/reference/token-use
11. https://api.github.com/repos/openclaw/openclaw/releases and https://github.com/openclaw/openclaw/releases
12. https://registry.npmjs.org/openclaw (dist-tags and publish times)
13. https://docs.openclaw.ai/gateway/security/network-exposure
14. https://docs.openclaw.ai/channels
15. https://docs.openclaw.ai/gateway/configuration-reference
16. https://docs.openclaw.ai/gateway/security
17. https://docs.openclaw.ai/gateway/security/tool-permissions
18. https://docs.openclaw.ai/concepts/multi-agent
19. https://docs.openclaw.ai/gateway/config-gateway (gateway.roles)
20. https://docs.openclaw.ai/gateway/sandboxing/images-and-setup
21. https://docs.openclaw.ai/gateway/config-agents/sandbox
22. https://docs.openclaw.ai/gateway/sandboxing/docker-backend#sandboxed-browser
23. https://docs.openclaw.ai/install/docker/compose-operations
24. https://docs.openclaw.ai/tools/multi-agent-sandbox-tools
25. https://docs.openclaw.ai/tools/exec
26. https://docs.openclaw.ai/gateway/security/hardened-baseline
27. https://docs.openclaw.ai/gateway/security/network-exposure#insecure-dangerous-flags
28. https://docs.openclaw.ai/tools/elevated
29. https://docs.openclaw.ai/tools
30. https://docs.openclaw.ai/gateway/sandboxing/workspace-access
31. https://docs.openclaw.ai/gateway/sandboxing/multiple-folders-for-one-agent
32. https://docs.openclaw.ai/install/docker/networking-and-storage
33. https://docs.openclaw.ai/concepts/multi-agent
34. https://github.com/openclaw/openclaw/releases/tag/v2026.9.2
35. https://docs.openclaw.ai/gateway/security/access-control
36. https://docs.openclaw.ai/concepts/models
37. https://docs.openclaw.ai/concepts/model-providers/quick-rules
38. https://docs.openclaw.ai/providers/anthropic
39. https://docs.openclaw.ai/concepts/model-providers/official-provider-plugins
40. https://docs.openclaw.ai/providers/openrouter
41. https://docs.openclaw.ai/providers/ollama
42. https://docs.openclaw.ai/gateway/config-runtime
43. https://docs.openclaw.ai/gateway/security/rate-limiting
44. https://docs.openclaw.ai/install/docker
45. https://docs.openclaw.ai/install/docker/compose-operations#weekly-image-refreshes
46. https://docs.openclaw.ai/install/docker/environment-variables
47. https://docs.openclaw.ai/install/docker/networking-and-storage#storage-and-persistence
48. https://docs.openclaw.ai/gateway/config-gateway
49. https://docs.openclaw.ai/gateway/security/network-exposure#gateway-websocket-auth
50. https://docs.openclaw.ai/gateway/security/network-exposure#docker-port-publishing-with-ufw
51. https://docs.openclaw.ai/install/hetzner
52. https://docs.openclaw.ai/install/development-channels
53. https://github.com/openclaw/openclaw/releases/tag/v2026.9.3
54. https://github.com/openclaw/openclaw/releases/tag/v2026.8.1
55. https://docs.openclaw.ai/gateway/config-tools/built-in-tools

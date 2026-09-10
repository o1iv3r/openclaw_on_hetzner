# OpenClaw Signal channel and OpenAI spend limits

Researched 2026-09-10 from primary sources only (OpenClaw docs/repo, OpenAI developer docs and help center). Inline citations [n] refer to the Sources list.

## Summary

- **Signal channel = signal-cli behind an HTTP API.** OpenClaw does not embed libsignal; the `@openclaw/signal` plugin talks to `signal-cli` (native daemon, JSON-RPC + SSE) or to the `bbernhard/signal-cli-rest-api` container (REST + WebSocket) [1]. On Linux x86-64 the setup wizard downloads the native GraalVM build, so Java is **not** required; only the JVM build needs a JRE [1].
- **No dedicated number strictly required, but recommended.** Path A links signal-cli as a secondary device to an existing Signal account by QR (`signal-cli link -n "OpenClaw"`, no SMS/captcha). Path B registers a dedicated bot number (SMS + captcha). Caveat: on your personal account the bot ignores your own messages (loop protection), so "I text the bot and it replies" needs a separate bot number [1].
- **Not in the official Docker image.** Neither signal-cli nor the Signal plugin is bundled (default images bundle only `codex` and `diagnostics-otel`) [2][3]. On a Docker host the practical layout is a second container (`bbernhard/signal-cli-rest-api`, `MODE=json-rpc`) plus `transport.kind: "container"` [1].
- **Access control defaults to pairing**: `channels.signal.dmPolicy` defaults to `pairing`; unknown senders get a 1-hour code, approved via `openclaw pairing approve signal <CODE>`; `allowFrom` accepts E.164 or `uuid:<id>` [1].
- **OpenAI does offer a hard monthly spend limit.** Org- and project-level hard spend limits return HTTP `429` (`organization_spend_limit_exceeded` / `project_spend_limit_exceeded`) once tracked spend reaches the amount; spend *alerts* are a separate, notify-only feature. Enforcement is not instantaneous [5][6].
- **Cheapest chat-capable models (USD per 1M tokens, Standard tier, 2026-09-10):** `gpt-5-nano` $0.05 in / $0.005 cached / $0.40 out; `gpt-5.4-nano` $0.20 / $0.02 / $1.25; `gpt-5-mini` $0.25 / $0.025 / $2.00; `gpt-5.4-mini` $0.75 / $0.075 / $4.50. Prompt caching is on by default and cached input is priced at ~10% of normal input for these models [7][8].

## Question A: OpenClaw Signal channel on a headless Linux server

### Library and runtime
- "Signal is a downloadable channel plugin (`@openclaw/signal`). The gateway talks to `signal-cli` over HTTP: either the native daemon (JSON-RPC + SSE) or the bbernhard/signal-cli-rest-api container (REST + WebSocket). OpenClaw does not embed libsignal." [1]
- Install: `openclaw plugins install @openclaw/signal` (npm first, ClawHub fallback), then `openclaw channels add` [1].
- The wizard "detects whether `signal-cli` is on `PATH` and, when missing, offers to install it: downloads the official native GraalVM build on Linux x86-64, or installs via Homebrew on macOS and other architectures." Manual install: fetch `signal-cli-${VERSION}-Linux-native.tar.gz` from AsamK/signal-cli releases into `/opt`. "If you use the JVM build (`signal-cli-${VERSION}.tar.gz`), install a JRE first. Keep `signal-cli` updated; upstream notes old releases can break as Signal server APIs change." [1]
- Non-interactive: `openclaw channels add --channel signal --signal-number <e164> [--http-host <host>] [--http-port <port>]` (daemon default `127.0.0.1:8080`) [1].

### Number model: dedicated number vs. linked existing account
- "The gateway connects to a Signal device: the `signal-cli` account. Running the bot on your personal Signal account makes it ignore your own messages (loop protection). For 'I text the bot and it replies,' use a separate bot number." Docs recommend "Use a separate Signal number for the bot (recommended)." [1]
- **Path A (QR link, fastest, no SMS/captcha):** install signal-cli, run `signal-cli link -n "OpenClaw"`, scan the QR in the Signal app, configure and start the gateway [1]. On a headless server the QR is rendered in the terminal, so you need an SSH session that can show it (or the same delivery problem the WhatsApp docs describe) [1][4].
- **Path B (dedicated number, SMS, Linux):** `signal-cli -a +<BOT_PHONE_NUMBER> register`; if a captcha is required ("browser access is needed"), open `https://signalcaptchas.org/registration/generate.html`, copy the `signalcaptcha://...` link, and run `register --captcha '<URL>'` then `verify <VERIFICATION_CODE>`; "Run from the same external IP as the browser session when possible (captcha tokens expire quickly)." [1]
- Warning: "Registering a phone number account with `signal-cli` can de-authenticate the main Signal app session for that number. Prefer a dedicated bot number, or use QR link mode to keep your existing phone app setup." [1]

### Config keys (`channels.signal.*`) [1]
- `enabled`, `account` (E.164 bot number), `accountUuid` (optional; native @mention detection and loop protection).
- `transport.kind`: `managed-native` (OpenClaw starts signal-cli; JSON-RPC at `/api/v1/rpc`, SSE at `/api/v1/events`) | `external-native` (already-running daemon; `url` required) | `container` (bbernhard REST `/v2/send` + WebSocket `/v1/receive/{account}`; `url` required). Also `transport.cliPath`, `configPath`, `httpHost`, `httpPort`, `startupTimeoutMs` (default 30000), `receiveMode` (`on-start|manual`), `ignoreStories`.
- Access: `dmPolicy` (`pairing|allowlist|open|disabled`, default `pairing`), `allowFrom` (E.164 or `uuid:<id>`, `"*"` for open), `groupPolicy` (`open|allowlist|disabled`, default `allowlist`), `groupAllowFrom`, `groups.<id>.requireMention/tools`.
- Behaviour: `textChunkLimit` (4000), `mediaMaxMb` (8), `ignoreAttachments`, `historyLimit` (50), `dmHistoryLimit`, `replyToMode` (`off|first|all|batched`), `sendReadReceipts`, `reactionLevel`, `reactionNotifications`, `markdown.tables`, `streaming.chunkMode`, `aliases`, `defaultTo`, `configWrites` (set `false` to stop `/config set` writing the file), per-account overrides under `accounts.<id>`.

### Who may message the agent
- Default `dmPolicy: "pairing"`: "Unknown senders get a pairing code; messages are ignored until approved (codes expire after 1 hour)." Approve with `openclaw pairing list signal` / `openclaw pairing approve signal <CODE>`; 👍/👎 reactions on the pairing message approve/deny. Hardening advice: keep `dmPolicy: "pairing"` unless broader access is explicitly wanted [1].

### Docker: extra container needed
- The repo `Dockerfile` installs no signal-cli or JRE, and the Docker install doc says "The default images bundle the `codex` and `diagnostics-otel` plugins" only [2][3]. So the Signal plugin must be installed into the OpenClaw container, and signal-cli must run somewhere else.
- Recommended layout on a Docker host: a `signal-cli-rest-api` service (`image: bbernhard/signal-cli-rest-api`, `MODE: json-rpc`, volume at `/home/.local/share/signal-cli`) and `openclaw channels add --channel signal --signal-number +... --http-url http://signal-cli:8080 --signal-transport container`. "The container **must** run with `MODE=json-rpc` for real-time message receiving. Register or link your Signal account inside the container before connecting OpenClaw." With `MODE=normal`, `/v1/about` looks healthy but `/v1/receive/{account}` will not WebSocket-upgrade [1].
- Alternative: run the native daemon on the host (`external-native`) and point the container at its URL; the docs suggest this for "slow JVM cold starts, container init, shared CPUs" [1].

### Known limitations / caveats [1]
- Own messages ignored on a personal account (loop protection); separate number needed for self-chat use.
- SMS registration can log out the phone's Signal app for that number; captcha needs a browser and ideally the same public IP as the server.
- signal-cli must be kept current or it can stop working when Signal's server API changes.
- Read receipts only for DMs, not groups; group replies require mention gating (`requireMention`) by default.
- Container mode supports the same operations only "where the container exposes matching APIs".

### WhatsApp by comparison (fallback)
WhatsApp uses the Baileys WhatsApp Web library, the gateway owns the linked session, and "Login is QR-only" via `openclaw channels login --channel whatsapp`; "On remote or headless hosts, have a reliable path to deliver the live QR to the phone before starting login". A separate number is recommended but personal-number/self-chat setups are "fully supported". Same `dmPolicy` / `allowFrom` / pairing model. No extra binary or container is needed: it runs inside the OpenClaw process. The docs do not discuss account-ban risk from the unofficial client [4].

## Question B: OpenAI hard spend limits and cheapest model pricing

### Hard spend limits: yes, and they block requests
- Official guide: "Use spend alerts to track monthly API costs. To stop traffic after tracked spend reaches a configured amount, enforce a hard spend limit for your organization or an individual project." "An organization hard limit applies to API traffic across all projects in the organization. A project hard limit applies only to API traffic billed to that project." [5]
- Effect: "Reaching an organization hard limit returns a `429` error with the `organization_spend_limit_exceeded` code. Reaching a project hard limit returns a `429` error with the `project_spend_limit_exceeded` code." Spend *alerts* only notify. "Enforcement is not instantaneous, so recorded spend can slightly exceed the configured amount." [5]
- Help center: "If a hard limit caused an error, someone with permission to manage the relevant settings can raise or remove it if spending should continue. Otherwise, it resets with the next monthly cycle." Both org and project limits can apply [6].
- Where: organization limits at `https://platform.openai.com/settings/organization/limits`; project limits under the project's Limits settings. Requires permission to manage org/project settings [5].
- Separate from the tier-based "approved monthly usage limit" OpenAI itself sets (Tier 1 $100/mo ... Tier 5 $200,000/mo) [9].

### Cheapest chat-capable models (Standard tier, USD per 1M tokens, pricing page 2026-09-10) [7]
| model id | input | cached input | output |
|---|---|---|---|
| `gpt-5-nano` | 0.05 | 0.005 | 0.40 |
| `gpt-4.1-nano` | 0.10 | 0.025 | 0.40 |
| `gpt-4o-mini` | 0.15 | 0.075 | 0.60 |
| `gpt-5.4-nano` | 0.20 | 0.02 | 1.25 |
| `gpt-5-mini` | 0.25 | 0.025 | 2.00 |
| `gpt-4.1-mini` | 0.40 | 0.10 | 1.60 |
| `gpt-5.4-mini` | 0.75 | 0.075 | 4.50 |

- Prices are USD only; no EUR on the official page [7]. Batch API is roughly 50% of Standard (e.g. `gpt-5-nano` input $0.025) [7].
- Prompt caching: "Prompt caching is enabled by default for supported OpenAI models." Cached input is "discounted up to 90%"; for GPT-5.6+ cached reads cost "0.1× that rate" with a 1,024-token minimum cacheable prefix [8]. The pricing table shows cached input at 10% of input for the gpt-5.x mini/nano models [7].

## UNVERIFIED / not found in official docs
- Which of `gpt-5-nano` / `gpt-5.4-nano` / `gpt-5-mini` is the better agent model, and whether OpenClaw's OpenAI provider plugin lists them as defaults, was not checked here.
- Whether the monthly spend-limit reset is UTC-based: not stated on the spend-limits page [5].
- EUR pricing: OpenAI's page shows USD only; any EUR figure would be a conversion.
- Plugin persistence: whether `openclaw plugins install @openclaw/signal` inside the Docker container survives image upgrades without a volume or a source-built image (`OPENCLAW_EXTENSIONS`) was not verified [3].
- Signal account ban / rate-limit risk for bots and minimum signal-cli version: not in the OpenClaw docs; upstream signal-cli README/wiki are referenced but were not read [1].
- WhatsApp ban risk for the unofficial Baileys client: not discussed in OpenClaw docs [4].

## Sources (all accessed 2026-09-10)

1. https://docs.openclaw.ai/channels/signal (raw: https://raw.githubusercontent.com/openclaw/openclaw/main/docs/channels/signal.md)
2. https://raw.githubusercontent.com/openclaw/openclaw/main/Dockerfile
3. https://docs.openclaw.ai/install/docker (raw: https://raw.githubusercontent.com/openclaw/openclaw/main/docs/install/docker.md)
4. https://docs.openclaw.ai/channels/whatsapp
5. https://developers.openai.com/api/docs/guides/spend-limits
6. https://help.openai.com/en/articles/6614457-troubleshooting-api-usage-and-spend-limits (via search snippets; page returns 403 to direct fetch)
7. https://developers.openai.com/api/docs/pricing (redirect target of https://openai.com/api/pricing/)
8. https://developers.openai.com/api/docs/guides/prompt-caching
9. https://developers.openai.com/api/docs/guides/rate-limits

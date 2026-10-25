# OpenClaw Slack channel

Researched 2026-10-25 from OpenClaw's docs at the pinned release (`v2026.10.6` tag). Inline citations [n] refer to the Sources list. Config as used: `config/openclaw.json5`; explanation: walkthrough 05.

## Summary

- Socket Mode needs `botToken` and `appToken`; HTTP mode needs `botToken` plus `signingSecret` and a public Request URL. Both tokens accept SecretRef objects, and `SLACK_BOT_TOKEN` / `SLACK_APP_TOKEN` are the default account's env fallback [1].
- Slack is an external plugin, `openclaw plugins install @openclaw/slack`, not in the image [6]. Use `npm:@openclaw/<plugin>@<version>` for a deterministic, pinned source; "Prefer pinned versions for reproducible production installs" [9]. Found live (2026.10.6): with `OPENCLAW_CONFIG_READONLY=1` the install refuses ("Config is externally managed"), and an installed but unlisted plugin is not loaded: "external plugin "slack" is installed without explicit trust. Add plugins.entries.slack.enabled=true". The push installs against a throwaway config copy; the install writes only `plugins.entries.slack.enabled: true` there, which the committed config carries.
- Without a `channels.slack` block the gateway does not start Slack from `SLACK_*` variables alone [2].
- `dmPolicy`: `pairing` (default) | `allowlist` | `open` (needs `"*"` in `allowFrom`) | `disabled`. `allowFrom` is the canonical DM allowlist; `dm.policy` / `dm.allowFrom` are legacy [2].
- `groupPolicy`: `open` | `allowlist` | `disabled`. Channel keys must be stable Slack IDs; group DMs (`dm.groupEnabled`) default off [2].
- Inbound authorization is by Slack user ID; name matching needs `dangerouslyAllowNameMatching: true` [2].
- Command and directive authorization: "If `commands.allowFrom` is set, it is the only allowlist used. Otherwise authorization comes from channel allowlists, pairing, and always-on access-group enforcement" [3].
- Slack slash commands: one configured command (`channels.slack.slashCommand`: `enabled`, `name: "openclaw"`, `sessionPrefix: "slack:slash"`, `ephemeral: true`), used as `/openclaw /help`. Native per-command registration is off for Slack under `commands.native: "auto"` and needs extra manifest entries. Slash sessions use keys like `agent:<agentId>:slack:slash:<userId>` "and still route command executions to the target conversation session" [4].
- Ack reaction: shortcode, resolved from `channels.slack.ackReaction`, then `messages.ackReaction`, then the agent identity emoji, else `"eyes"` [4].
- Config values may reference env vars as `${VAR_NAME}` (uppercase only); missing or empty ones stay unresolved and warn [5].

## Keys used here

| Key | Value | Source |
|---|---|---|
| `channels.slack.mode` | `"socket"` | [1] |
| `channels.slack.appToken`, `botToken` | env SecretRef `SLACK_APP_TOKEN`, `SLACK_BOT_TOKEN` | [1][6] |
| `channels.slack.dmPolicy` | `"allowlist"` | [2] |
| `channels.slack.allowFrom` | `["${SLACK_OPERATOR_USER_ID}"]` | [2][5] |
| `channels.slack.groupPolicy` | `"disabled"` | [2] |
| `channels.slack.slashCommand` | `{ enabled: true, name: "openclaw" }` | [4] |
| `channels.slack.configWrites` | `false` ("blocks Slack-initiated config writes") | [1] |

## Not used, and why

- `pairing`: unknown senders get a code the operator can approve [7]; the spec wants strangers ignored outright.
- `commands.ownerAllowFrom`: owner-only surfaces (`/config`, `/restart`, `/update`, `/loop`, ...) stay without an owner. `/think` and session-scope `/model` need only an authorized sender [3].
- `channels.slack.commands.native`: one command per OpenClaw command in Slack's menu; needs manifest changes and adds nothing the single `/openclaw` command lacks [4].
- `agents.defaults.modelSelectionScope`: unset means `/model` changes only the session [8].

## Unverified

- Whether a message from a non-allowlisted user leaves any trace beyond a debug log line: not stated; checked live instead (walkthrough 05, step 7).

## Sources (all accessed 2026-10-25, tag v2026.10.6)

1. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/gateway/config-channels/workplace-chat.md
2. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/channels/slack/access-control.md
3. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/tools/slash-commands.md
4. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/channels/slack/messaging.md
5. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/gateway/configuration/environment-variables.md
6. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/channels/slack/setup.md
7. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/channels/pairing.md
8. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/gateway/config-agents/models.md
9. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/tools/plugin.md

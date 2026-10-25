# OpenAI GPT-5.6 model ids and OpenClaw reasoning control

Researched 2026-09-10. Primary sources only (OpenAI developer docs, OpenAI announcements, docs.openclaw.ai).

**Update 2026-10-23: the spec now uses `gpt-6-luna`.** The OpenAI project's key lists exactly two models (`GET /v1/models`): `gpt-6-luna` and `gpt-6.1-sol`. The spec (#2) makes `gpt-6-luna` the primary and utility model and allows only those two. The GPT-5.6 findings below are kept for the reasoning-control and chat-command parts, which do not depend on the model generation.

## Update 2026-10-25 (#7): GPT-6 Luna and GPT-6.1 Sol in OpenClaw 2026.10.6

From OpenClaw's docs at the pinned tag [15][16][17][18]; the key's model list was re-checked the same day and is still exactly the two.

| Model | Input / cache read / cache write / output (USD per 1M) | Reasoning efforts | Notes |
|---|---|---|---|
| `openai/gpt-6-luna` | 0.10 / 0.01 / 0.125 / 0.50 | none, low, medium, high, xhigh, max; OpenClaw defaults to medium; `/think off` sends `none` | Responses API, text + image, 1,050,000 context, 128,000 output; OpenClaw keeps a 272,000-token active input budget [15] |
| `openai/gpt-6.1-sol` | 2 / 0.10 / 2.50 / 10 (above 272K input: input and cache ×2, output ×1.5) | low, medium (default), high, xhigh, max; cannot disable reasoning: `off` does not send `none`, `minimal` maps to `low` | same context and output limits [15] |

Config keys this changes relative to the GPT-5.6 notes below:

- **The allowlist is `agents.defaults.modelPolicy.allow`**, not `agents.defaults.models`. "If `agents.defaults.modelPolicy.allow` is non-empty, it becomes the allowlist for `/model`, session overrides, and `--model`. Selecting a model outside that allowlist returns before any normal reply is generated." Refusal text: `Model override "provider/model" is not allowed by agents.defaults.modelPolicy.allow.` Entries in `agents.defaults.models` set aliases and per-model params; "Adding entries does not restrict model overrides" [16][17].
- `agents.defaults.utilityModel` defaults to the provider's small model, for OpenAI `gpt-5.6-luna`, which this key cannot use; set it explicitly [16].
- `agents.defaults.thinkingDefault` values unchanged; a per-model `params.thinking` ranks below the agent's `thinkingDefault` [16].
- **Runtime.** With `agentRuntime` unset or `auto`, the exact official Platform HTTPS endpoint with `openai-responses` means "Codex may be selected", i.e. the bundled Codex app-server harness. "An explicit `agentRuntime.id: "openclaw"` keeps a Codex-eligible route on OpenClaw." Set per model at `agents.defaults.models["openai/<model>"].agentRuntime` [18][16].
- API key: the docs' own API-key example sets only `OPENAI_API_KEY` in the environment and a primary model [19]; that is what the gateway does.
- `/think` on Slack goes through the app's slash command: `/openclaw /think high` (see the Slack note).

## Summary

- `gpt-5.6-luna` **exists** and is an official OpenAI API model id (cheapest GPT-5.6 tier, $0.20/$0.02/$1.20 per 1M input/cached/output) [3][5].
- The GPT-5.6 family is `gpt-5.6-sol` (flagship; `gpt-5.6` is an alias for it), `gpt-5.6-terra` (balanced), `gpt-5.6-luna` (cost-sensitive), plus `gpt-5.6-cyber` (security, restricted) [1][2][3][4][5].
- All three general tiers: 1,050,000-token context, 128,000 max output, knowledge cutoff 2026-02-16, `reasoning.effort` ∈ {none, low, medium (default), high, xhigh, max} [2][3][4].
- OpenClaw: reasoning effort is changeable from any chat channel with `/think <level>` (inline = one message; sent alone = persists for the session); `/model <provider/model>` switches model per session (`-a`/`-g` widen scope, owner/admin only) [7][8][9].
- Default effort config keys: `agents.defaults.thinkingDefault`, `agents.entries.<agent>.thinkingDefault`, and per-model `agents.defaults.models["<provider>/<model>"].params.thinking` [8][9].
- OpenClaw's own default OpenAI model is `openai/gpt-5.6-sol`; its utility/small-model default for OpenAI is `gpt-5.6-luna` [10][11].

## A. OpenAI GPT-5.6 model ids (official docs)

| Model id | OpenAI description | Input / cached / output (USD per 1M) | Long context (>272K input) | Context / max out |
|---|---|---|---|---|
| `gpt-5.6-sol` (alias `gpt-5.6`) | "Flagship model for complex professional work"; "roughly corresponds to the unsuffixed model tier used in earlier GPT-5 families" | 4.00 / 0.40 / 20.00 | 8.00 / 0.80 / 30.00 | 1,050,000 / 128,000 |
| `gpt-5.6-terra` | "designed for workloads that balance intelligence and cost"; "roughly corresponds to the mini model tier" | 2.00 / 0.20 / 12.00 | 4.00 / 0.40 / 18.00 | 1,050,000 / 128,000 |
| `gpt-5.6-luna` | "designed for cost-sensitive, high-volume workloads"; "roughly corresponds to the nano model tier" | 0.20 / 0.02 / 1.20 | 0.40 / 0.04 / 1.80 | 1,050,000 / 128,000 |
| `gpt-5.6-cyber` | "most advanced cybersecurity model for authorized vulnerability research" | 12.50 / 1.25 / 75.00 | n/a | not checked |

Sources: pricing page [1], model pages [2][3][4], models index [5]. Batch and Flex rows on the pricing page show the same values as Standard for these three models [1]. The pricing page has a "Short context / Long context" split; the model pages state the long-context rate applies to "prompts exceeding 272K input tokens" [1][3]. Knowledge cutoff for all three: February 16, 2026 [2][3][4]. `reasoning.effort` supports "none, low, medium (default), high, xhigh, and max" on each [2][3][4]. Note the model pages do NOT list `minimal`.

Suffix meaning per OpenAI: the model pages map the tiers to earlier families (Sol = unsuffixed/standard, Terra = mini, Luna = nano) [2][3][4]. OpenAI's announcement (preview 2026-06-26, GA 2026-07-09) describes "Sol, our flagship model; Terra, a balanced model for everyday work; and Luna, a fast and affordable model" and states the version number "identifies a model's generation, while Sol, Terra, and Luna identify durable capability tiers that can advance on their own cadence" [6][13]. OpenAI does not explain the etymology of the names in any official page fetched. Current pricing is lower than launch pricing (launch: Sol 5/30, Terra 2.50/15, Luna 1/6; OpenAI announced an 80% cut for Luna on 2026-07-30) [13][14]. Other GPT-5.x ids still on the pricing page: gpt-5.5, gpt-5.5-pro, gpt-5.4(-mini/-nano/-pro), gpt-5.3-codex, gpt-5.2(-pro), gpt-5.1, gpt-5(-mini/-nano/-pro), gpt-5-search-api; the next generation is `gpt-6-astra` (10/1/50) [1].

## B. OpenClaw: reasoning effort and model switching from chat

**Changing effort from a channel.** `/think <level|default>` (aliases `/thinking`, `/t`, and inline `/think:<level>`) sets the thinking level. Embedded in a normal message it is a one-message hint; "Send a message that is only the directive ... e.g. /think:medium" to persist it for the session; `/think default` (aliases inherit/clear/reset/unpin) clears the session override [7][8]. Levels: `off | minimal | low | medium | high | xhigh | adaptive | max | ultra`; "adaptive, xhigh, max, and ultra are only advertised for provider/model/runtime profiles that support them"; "adaptive falls back to medium on non-adaptive models, while xhigh and max fall back to the largest supported non-off level for the selected model" [8]. Authorization: authorized senders only [7]. Related: `/reasoning [on|off|stream]` toggles visibility of reasoning (not effort) and is flagged as risky in groups; `/verbose on|off|full`; `/fast [status|auto|on|off|default]` [7].

**Mapping to OpenAI.** "OpenAI GPT models map /think through the selected model and auth route's effort support, with /think off sending explicit reasoning.effort: 'none' on supported OpenAI Platform/API-key routes" [8]. For the GPT-5.6 tiers: "OpenClaw recognizes the exact openai/gpt-5.6-sol, openai/gpt-5.6-terra, and openai/gpt-5.6-luna model ids" and "All three expose xhigh and max reasoning in the current catalog" [10]. For GPT-6 Astra: supported efforts are low/medium/high/xhigh/max, "an existing minimal setting maps to low", "off never sends the unsupported none effort", and OpenClaw defaults Astra to `low` [10]. The docs do not state a GPT-5.6-specific default level; absent config, OpenAI's server default is `medium` [2][10]. (Whether OpenClaw sends `minimal` unchanged to GPT-5.6 is not stated; OpenAI's GPT-5.6 pages do not list `minimal`.)

**Config keys for default effort** (precedence: per-message > session override > per-agent > global) [8][9]:
- `agents.defaults.thinkingDefault: "low"` (values off|minimal|low|medium|high|xhigh|adaptive|max) [9].
- `agents.entries.<agent>.thinkingDefault` overrides the global default for one agent [9].
- `agents.defaults.models["<provider>/<model>"].params.thinking` for a per-model default [8].
- `agents.defaults.reasoningDefault: "off"|"on"|"stream"` and `verboseDefault: "off"|"on"|"full"` control visibility/verbosity only [9].
- There is no `models.providers.openai.*` reasoning-effort key documented; provider-level `models.providers.<id>.models[]` entries carry catalog metadata (e.g. `contextWindow`, `contextTokens`), and "xhigh" may be included there "for custom endpoints that truly accept it" so OpenClaw exposes `/think xhigh` for that model [8][9].

**Switching model per session.** `/model [name|default|list|status] [-s|--session|-a|--agent|-g|--global]`; "Without a flag ... /model <model> changes only the current session, including for owners/admins"; `-a` updates `agents.entries.<agent>.model`, `-g` updates `agents.defaults.model` (owner/admin required); `agents.defaults.modelSelectionScope: "session"|"agent"|"global"` changes the default scope [7][9][11]. `/models [provider]` lists available models [7]. Examples in docs: `/model openai/gpt-5.4`, `/model default -s` [11]. Default model config: `agents.defaults.model.primary` (or plain string) plus `agents.defaults.model.fallbacks` tried in order; `agents.defaults.utilityModel` defaults to the provider's small model (OpenAI -> `gpt-5.6-luna`) [11]. "The bare direct-API openai/gpt-5.6 alias remains supported and resolves to the Sol tier"; fresh OpenAI setups get `openai/gpt-5.6-sol`; if GPT-5.6 access is missing OpenClaw "surfaces the upstream access error and does not silently replace a GPT-5.6 selection with GPT-5.5" [10][11].

## Unverified / not found

- Etymology of Sol/Terra/Luna: not explained on any official OpenAI page fetched (only tier positioning is documented).
- Exact OpenClaw level-to-effort table for GPT-5.6 (e.g. what `minimal` and `ultra` send): not stated on the pages fetched; only the general rule and the Astra-specific rule are documented [8][10].
- `gpt-5.6-cyber` context window and access requirements: not fetched.
- openai.com blog posts and help.openai.com return 403 to direct fetch; their content is cited via search-result snippets and the OpenAI Developer Community staff post [6][13][14].

## Sources (all accessed 2026-09-10)

1. https://developers.openai.com/api/docs/pricing (redirect target of https://openai.com/api/pricing/)
2. https://developers.openai.com/api/docs/models/gpt-5.6-sol (also served at .../models/gpt-5.6)
3. https://developers.openai.com/api/docs/models/gpt-5.6-luna
4. https://developers.openai.com/api/docs/models/gpt-5.6-terra
5. https://developers.openai.com/api/docs/models
6. https://community.openai.com/t/introducing-gpt-5-6-series-sol-terra-and-luna/1384931 (OpenAI staff post, 2026-06-26)
7. https://docs.openclaw.ai/tools/slash-commands (raw: https://raw.githubusercontent.com/openclaw/openclaw/main/docs/tools/slash-commands.md)
8. https://docs.openclaw.ai/tools/thinking
9. https://docs.openclaw.ai/gateway/config-agents and https://docs.openclaw.ai/gateway/config-agents/models
10. https://docs.openclaw.ai/providers/openai/models
11. https://docs.openclaw.ai/concepts/models (raw: https://raw.githubusercontent.com/openclaw/openclaw/main/docs/concepts/models.md)
12. https://docs.openclaw.ai/gateway/configuration-reference (index only; defers to config-agents)
13. https://openai.com/index/gpt-5-6/ and https://openai.com/index/previewing-gpt-5-6-sol/ (403 to direct fetch; quoted via search snippets)
14. https://help.openai.com/en/articles/20001325-a-preview-of-gpt-5-6-sol-terra-and-luna (403 to direct fetch; via search snippets)

Added 2026-10-25, OpenClaw docs at tag v2026.10.6:

15. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/providers/openai/models.md
16. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/gateway/config-agents/models.md
17. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/concepts/models.md
18. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/providers/openai/runtimes.md
19. https://raw.githubusercontent.com/openclaw/openclaw/v2026.10.6/docs/providers/openai/setup.md

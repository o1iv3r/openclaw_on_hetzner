# Runbook

What to do, and check, on the live system. Creating, upgrading and taking down the server are in the [README](../README.md). Shortcut used below, from walkthrough 03: `s` runs a command on the server as the service user.

## Reading token usage

Two views, and they answer different questions. OpenClaw counts what it sent; OpenAI counts what it bills, and only OpenAI's number counts against the Token Budget.

**From OpenClaw** (estimates from its own session logs):

| Where | What it shows |
|---|---|
| `/openclaw /status` in Slack | This conversation: model, thinking level, tokens in context, estimated cost |
| `/openclaw /usage cost` in Slack | Estimated cost today, last 30 days, and this conversation |
| `/openclaw /usage tokens` in Slack | Adds a token line under every reply from now on; `/openclaw /usage off` removes it |
| Web UI → **Usage** (`scripts/tunnel.sh`) | Tokens and estimated cost per day, session and model, last 30 days by default |
| `s podman exec openclaw-gateway openclaw gateway usage-cost` | The same totals on the command line |

**Keeping a conversation small.** Every turn resends the conversation so far, so a long one costs more per message. `/openclaw /new` archives it and starts an empty one (`/openclaw /new sol` starts it on Sol), without a model call. `/openclaw /compact` keeps going with a summary in place of the history; writing the summary is one model call. Your Slack DM and the web UI's chat are the same conversation.

**Scheduled turns you did not ask for.** OpenClaw ships a Heartbeat, an agent turn every 30 minutes in your conversation. The config turns it off (`agents.defaults.heartbeat.every: "0m"`), and the smoke test checks that it stays off. One built-in job stays on: *Memory Dreaming Promotion*, one turn a day at 03:00 UTC, which moves often-recalled notes into the agent's `MEMORY.md`. `s podman exec openclaw-gateway openclaw automations list --all` shows every scheduled job, yours and OpenClaw's.

These are estimates: OpenClaw multiplies tokens by its price table. They miss calls made outside OpenClaw with the same key (there should be none) and can lag OpenAI's prices.

**From OpenAI** (what is billed): [platform.openai.com/usage](https://platform.openai.com/usage), filtered to the project the wizard created. It shows spend per day and per model, usually a few minutes to an hour behind. The month's total there is what the hard limit compares against.

## Memory search paused

If the agent says memory search is unavailable because its index does not match the configured model, the index was built under other memory settings (before the config chose keyword-only search, or by an older OpenClaw). `scripts/push.sh` rebuilds it; without a push, `s podman exec openclaw-gateway openclaw memory status --index --agent main` does the same. With `memory.search.provider: "none"` the rebuild indexes keywords only and costs nothing. The smoke test fails while the mismatch remains.

## Monthly check: OpenAI hard limit and 80 percent alert

The Token Budget is enforced by OpenAI, not by anything on the server, so it is checked by hand: after a Rebuild, after any change in the OpenAI dashboard, and once a month.

1. `grep OPENAI_ secrets/laptop.env` shows the values you entered in the wizard: `OPENAI_HARD_LIMIT_USD` (suggested 11) and `OPENAI_ALERT_USD` (80 percent of it, 8.80).
2. Open [platform.openai.com](https://platform.openai.com/settings/organization/projects), switch to the project `openclaw-hetzner` (project picker, top left) → **Project settings** → **Limits**.
3. Under **Spend**: **Enforce a hard limit** is on, and the limit equals `OPENAI_HARD_LIMIT_USD`. This is what makes requests fail with `429 project_spend_limit_exceeded` once the month's spend reaches it. A limit on the organization instead of the project does not count: it would also stop your other projects, and nothing records it.
4. The **alert** is saved and equals `OPENAI_ALERT_USD`. An alert only sends an e-mail; it does not stop anything.
5. The key sees only the three models the config uses: the two chat models and the transcription model. This lists them without printing the key:

   ```bash
   ( . secrets/server.env; printf 'Authorization: Bearer %s\n' "$OPENAI_API_KEY" ) |
     curl -fsS -H @- https://api.openai.com/v1/models | python3 -c 'import json,sys; print(sorted(m["id"] for m in json.load(sys.stdin)["data"]))'
   ```

   Expected: `['gpt-6-luna', 'gpt-6.1-sol', 'gpt-transcribe']`: `modelPolicy.allow` and `tools.media.models` in `config/openclaw.json5`. More models mean the key's or project's model restriction was widened; OpenClaw's allowlist still holds, but the second fence is gone.
6. Record the check in the table below with the date. If anything differs, fix it in the dashboard, or re-run the wizard's OpenAI stage so `laptop.env` matches what is set.

## Monthly check: OpenRouter key limit and guardrail

The Music Budget is enforced by OpenRouter, on the key. Check it when you check OpenAI's.

1. The key's limit equals `OPENROUTER_LIMIT_USD` in `secrets/laptop.env` and resets monthly. This prints both, and the month's spend, without printing the key:

   ```bash
   grep OPENROUTER_LIMIT_USD secrets/laptop.env
   ( . secrets/server.env; printf 'Authorization: Bearer %s\n' "$OPENROUTER_API_KEY" ) |
     curl -fsS -H @- https://openrouter.ai/api/v1/key |
     python3 -c 'import json,sys; d=json.load(sys.stdin)["data"]; print(d["limit"], d["limit_reset"], "spent this month:", d["usage_monthly"])'
   ```

   Expected: `5 monthly spent this month: ...`. `None` means the key has no limit: set one on [openrouter.ai/settings/keys](https://openrouter.ai/settings/keys).
2. On [openrouter.ai](https://openrouter.ai) → *Settings* → *Workspaces* → *Default* → *Guardrails*: the guardrail allows only `google/lyria-3-pro-preview` and is assigned to the key `openclaw-music`.
3. Auto top-up on *Settings* → *Credits* is off.
4. Record the check in the table below.

## Manual checklist

Run after every Rebuild, and after a push that touched Slack or the model. Record the date and result.

| Check | How | Last done |
|---|---|---|
| OpenAI hard limit and 80 percent alert are on the project | Section above | 2026-10-25 |
| OpenRouter key has its monthly limit and the Lyria-only guardrail | Section above | not yet |
| A Slack message from your phone gets a reply | Walkthrough 05, "Check it yourself", 1 | 2026-10-25 |
| Thinking level and model switch take effect | Walkthrough 05, 2 to 5 | 2026-10-25 |
| A model outside the allowlist is refused | Walkthrough 05, 6 | 2026-10-25 |
| An image sent in Slack is described | Walkthrough 05, 7 | 2026-10-27 |
| A voice clip sent in Slack is understood | Walkthrough 05, 8 | 2026-10-27 |
| A second Slack user gets no reply | Walkthrough 05, 9 | 2026-10-25 |
| A song asked for in Slack arrives as an mp3, after the agent asked about the style | Walkthrough 06, 1 to 3 | not yet |
| A Routine asked for in Slack runs on schedule and posts its summary | Ask for a daily correctiv.org headline summary | 2026-10-25 |
| Routines can be listed and cancelled from Slack; a cancelled one stays quiet | Ask for the list, cancel one | 2026-10-25 |
| A pasted recipe yields a shopping list | Paste a recipe | 2026-10-25 |

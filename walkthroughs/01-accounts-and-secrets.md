# 01 · Accounts and secrets

Run `scripts/wizard.sh` from anywhere in the repo. It opens each website, tells you what to click, checks every token against the live service, and saves it. It takes about 30 minutes, longer if Hetzner has to verify your identity. Stop with Ctrl-C whenever you like; re-running it skips finished stages unless you choose to redo one, so changing a single value is a re-run away.

## Two files, on purpose

Everything lands in `secrets/`, which git ignores (the wizard checks this with `git check-ignore` at the end). Both files are readable only by you (`chmod 600`).

- **`secrets/laptop.env`** never leaves your laptop. It holds the Hetzner token, which can create, change and delete anything in your Hetzner project. On the server it would let a compromised agent rent servers on your bill.
- **`secrets/server.env`** is copied to the server by the push script (#5). It holds only what the agent needs to run.

The split is the whole point: the push script copies one file, and the dangerous token is in the other. The wizard's last stage confirms that the Hetzner token does not appear in `server.env`.

## Each credential

| Variable | File | What it is | Used by |
|---|---|---|---|
| `HCLOUD_TOKEN` | laptop | Hetzner API token, Read & Write, one project. Terraform reads it from the environment under this exact name. | Terraform (#4) |
| `SSH_KEY_PATH` | laptop | Path to your SSH private key, `secrets/id_ed25519` by default. Hetzner gets the `.pub` half and puts it on the server; the private half proves it's you. | Terraform (#4), push script and tunnel (#5) |
| `OPENAI_HARD_LIMIT_USD`, `OPENAI_ALERT_USD` | laptop | Not secrets: a record of the spend limit and alert you set, so the runbook check can compare them. | Runbook check (#7) |
| `OPENAI_API_KEY` | server | Key for one OpenAI project that has a hard monthly spend limit. If it leaks, the most it can cost is the Token Budget. | Gateway (#7) |
| `OPENROUTER_LIMIT_USD` | laptop | Not a secret: the monthly limit you set on the OpenRouter key, for the runbook check. | Runbook check (#29) |
| `OPENROUTER_API_KEY` | server | `sk-or-v1-…` OpenRouter key for songs, with its own monthly limit (USD 5) and a guardrail that allows only Lyria 3 Pro. If it leaks, the most it can cost is that limit. | Gateway (#29) |
| `SLACK_APP_TOKEN` | server | `xapp-…` app-level token with `connections:write`. It lets the gateway open Socket Mode: the server dials out to Slack, so no inbound port is needed. | Gateway (#7) |
| `SLACK_BOT_TOKEN` | server | `xoxb-…` bot token: reads and sends the bot's messages in your workspace. | Gateway (#7) |
| `SLACK_OPERATOR_USER_ID` | server | Not a secret: your Slack member ID, the only entry on the agent's DM allowlist. | OpenClaw config (#7) |
| `OPENCLAW_GATEWAY_TOKEN` | server | 64 random hex characters the wizard generates. It is the password for the web UI behind the SSH tunnel. | Gateway (#5) |

`SLACK_APP_TOKEN`, `SLACK_BOT_TOKEN` and `OPENCLAW_GATEWAY_TOKEN` are the environment variable names OpenClaw's docs use. The Slack app's permissions come from `config/slack-app-manifest.json`: OpenClaw's "minimal" Socket Mode manifest (DMs, mentions, the `/openclaw` command; no reactions or pins), plus `files:read` so the agent can see images you send (walkthrough 05) and `files:write` so it can send you songs (walkthrough 06).

## The spend limit

OpenAI separates **alerts**, which only email you, from a **hard limit**, which makes the API refuse requests (HTTP 429) for the rest of the month. Only the hard limit enforces the Token Budget, so the wizard won't continue until you confirm it is switched on. OpenAI bills in USD and can overshoot slightly before it stops, so the suggested limit (USD 11) sits a little under EUR 10.

Songs have their own cap, the Music Budget: a limit on the OpenRouter key itself, reset monthly. The wizard reads the limit back from OpenRouter and warns if it is missing or not monthly.

## When something goes wrong

- **A key leaked:** revoke it on the provider's page (the wizard stage names it), re-run the wizard, redo that stage, push again.
- **Laptop lost:** revoke everything: the Hetzner token, the OpenAI key, the Slack app's tokens (Slack app page → reinstall, or delete the app), and remove the SSH public key from the Hetzner project. Then run the wizard again on the new laptop.

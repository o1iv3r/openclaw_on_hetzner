# 05 · Slack and the model

After this step you open Slack on your phone, write to the OpenClaw app, and get an answer from `gpt-6-luna`. Only you get answers; anyone else in the workspace is ignored. From the chat you can make the model think harder for one message or the whole conversation, and switch to the larger `gpt-6.1-sol` and back. The server still has exactly one open port, SSH.

| File | What it holds |
|---|---|
| `config/openclaw.json5` | Now also the Slack channel, the model, the thinking default and the model allowlist |
| `config/slack-app-manifest.json` | The Slack app's permissions (from #3, plus `files:read` for images) |
| `scripts/server/install-gateway.sh` | Also installs the Slack plugin at the pinned version |
| `scripts/static-tests.sh` | Also checks the model, the thinking default, the allowlist and the Slack access rules |
| `scripts/smoke-test.sh` | Also checks that Slack is connected and that a model outside the allowlist is refused |
| `docs/runbook.md` | Reading token usage, and the monthly check of the OpenAI spend limit |

## The ideas, in five minutes

**The Slack app.** In #3 the wizard had you create an app in your private Slack workspace from `config/slack-app-manifest.json`, and saved two tokens in `server.env`. The **bot token** (`xoxb-…`) lets the gateway read and send the app's messages. The **app token** (`xapp-…`) lets it open a connection to Slack. Your Slack member ID (`SLACK_OPERATOR_USER_ID`) is the third value; it is not a secret.

**Images and files.** A message with an image does not contain the image. Slack sends a reference to the file, and the gateway downloads it with the bot token, then hands images to the model (`gpt-6-luna` reads images). That download needs the bot scope `files:read`, which the manifest grants. Without it the download fails quietly: the agent gets the text and a placeholder saying a file was attached, and answers as if it cannot see the picture. Scopes are part of the Slack app, not of this server, so a change to them takes effect only after you reinstall the app (see *When something goes wrong*).

**Voice clips.** The chat models cannot hear. OpenClaw sends a downloaded clip to a *transcription model* first and gives the agent the text. `tools.media` in the config names it: OpenAI's `gpt-transcribe`, a fraction of a cent per minute. Left unset, OpenClaw would pick `gpt-4o-transcribe`, which the OpenAI project does not allow, so the call fails and the agent asks you to type instead. The project allows exactly the two chat models and `gpt-transcribe`; the runbook's monthly check lists them.

**How messages reach the server without an open port.** Slack can deliver events in two ways:

- *HTTP events*: Slack calls a public URL on your server for every message. The server needs an open HTTPS port, a certificate and a domain name, and anyone on the internet can knock on that port.
- *Socket Mode*: the server calls Slack. The gateway opens one long-lived, encrypted connection (a *websocket*) to Slack, authenticated with the app token, and Slack sends your messages down that connection. Replies go back the same way.

The firewall only filters connections *coming in*; outgoing ones are allowed (walkthrough 02). With Socket Mode the server only ever dials out, the same way your laptop opens a web page, so the firewall stays at TCP 22 and nothing new listens on the server. The smoke test still probes every port from outside and expects only 22. If the connection drops (the server restarts, Wi-Fi on Slack's side, whatever), the gateway dials again.

**The Slack plugin.** Slack support is not in OpenClaw's image; it is OpenClaw's official plugin `@openclaw/slack`, downloaded from npm into the agent's state directory. The push installs it at exactly the pinned OpenClaw version, so `bump-openclaw.sh` moves it along with everything else and a Rebuild gets it back. A plugin runs inside the gateway, so OpenClaw loads it only when the config names it: `plugins.entries.slack.enabled: true`. The static tests check that Slack is the only plugin trusted this way, and the agent itself cannot install plugins (walkthrough 04).

**Who may talk to the agent.** Three settings in `channels.slack`:

| Setting | What it means |
|---|---|
| `dmPolicy: "allowlist"` | Direct messages are answered only for the IDs in `allowFrom`. Everyone else is ignored silently. OpenClaw's default, `pairing`, would instead send a stranger a code you could approve; there is nothing to approve here. |
| `allowFrom: ["${SLACK_OPERATOR_USER_ID}"]` | Your ID, and only yours. OpenClaw fills in `${…}` from `server.env` when it starts, so the ID stays out of git and changes with a wizard re-run and a push. |
| `groupPolicy: "disabled"` | The app never answers in channels, even if someone invites it. Group DMs are off by default. |

The same list decides who may use chat commands: OpenClaw only accepts `/think`, `/model` and the rest from *authorized senders*, which here means you.

**Chat commands in Slack.** OpenClaw understands commands such as `/think high` typed into the chat. Slack, however, treats any message that *starts* with `/` as one of its own slash commands. So in Slack you go through the app's one slash command, `/openclaw`, which the manifest registered and `slashCommand` switches on: `/openclaw /think high`. OpenClaw runs it against your DM conversation and answers only to you (Slack calls this *ephemeral*). Inside a normal message, not at its start, OpenClaw's inline form works directly: `Explain DNS /think:high`.

**The model.** OpenAI's API serves many models; the OpenAI project's key from #3 may use exactly two, `gpt-6-luna` (small, cheap) and `gpt-6.1-sol` (larger, about 20 times the price per token). The config sets:

| Setting | Value | Why |
|---|---|---|
| `model.primary` | `openai/gpt-6-luna` | The model for every conversation and every Routine, unless you switch. No fallbacks: if Luna fails, you see the error instead of a silent switch to a dearer model. |
| `utilityModel` | `openai/gpt-6-luna` | OpenClaw makes small side calls (session titles, progress lines) with a *utility model*. Its own default for OpenAI is a different model, which this key may not use, so it is set explicitly. |
| `thinkingDefault` | `medium` | How long the model reasons before answering (see below). |
| `modelPolicy.allow` | the two models | `/model` accepts these and refuses everything else, before any request goes to OpenAI. |
| `agentRuntime.id` | `openclaw` | Explained below. |

**Thinking level.** These models reason before answering, and spend tokens on it. OpenAI calls the knob *reasoning effort*, OpenClaw calls it *thinking*: `off`, `low`, `medium`, `high`, `xhigh`, `max`. More thinking means better answers on hard questions, slower replies and more tokens. `medium` is the default; you raise it when a question deserves it. OpenClaw picks the level in this order: the message (`/think:high` inline) beats the session (`/openclaw /think high`) beats `thinkingDefault`. `gpt-6.1-sol` cannot switch reasoning off; `off` there becomes `low`.

**Model switching.** `/openclaw /model sol` switches *this conversation* to `gpt-6.1-sol` (`sol` and `luna` are short aliases the config defines), `/openclaw /model default` switches back. Other conversations and Routines keep Luna. Changing the configured default from chat (`-g`) does not work: the config is read-only on the server, so a change goes through git and a push like any other.

**Why the runtime is pinned.** OpenClaw ships two engines that can run an OpenAI conversation: its own agent loop, and a bundled *Codex* harness that drives OpenAI's coding agent. When nothing is set, OpenClaw may pick Codex for OpenAI's official API by itself. The sandbox and tool policy from walkthrough 04 were built and tested for OpenClaw's own loop, so `agentRuntime: { id: "openclaw" }` keeps every turn there.

**Where the key comes from.** The gateway reads `OPENAI_API_KEY` from `server.env`; nothing in the config names it. That key belongs to the dedicated OpenAI project with the hard spend limit, which is what turns the Token Budget into a hard stop (walkthrough 01). The runbook has the monthly check that the limit and the 80 percent alert are still set.

## A chat turn, end to end

1. You write "hi" in the app's DM on your phone. Slack's servers receive it.
2. Slack sends the message down the gateway's open websocket. No connection to the server is made from outside.
3. The gateway checks the sender's ID against `allowFrom`. Not you: dropped, nothing else happens, no tokens spent.
4. The gateway sends the conversation to OpenAI over HTTPS with the key. If the model asks for a tool, the gateway runs it in the sandbox (walkthrough 04) and sends the result back to OpenAI.
5. The answer goes back up the websocket to Slack, and to your phone.

## Run it

```bash
scripts/static-tests.sh            # now also checks model, allowlist and Slack settings
scripts/push.sh                    # restarts the gateway with Slack on
scripts/smoke-test.sh              # adds the "Slack and model" checks
```

**What the static tests add.** The primary and utility model are `openai/gpt-6-luna` with no fallbacks, thinking is `medium`, the allowlist is exactly the two models, both pinned to OpenClaw's runtime; Slack is in Socket Mode with the DM policy `allowlist`, `allowFrom` holding only the operator's ID, channels off, tokens read from the environment. OpenClaw's own validator runs on the result as before.

**What the smoke test adds.** OpenClaw reports the Slack account as connected in Socket Mode; the session status shows `openai/gpt-6-luna`, OpenClaw's own runtime and thinking `medium`; and on a throwaway session, sent to the gateway directly, a switch to a model outside the allowlist is refused while a switch to `gpt-6.1-sol` is accepted. None of these calls the model.

## Check it yourself in Slack

On your phone, open Slack, find **OpenClaw** under *Apps* (or search for it), and write in its **Messages** tab:

1. "Hello, which model are you?" A reply arrives within a few seconds. While it works, the app adds 👀 to your message.
2. `/openclaw /status`: a card, visible only to you, with `openai/gpt-6-luna` and `Think: medium`.
3. `What is 17 × 23? /think:low`: answered with low thinking, for this one message.
4. `/openclaw /think high`, then `/openclaw /status`: now `Think: high` for the conversation. `/openclaw /think default` goes back to medium.
5. `/openclaw /model sol`, then `/openclaw /status`: `openai/gpt-6.1-sol`. `/openclaw /model default` goes back to Luna.
6. `/openclaw /model openai/gpt-6-sol`: refused with "is not allowed by agents.defaults.modelPolicy.allow". Any model outside the two gets the same answer.
7. Send a photo with "What is in this picture?". The answer describes the photo. If it says it cannot see images, see *When something goes wrong*.
8. Record a voice clip in the DM (hold the microphone button) asking a simple question. The answer responds to what you said.
9. A second person: invite a second Slack account (a spare e-mail address is enough) to your workspace, and have it write to the app. No reply, no 👀, and nothing in `/openclaw /status` changes. If you want, remove the account afterwards.

Tools are safe to try now: shell and files run in the sandbox from walkthrough 04, and web fetch in the gateway. "Fetch example.com and tell me its title" works; "run curl example.com" fails inside the sandbox, as it should.

The runbook's manual checklist records points 1, 5, 6, 7, 8 and 9, and the OpenAI spend-limit check.

## When something goes wrong

- **No reply, and no 👀 either**: the gateway did not get the message. `s podman exec openclaw-gateway openclaw channels status` should show Slack *connected*. If it says the app token is invalid, re-run the wizard's Slack stage and push. Check also that you wrote to the app's **Messages** tab, not to yourself.
- **"The AI service reported a billing problem"**: OpenAI refused the call. `s journalctl --user -u openclaw-gateway -n 50 | grep rawError` shows OpenAI's own words. "You have no credits remaining" means the organization's prepaid balance is empty: add credits on OpenAI's billing page; the project's hard limit still caps the month. `project_spend_limit_exceeded` means the Token Budget is used up for the month, which is the hard limit doing its job.
- **👀 but no reply, no error**: the gateway got it but the model call failed otherwise. `s journalctl --user -u openclaw-gateway -n 50` shows why.
- **`channels status` says Slack is "not running"**, and the log says the plugin "is installed without explicit trust": the Slack plugin is missing or not enabled. Push again; it installs `@openclaw/slack` at the pinned version.
- **"/think is not a valid command"**: that is Slack, not OpenClaw. Use `/openclaw /think …`, or put `/think:…` inside the message rather than at its start.
- **`/openclaw` itself is unknown**: the slash command is missing from the Slack app. Re-create the app from `config/slack-app-manifest.json` (wizard, Slack stage).
- **The agent says it cannot see an image you sent**: the Slack app lacks `files:read`, so the gateway could not download the file. Apps created before the scope was added to `config/slack-app-manifest.json` do not have it. On api.slack.com → *Your Apps* → OpenClaw → *App Manifest*, paste the manifest from the repo and save (or add `files:read` under *OAuth & Permissions* → *Bot Token Scopes*). Slack then asks you to **reinstall the app** to the workspace; do that, because new scopes only apply after a reinstall. Compare the *Bot User OAuth Token* on that page with `SLACK_BOT_TOKEN` in `server.env`; if it changed, update it and push. Then send the image again.
- **The agent asks you to type out a voice clip**: transcription failed. `s journalctl --user -u openclaw-gateway -n 200 | grep media-understanding` shows `audio: failed ... reason=ProviderHttpError` when OpenAI refused the call: check that the OpenAI project allows `gpt-transcribe` (runbook, monthly check). No such line at all usually means the clip was not downloaded; see the image entry above.
- **Your own messages are ignored**: `SLACK_OPERATOR_USER_ID` in `server.env` is not your member ID. In Slack: your profile → ⋮ → *Copy member ID*. Re-run that wizard stage, push.
- **"Model … is not allowed"** for one of the two models: the id in the command differs from the config; use `sol`, `luna`, or the full `openai/…` id.

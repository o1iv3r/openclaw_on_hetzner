# 06 · Songs in Slack

After this step you ask the agent in Slack for a song, it asks what kind of song you want, writes the lyrics, and a few minutes later an mp3 appears in the chat. Songs come from Google's Lyria 3 Pro through OpenRouter and cost about USD 0.08 each. A separate monthly limit on the OpenRouter key, the Music Budget (USD 5, about 60 songs), stops them; the Token Budget stays as it was.

| File | What it holds |
|---|---|
| `config/openclaw.json5` | The music model, `music_generate` through the sandbox gate, `video_generate` denied, the `song` skill |
| `config/skills/song/SKILL.md` | How the agent handles a song request: ask, write lyrics, generate once |
| `config/slack-app-manifest.json` | Adds `files:write`, so the app can post the mp3 |
| `scripts/wizard.sh` | New stage 6: the OpenRouter key, its monthly limit and its guardrail |
| `scripts/push.sh`, `scripts/server/install-gateway.sh` | Also copy the repo's skills into OpenClaw's skills folder |
| `scripts/static-tests.sh` | Also check the music model, the new gate entry, the denials and the skill |
| `scripts/smoke-test.sh` | Also check that `music_generate` is available, `video_generate` is not, and `song` is in the prompt |
| `docs/research/music-generation-providers.md` | Why OpenRouter and Lyria 3 Pro: prices, quality rankings, spend caps |

## The ideas, in five minutes

**The music tool.** OpenClaw has a built-in tool, `music_generate`. The agent calls it with a description of the music (`prompt`), the lyrics, and the format. The tool does not wait for the song: it starts a background task and returns at once, so the agent can tell you the song is on its way. Generating takes from half a minute to a few minutes. When the track is ready, OpenClaw wakes the agent, which posts the mp3 into your DM. That wake-up is an ordinary agent turn on OpenAI, so each song also costs a little of the Token Budget.

**Why OpenRouter and Lyria 3 Pro.** OpenClaw can generate music through five providers. For full songs with vocals, Lyria 3 Pro through OpenRouter is the cheapest (USD 0.08 a song), ranks highest of the options in blind listening tests, runs at Google, and is the only option whose key can carry a hard monthly limit. The research note has the comparison. Lyria 3 Pro is a *preview* model: Google may change or retire it, and on some days it is unreliable. The config names it as the only music model, with no fallback, so a failure shows up as an error instead of a silent switch to another provider.

**The Music Budget.** OpenRouter is prepaid: you buy credits, and calls draw them down. On top of that, the key has a **credit limit** of USD 5 that **resets monthly**: once the month's spend reaches it, OpenRouter refuses the key's calls until the next month. That limit is the Music Budget. Like OpenAI's, it can overshoot slightly, because a call is charged when it finishes. The wizard reads the limit back from OpenRouter and warns if it is not monthly.

**The guardrail, a second fence.** An OpenRouter key could call hundreds of models, and OpenClaw knows OpenRouter as a source for more than music. Two fences keep this key to songs:

- **OpenClaw's side.** With an OpenRouter key present, OpenClaw would offer video generation too (`video_generate`, part of the `coding` profile). The config denies it, as it already denied image generation. Chat models through OpenRouter are refused by the model allowlist from walkthrough 05. OpenClaw could also use the key for Perplexity web search, but OpenAI models use OpenAI's own search while no search provider is set, and none is.
- **OpenRouter's side.** A *guardrail* on your OpenRouter account allows exactly one model, `google/lyria-3-pro-preview`, and is assigned to the key. Anything else the key asks for fails at OpenRouter with an error, whatever OpenClaw does.

**The sandbox gate.** Walkthrough 04's second gate for sandboxed sessions blocks `music_generate` by default. The tool runs in the gateway, not in the sandbox: it only sends a prompt to OpenRouter and stores the returned file. So the config adds it to `tools.sandbox.tools.alsoAllow`, next to Routines, web and memory.

**The song skill.** Left alone, the model might generate a song from "make me a song" straight away and spend USD 0.08 on a guess. A *skill* is a short instruction file OpenClaw lists in the prompt; the model reads it when the request matches. `config/skills/song/SKILL.md` tells it to settle subject, style, mood, language and voice first, asking in one message for whatever is missing, then write the lyrics with sections (`[Verse 1]`, `[Chorus]`, ...), and call the tool once. The push copies it into OpenClaw's skills folder on the server, and `agents.defaults.skills` lists it, so it is in the prompt next to weather and the two Slack skills.

**Posting the file.** Sending a file to Slack needs the bot scope `files:write`, as reading one needed `files:read` (walkthrough 05). The manifest adds it. Scopes belong to the Slack app, so an existing app needs its manifest updated and a reinstall.

## A song, end to end

1. You write "Make me a song for my sister's birthday". The agent reads the `song` skill and asks: style, mood, language, voice? You answer.
2. The agent writes the lyrics and calls `music_generate`. OpenClaw sends the prompt and lyrics to OpenRouter with the OpenRouter key; the agent replies that the song is on its way.
3. OpenRouter checks the key's limit and guardrail, and passes the request to Google, which generates the track. It streams back to the gateway, which saves it as an mp3.
4. OpenClaw wakes the agent with the finished file. The agent writes a short message and the gateway uploads the mp3 to your DM with the bot token. You play or download it in Slack.

## Run it

On an existing setup:

1. `scripts/wizard.sh`. Stage 6 is new: it opens OpenRouter, has you buy credits, create the key with limit 5 and reset Monthly, and set up the guardrail. For the other stages, answer "no" to redoing them.
2. Update the Slack app: api.slack.com → *Your Apps* → OpenClaw → *App Manifest*, paste `config/slack-app-manifest.json`, save, and **reinstall the app** when Slack asks. Compare the *Bot User OAuth Token* on *OAuth & Permissions* with `SLACK_BOT_TOKEN` in `secrets/server.env`; if it changed, update it.
3. Then:

```bash
scripts/static-tests.sh            # now also checks the music settings and the skill
scripts/push.sh                    # copies the new key, config and skill; restarts the gateway
scripts/smoke-test.sh              # music_generate available, video_generate not, song in the prompt
```

None of these generate a song or spend anything.

## Check it yourself in Slack

1. "Make me a song." The agent asks about style, mood, language and voice before doing anything.
2. Answer, for example "upbeat pop, cheerful, English, female voice, about my cat Ada". The agent says the song is on its way.
3. Within a few minutes an mp3 appears in the DM. It plays in Slack and has vocals singing lyrics close to what the agent wrote.
4. On [openrouter.ai/activity](https://openrouter.ai/activity) the call shows up with `google/lyria-3-pro-preview` and its cost.

The runbook's manual checklist records point 3, and the monthly check covers the key's limit and guardrail.

## When something goes wrong

- **The agent says the song is on its way, but nothing arrives**: `s journalctl --user -u openclaw-gateway -n 200 | grep -iE 'music|openrouter'` shows the provider's error. In Slack, "what is the status of my song?" makes the agent check with `music_generate action=status`.
- **An error mentioning the limit, credits or payment (HTTP 402 or 403)**: either the Music Budget is used up for the month, which is the limit doing its job, or the prepaid credits are empty. [openrouter.ai/settings/credits](https://openrouter.ai/settings/credits) shows which.
- **An error that no allowed provider or model was found (HTTP 404)**: the guardrail does not allow `google/lyria-3-pro-preview`. Check its model allowlist and that it is assigned to the key.
- **The model is down**: Lyria 3 Pro is a preview model; [its OpenRouter page](https://openrouter.ai/google/lyria-3-pro-preview) shows uptime. There is no fallback by design; try again later.
- **The song is generated, but the agent says it could not send the file**, or the log shows `missing_scope`: the Slack app lacks `files:write`. Update the manifest and reinstall (step 2 above).
- **The agent generates without asking first**: the skill is not in the prompt. `s podman exec openclaw-gateway openclaw skills list` should show `song` as visible; if not, push again.
- **"Tool music_generate blocked by sandbox tool policy"** in the log: the config on the server is older than this walkthrough. Push again.

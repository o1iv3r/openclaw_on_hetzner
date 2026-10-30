# 06 · Songs in Slack

After this step you ask the agent in Slack for a song, it asks what kind of song you want, writes the lyrics, and a few minutes later an mp3 appears in the chat. Songs come from Google's Lyria 3.5 through fal and cost about USD 0.10 each. They are paid from prepaid fal credits, the Music Budget (USD 5 a month, about 50 songs); the Token Budget stays as it was.

| File | What it holds |
|---|---|
| `config/openclaw.json5` | The music model, `music_generate` through the sandbox gate, `video_generate` denied, the `song` skill |
| `config/skills/song/SKILL.md` | How the agent handles a song request: ask, write lyrics, generate once |
| `config/slack-app-manifest.json` | Adds `files:write`, so the app can post the mp3 |
| `scripts/wizard.sh` | New stage 6: fal credits and a key that may call only Lyria 3.5 |
| `scripts/push.sh`, `scripts/server/install-gateway.sh` | Also copy the repo's skills into OpenClaw's skills folder |
| `scripts/static-tests.sh` | Also check the music model, the new gate entry, the denials and the skill |
| `scripts/smoke-test.sh` | Also check that `music_generate` is available, `video_generate` is not, and `song` is in the prompt |
| `docs/research/music-generation-providers.md` | Why fal and Lyria 3.5: prices, quality rankings, uptime, spend caps |

## The ideas, in five minutes

**The music tool.** OpenClaw has a built-in tool, `music_generate`. The agent calls it with a text (`prompt`) that describes the music and holds the lyrics. The tool does not wait for the song: it starts a background task and returns at once, so the agent can tell you the song is on its way. Generating takes from half a minute to a few minutes. When the track is ready, OpenClaw wakes the agent, which posts the mp3 into your DM. That wake-up is an ordinary agent turn on OpenAI, so each song also costs a little of the Token Budget.

**Why fal and Lyria 3.5.** OpenClaw can generate music through five providers. Lyria 3.5 is Google's current song model and ranks highest of the options in blind listening tests. It was first set up with Lyria 3 Pro through OpenRouter, a preview model that was down most of the day it was tried; fal lists Lyria 3.5 without a preview label. fal sells it at USD 0.10 a song. OpenClaw's fal provider lists only three music models of its own, but it passes any fal model id through, so the config names `fal/google/lyria-3.5`. That model takes a single text of up to 5000 characters, so the lyrics go inside the prompt rather than in a separate field (the song skill says so). It is the only music model, with no fallback, so a failure shows up as an error instead of a silent switch to another provider. The research note has the comparison.

**The Music Budget.** fal is prepaid: you buy credits, and calls draw them down. fal has no spending limit on keys, so the balance itself is the cap: with **auto top-up off**, fal refuses calls once the credits are used up, until you buy more. You buy at most USD 5 a month, by hand. Unlike OpenAI's limit, this one does not reset by itself; an unused balance carries over.

**Allowed models, a second fence.** A fal key could call hundreds of image, video and audio models, and OpenClaw knows fal as a source for images and video too. Two fences keep this key to songs:

- **OpenClaw's side.** With a fal key present, OpenClaw would offer video generation (`video_generate`, part of the `coding` profile). The config denies it, as it already denied image generation.
- **fal's side.** The key is created with *Allowed models* set to exactly one model, `google/lyria-3.5`. Anything else it asks for fails at fal, whatever OpenClaw does. The list cannot be changed after the key is created. The wizard checks it by sending an empty request to another model, which a restricted key is refused and an unrestricted one gets a "prompt missing" error for, so nothing is generated either way.

**The sandbox gate.** Walkthrough 04's second gate for sandboxed sessions blocks `music_generate` by default. The tool runs in the gateway, not in the sandbox: it only sends a prompt to fal and stores the returned file. So the config adds it to `tools.sandbox.tools.alsoAllow`, next to Routines, web and memory.

**The song skill.** Left alone, the model might generate a song from "make me a song" straight away and spend USD 0.10 on a guess. A *skill* is a short instruction file OpenClaw lists in the prompt; the model reads it when the request matches. `config/skills/song/SKILL.md` tells it to settle subject, style, mood, language and voice first, asking in one message for whatever is missing, then write a title and the lyrics with sections (`[Verse 1]`, `[Chorus]`, ...), and call the tool once with style and lyrics in the prompt and the title as `filename`, so the mp3 in Slack is named after the song instead of `output.mp3`. OpenClaw turns spaces and punctuation in the name into underscores and cuts it at 60 characters. The push copies it into OpenClaw's skills folder on the server, and `agents.defaults.skills` lists it, so it is in the prompt next to weather and the two Slack skills.

**Posting the file.** Sending a file to Slack needs the bot scope `files:write`, as reading one needed `files:read` (walkthrough 05). The manifest adds it. Scopes belong to the Slack app, so an existing app needs its manifest updated and a reinstall.

## A song, end to end

1. You write "Make me a song for my sister's birthday". The agent reads the `song` skill and asks: style, mood, language, voice? You answer.
2. The agent writes the lyrics and calls `music_generate`. OpenClaw sends the prompt, lyrics included, to fal with the fal key; the agent replies that the song is on its way.
3. fal checks the key's allowed models and the balance, and generates the track with Lyria 3.5. When it is done, fal answers with a link; the gateway downloads the mp3 (it waits up to five minutes in all).
4. OpenClaw wakes the agent with the finished file. The agent writes a short message and the gateway uploads the mp3 to your DM with the bot token. You play or download it in Slack.

## Run it

On an existing setup:

1. `scripts/wizard.sh`. Stage 6 is new: it opens fal, has you buy credits with auto top-up off, and create a key whose allowed models are only `google/lyria-3.5`. For the other stages, answer "no" to redoing them.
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
4. On [fal.ai/dashboard/usage](https://fal.ai/dashboard/usage) the call shows up with `google/lyria-3.5` and its cost.

The runbook's manual checklist records point 3, and the monthly check covers the balance, auto top-up and the key's allowed models.

## When something goes wrong

- **The agent says the song is on its way, but nothing arrives**: `s journalctl --user -u openclaw-gateway -n 200 | grep -iE 'music|fal'` shows the provider's error. In Slack, "what is the status of my song?" makes the agent check with `music_generate action=status`.
- **An error mentioning the balance, credits, payment or a locked account**: the Music Budget is used up, which is the cap doing its job. [fal.ai/dashboard/billing](https://fal.ai/dashboard/billing) shows the balance; top up by hand if the month allows it.
- **An error that the key may not use the model (HTTP 401 or 403)**: the key's allowed models do not include `google/lyria-3.5`, or the key was deleted. Create a new key with the wizard's stage 6 and push.
- **An HTTP 422 error naming a field such as `lyrics` or `audio_setting`**: fal rejected a field OpenClaw's fal provider sends for its own models. Tell the agent to put the lyrics in the prompt only; if the field is `audio_setting` or `lyrics_optimizer`, which OpenClaw always sends, Lyria 3.5 cannot be used through OpenClaw's fal provider at this version.
- **A song without your lyrics**: the agent passed them in `lyrics`, which Lyria 3.5 ignores. The song skill says to put them in the prompt; check it is in the prompt (below).
- **A timeout after five minutes**: fal took longer than `timeoutMs` in `config/openclaw.json5`. Try again; if it keeps happening, raise it.
- **The song is generated, but the agent says it could not send the file**, or the log shows `missing_scope`: the Slack app lacks `files:write`. Update the manifest and reinstall (step 2 above).
- **The agent generates without asking first**: the skill is not in the prompt. `s podman exec openclaw-gateway openclaw skills list` should show `song` as visible; if not, push again.
- **"Tool music_generate blocked by sandbox tool policy"** in the log: the config on the server is older than this walkthrough. Push again.

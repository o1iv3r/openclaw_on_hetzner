# Music generation providers

Accessed 2026-10-29, for #29. Question: through which provider should the agent generate full songs with vocals, judged on price, rough quality, hosting outside China, and a genuine hard monthly spend cap separate from the Token Budget? Only providers OpenClaw's `music_generate` tool supports were considered.

## Summary

- OpenClaw (2026.10.6) has a built-in `music_generate` tool with five providers: ComfyUI, fal, Google, MiniMax, OpenRouter [1][2]. MiniMax direct is excluded (China-based platform); ComfyUI is self-hosted and too heavy for the CX23. The comparison was narrowed to **OpenRouter** and **fal**.
- **Decision (revised the same day): fal, `google/lyria-3.5`, no fallback, USD 5/month of prepaid credits with auto top-up off; the key is not restricted to that model (operator's choice).** Highest vocal Elo of the reachable models (1051), USD 0.10 per song, no preview label [6][13]. The first choice, OpenRouter with `google/lyria-3-pro-preview` (USD 0.08, the only per-key monthly limit), was dropped because the preview endpoint's uptime was about 2 percent that day [3][4]. See *Revision* below.
- fal's MiniMax Music 2.6 costs about twice as much (USD 0.15 per song), ranks lower on vocals, has no per-key spend limit (only a prepaid balance that locks the account when it runs low, no monthly reset), and its hosting path is undocumented: fal may forward to MiniMax's API, whose Global and CN regions are separate [5][7][8][9].
- Quality numbers are rough: arena snapshots disagree, and the vocal leaders (Suno, Mureka) are not reachable through OpenClaw [6][10].

## Comparison (full songs with vocals)

| Route | Model | Price | AA vocal Elo [6] | Inference | Spend cap |
|---|---|---|---|---|---|
| OpenRouter | Lyria 3 Pro (Google) | USD 0.08 per song [3] | 1048 (rank 4-6) | Google AI Studio [3] | Per-key USD limit, daily/weekly/monthly reset, requests rejected at the limit [4] |
| fal | **Lyria 3.5 (Google)** | USD 0.10 per generation [13] | 1051 (rank 3-5) | fal, provider path not stated | Prepaid balance; key can be limited to this model [9][14] |
| fal | MiniMax Music 2.6 | USD 0.15 per song [5] | 998 (rank 8-12) | Not documented | Prepaid balance; account locks below a threshold [9] |
| fal | ACE-Step | USD 0.0002 per second, about 0.04 for 3 min, wav [7] | Not ranked | fal, presumably | Same as above |

Not candidates: Lyria 3 Clip (30 s clips, USD 0.04 [3]); Stable Audio (instrumental); ElevenLabs Music on fal (USD 0.80/min, not in OpenClaw's fal list [2][8]).

## Quality

- Artificial Analysis vocal arena v1.1 (blind pairwise human preference): Suno v6 1144, Mureka V9.5 1102, Lyria 3.5 1051, **Lyria 3 Pro 1048**, Eleven Music v2.5 1016, MiniMax Music 3.0 1000, **MiniMax Music 2.6 998** [6].
- Instrumental arena v1.1: Lyria 3 Pro 1080, Stable Audio 3 Large 1014, MiniMax Music 2.6 1001 [10].
- An early-September vocal snapshot had MiniMax 2.6 (1091) slightly ahead of Lyria 3 Pro (1082): treat the two as close, Lyria ahead today.
- WildSongBench (academic, 2026-09-12): MiniMax Music 2.6 6.32 vs ACE-Step 1.5 6.01 SongBench average [11].

## OpenRouter

- `google/lyria-3-pro-preview`, released 2026-03-30: "Full-length songs are priced at $0.08 per song", 48 kHz; single endpoint, provider Google AI Studio; EU in-region routing not available [3].
- Preview model. On 2026-10-29 the endpoint reported about 2 percent uptime over the last day (clip model: 97 percent) [3]. Recheck before going live; OpenClaw falls back only to configured models.
- Key limits: a USD limit per key with daily, weekly or monthly reset at midnight UTC; once hit, requests with that key are rejected until the reset or a raised limit. Charges post when a request finishes, so concurrent requests can overshoot slightly [4].
- OpenClaw: `OPENROUTER_API_KEY`; default music model on OpenRouter is Lyria 3 Pro; output format selectable (mp3/wav), lyrics and instrumental supported [2].

## fal

- MiniMax Music 2.6: "$0.15 per audio", mp3, sung tracks from lyrics and a style prompt [5][8]. OpenClaw's fal default; lyrics and instrumental only on this fal model [2].
- No per-key spend limit documented. Keys can be restricted to specific models. The account locks when the credit balance drops below a threshold [9].
- Data path for MiniMax models: not stated on fal's pages. MiniMax runs separate Global (`api.minimax.io`) and CN (`api.minimaxi.com`) platforms. UNVERIFIED.

## Revision: fal and Lyria 3.5

- fal endpoint `google/lyria-3.5`: USD 0.10 per generation, mp3 output. Input schema `Lyria35Input`: `prompt` (required, 1 to 5000 characters; genre, mood, instruments, tempo, vocals, structure, length hints such as "a 2-minute track" or timestamped sections; languages English, German, Spanish, French, Hindi, Japanese, Korean, Portuguese), `image_url`, `enable_safety_checker`, deprecated `negative_prompt`. No lyrics, instrumental, duration or format fields. Output: `audio` (File with `url`), `lyrics` [13][15].
- OpenClaw 2026.10.6's fal music provider lists only MiniMax 2.6, ACE-Step and Stable Audio 2.5, but a provider-qualified ref (`fal/google/lyria-3.5`) is passed through unchecked to `https://fal.run/<model>`. For models it does not special-case it sends the MiniMax body: `prompt`, `lyrics` if given, `lyrics_optimizer: true` when there are neither lyrics nor instrumental, `duration` if given, and `audio_setting` (sample rate, bitrate, format). The response's `audio.url` is what OpenClaw downloads, so the output fits. Whether fal ignores or rejects the extra fields is UNVERIFIED until the first live song. Source: `extensions/fal/music-generation-provider.ts` and `dist/runtime-shared-*.mjs` in the pinned image.
- Hence lyrics go inside the prompt. The provider's own timeout is 180 s; `mediaModels.music.timeoutMs: 300000` raises it, since fal answers synchronously once the song is done.
- fal keys: presets (API, SERVERLESS, ...) and an *Allowed models* list fixed at creation; a key with a list may call only those models. No spending limit per key is documented [14]. With an invalid key, `GET https://api.fal.ai/v1/models?endpoint_id=google/lyria-3.5` and `POST https://fal.run/google/lyria-3.5` return 401 (checked 2026-10-29).

## OpenClaw integration notes

- Config: `agents.defaults.mediaModels.music` with `primary`, `fallbacks`, `timeoutMs` (default 300000, minimum 120000). An explicit list limits fallback to that list [2].
- The tool runs as a background task in session runs; on completion OpenClaw wakes the agent, which posts the audio to the conversation. That wake is an agent turn on the OpenAI key, counted against the Token Budget [1][2].
- Slack file sends use Slack's upload APIs [12], which need the `files:write` bot scope; the manifest has only `files:read` today.
- OpenClaw itself documents no cost controls for media generation [1][2].

## Sources

1. https://docs.openclaw.ai/tools/media-overview
2. https://docs.openclaw.ai/tools/music-generation
3. https://openrouter.ai/google/lyria-3-pro-preview ; https://openrouter.ai/api/v1/models/google/lyria-3-pro-preview/endpoints
4. https://openrouter.ai/docs/api-reference/authentication.md ; https://openrouter.ai/docs/limits.md
5. https://fal.ai/models/fal-ai/minimax-music/v2.6
6. https://artificialanalysis.ai/music/leaderboard/vocals
7. https://fal.ai/models/fal-ai/ace-step
8. https://fal.ai/explore/text-to-music-apis
9. https://fal.ai/docs/platform-apis/v1/account/billing ; https://fal.ai/docs/documentation/setting-up/authentication
10. https://artificialanalysis.ai/music/leaderboard/instrumental
11. https://huggingface.co/datasets/m-a-p/WildSongBench/blob/main/benchmark/results.md
12. https://docs.openclaw.ai/channels/slack/media
13. https://fal.ai/models/google/lyria-3.5
14. https://fal.ai/docs/documentation/model-apis/authentication/key-based.md
15. https://fal.ai/api/openapi/queue/openapi.json?endpoint_id=google/lyria-3.5

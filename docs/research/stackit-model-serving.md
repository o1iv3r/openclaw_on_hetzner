# STACKIT AI Model Serving as an EU model provider

Accessed 2026-09-13. Question: can OpenClaw use Qwen3.8 27B on STACKIT AI Model Serving instead of OpenAI, switchable from Slack, and what does that change for the Token Budget?

## Summary

- STACKIT AI Model Serving exposes an OpenAI-compatible API at `https://api.openai-compat.model-serving.eu01.onstackit.cloud/v1` (region eu01, EU hosting). Auth is a project-scoped token created in the STACKIT Portal with an optional lifetime [1][2][3].
- Qwen3.8 27B is a supported shared model with id `Qwen/Qwen3.8-27B`, 262K context, tool calling supported; Qwen3.6 27B (`Qwen/Qwen3.6-27B`) is deprecated as of 2026-09-08 [1].
- STACKIT states it stores no request data and does not train on it [4].
- **No spend cap.** Neither the auth tokens (name, description, lifetime only) nor the STACKIT platform (cost dashboard, FOCUS reports, invoices) offer a budget limit, alert, or automatic suspension for this product [3][5]. Per-token prices are behind the STACKIT calculator and a price-list PDF and could not be read from a static page: UNVERIFIED.
- OpenClaw adds a remote OpenAI-compatible provider under `models.providers.<id>` with `baseUrl`, `apiKey: "${ENV_VAR}"`, `api: "openai-completions"`, and a `models[]` catalog entry (id, name, contextWindow, maxTokens, cost, input, reasoning). The model is then referenced as `<id>/<model-id>` and used in `agents.defaults.model.primary`, fallbacks, or `/model` [6][7].

## 1. API and models [1][2]

| Model | id | Context | Tool calling | Status |
|---|---|---|---|---|
| Qwen3.8 27B | `Qwen/Qwen3.8-27B` | 262K | yes | supported |
| Qwen3.6 27B | `Qwen/Qwen3.6-27B` | 262K | yes | deprecated |
| GPT-OSS 20B | `openai/gpt-oss-20b` | 131K | yes | supported |
| GPT-OSS 120B | `openai/gpt-oss-120b` | 131K | yes | supported |
| Llama 3.3 70B | `cortecs/Llama-3.3-70B-Instruct-FP8-Dynamic` | 128K | yes | supported |
| Gemma 4 31B | `google/gemma-4-31B-it` | 256K | yes | supported |

Routes: `/v1/chat/completions`, `/v1/embeddings`, `/v1/models`. The API is stateless [2]. Rate limits on shared models exist and are documented on a separate how-to page (not read) [2].

## 2. Tokens [3]

Portal: AI Model Serving → instance → Create token. Project-scoped, optional lifetime (`<n>m|h|d`), cannot be retrieved after creation, deleted via portal or API. No per-model restriction, no quota.

## 3. Cost controls [5]

Platform docs list billing accounts, Cost Dashboard, FOCUS report, resource labelling, cost retrieval. Nothing about budget caps or alerts. Contrast: OpenAI project hard limits block requests (see the OpenAI budget note).

## 4. OpenClaw side [6][7]

Verbatim example from the docs (local server; a remote HTTPS URL works the same way):

```json5
models: {
  providers: {
    lmstudio: {
      baseUrl: "http://localhost:1234/v1",
      apiKey: "${LM_API_TOKEN}",
      api: "openai-completions",
      timeoutSeconds: 300,
      models: [{ id: "my-local-model", name: "Local Model", reasoning: false, input: ["text"],
                 cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 8192 }],
    },
  },
}
```

A custom provider with a `baseUrl` and no `api` defaults to `openai-completions` [6]. Remote public HTTPS origins are trusted as configured; only metadata, link-local and private ranges need `request.allowPrivateNetwork` [7]. `/model <provider/model>` switches per session; `-a` / `-g` change agent or global defaults (owner only); `/models` lists models (see the reasoning-control note). Whether `/think` levels map onto Qwen's thinking mode through `openai-completions` is UNVERIFIED.

## Open questions / unverified

- Per-token EUR prices for `Qwen/Qwen3.8-27B` (calculator / PDF only).
- Whether `/model` lists custom providers in `/models` output (not stated on the pages read; the general model-switch docs say any configured `provider/model` works).
- `/think` mapping for Qwen thinking mode via `openai-completions`.
- Rate limits on shared models (page exists, not read).

## Sources

1. https://docs.stackit.cloud/products/data-and-ai/ai-model-serving/basics/available-shared-models/ (2026-09-13)
2. https://docs.stackit.cloud/products/data-and-ai/ai-model-serving/how-tos/use-the-models/ (2026-09-13)
3. https://docs.stackit.cloud/products/data-and-ai/ai-model-serving/how-tos/manage-auth-tokens/ (2026-09-13)
4. https://docs.stackit.cloud/products/data-and-ai/ai-model-serving/faq/ (2026-09-13)
5. https://docs.stackit.cloud/platform/cost-and-billing/ (2026-09-13)
6. https://docs.openclaw.ai/concepts/model-providers/custom-providers (2026-09-13)
7. https://docs.openclaw.ai/gateway/config-tools/custom-providers (2026-09-13)

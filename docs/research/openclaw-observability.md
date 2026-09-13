# OpenClaw observability: token usage without prompts

Accessed 2026-09-13. Question: how to watch token usage, cost and activity of the agent without logging prompts, message content or traces.

## Summary

- OpenClaw has two metrics paths: a **Prometheus plugin** (pull, scraped from the gateway's own port, authenticated with the gateway token, no collector needed) and an **OpenTelemetry exporter** (push to a collector; metrics, traces and logs each toggled separately) [1][2][3].
- Both are **content-free by construction**. The Prometheus docs list what is never exported: "prompt text, response text, tool inputs, tool outputs, system prompts … session keys and session IDs … hostnames, file paths, secret values". Label values are redacted and forced to a low-cardinality character policy [1].
- Prompt capture exists only in the OTel path, behind `diagnostics.otel.captureContent`, **default false**, and only inside trace spans [2][3]. Keeping OTel off (its default) makes content capture impossible.
- The metrics that matter for the Token Budget: `openclaw_model_tokens_total` (labels agent, channel, model, provider, token_type), `openclaw_model_cost_usd_total` (agent, channel, model, provider), `openclaw_model_call_total` (provider, model, outcome, error_category), `openclaw_run_completed_total` (channel, model, outcome, provider, **trigger**, which separates Routines from chat), `openclaw_tool_execution_total` (tool, outcome, error_category), `openclaw_session_turn_created_total` [1].
- Gateway file logs default to `info`, rotate at 100 MB with five archives, and are pruned after 24 hours; at `info` "tool arguments and raw message content are redacted". Redaction of secrets is always on; extra patterns via `logging.redactPatterns` [3][4].

## Prometheus plugin [1]

Install `clawhub:@openclaw/diagnostics-prometheus`, enable with:

```json5
{
  plugins: { allow: ["diagnostics-prometheus"], entries: { "diagnostics-prometheus": { enabled: true } } },
  diagnostics: { enabled: true },
}
```

Scrape: `GET /api/diagnostics/prometheus` on the gateway port, `Authorization: Bearer <gateway token>`, needs `operator.read`. Text exposition format. The exporter caps retained series at 2048; overflow is dropped and counted in `openclaw_prometheus_series_dropped_total`. 45+ metrics in total (RPC, tokens, cost, runs, tools, skills, webhooks, messaging, sessions, memory, event loop).

## OpenTelemetry path [2][3]

`diagnostics.otel.enabled` default false; `traces`, `metrics`, `logs` flags per signal; `captureContent` default false, and when on caps prompt/system/output fields at 128 KiB each inside spans via `gen_ai.input.messages` / `gen_ai.output.messages`. Not needed for this project; stays off.

## Logging [3][4]

`logging.level` (default `info`; `silent|fatal|error|warn|info|debug|trace`), `logging.file` (default under `/tmp/openclaw/`), `logging.maxFileBytes` (default 100 MB, five archives), pruned after 24 h, `logging.redactPatterns`. Built-in redaction "is always on and is no longer configurable". At `debug`/`trace` more detail appears; the docs do not enumerate exactly what, so `info` is the ceiling for a privacy-first box.

## Open questions / unverified

- Whether `openclaw_model_cost_usd_total` is populated for custom providers whose `cost` block is set in `models.providers.<id>.models[]` (likely, since cost comes from the catalog entry; UNVERIFIED).
- Exact content of `debug`-level logs.
- Memory footprint of a local Prometheus and Grafana pair on a 4 GB server next to the gateway and sandboxes (vendor docs, not OpenClaw; not researched here).

## Sources

1. https://docs.openclaw.ai/gateway/prometheus (2026-09-13)
2. https://docs.openclaw.ai/gateway/opentelemetry/model-calls-and-metrics (2026-09-13)
3. https://docs.openclaw.ai/gateway/config-observability (2026-09-13)
4. https://docs.openclaw.ai/logging (2026-09-13)

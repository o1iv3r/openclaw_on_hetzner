# EU model providers with a hard spend cap

Accessed 2026-09-13. Question: which European OpenAI-compatible model providers offer a cheap ~20-30B model with tool calling, EU hosting, and a genuine hard monthly spend cap (about EUR 10) that blocks requests, as an alternative to OpenAI and to STACKIT (rejected for having no cap, see `stackit-model-serving.md`)?

## Summary

- Only two providers document a spend control that **blocks requests**: Cortecs (prepaid balance that fails at zero plus budgets that block, monthly reset) [34][35] and Mistral La Plateforme (Organization/Workspace monthly spending limit after which "API access can be suspended until the next month begins") [16][17].
- Regolo (Italy) and Infomaniak (Switzerland) document per-key / product spending limits, but neither page read says what happens when the limit is hit; HostYourAI (NL) is prepaid with optional auto top-up but the zero-balance behaviour is not documented. All three are "probably a cap, UNVERIFIED".
- **Fail the hard-cap requirement**: OVHcloud (docs: "does not impose any usage limits ... considering introducing a usage limit feature in the future") [1], Scaleway (billing alerts only) [12], IONOS (cost alert "does not execute any other operation") [24], Nebius Token Factory (card auto-charged whenever the balance goes negative) [27], STACKIT (prior note), T-Systems AI Foundation Services (EUR 1,000/month minimum commitment, no cap) [30], Aleph Alpha (no public self-service API found) [32].
- Cheapest exact-fit model: `Qwen3.8-27B` (262K context, tools) on Cortecs at EUR 0.09 / 0.359 per 1M in/out [33]; IONOS and OVHcloud serve the same model at EUR/unit 0.40 / 2.70 [4][25]; Regolo at EUR 0.50 / 2.10 [37].
- Recommendation: **Cortecs** (Vienna; EU-only routing, api.cortecs.ai/v1, prepaid EUR balance = the cap, budgets block, Qwen3.8-27B cheapest). Runner-up: **Mistral La Plateforme** (Paris; first-party EU hosting, documented org-level monthly limit, `mistral-small-2603` at USD 0.15 / 0.60). Invert the two if you prefer a first-party host over a router.
- Hetzner's own Inference API is free, experimental, serves Qwen3.8-27B, and is explicitly "not for production"; it is a zero-cost fallback, not a fit [39].

## Ranked shortlist (requirements: EU hosting, OpenAI-compatible, tool calling, hard cap, cheap ~27B model)

| # | Provider | HQ / inference | Cap mechanism | Blocks? | Model, price per 1M in/out | Verdict |
|---|---|---|---|---|---|---|
| 1 | Cortecs | AT / EU providers only (unnamed) | Prepaid balance + budgets (project/key/user; day/week/month) | Yes, documented [34][35] | `Qwen3.8-27B` EUR 0.09 / 0.359 [33] | Recommended |
| 2 | Mistral La Plateforme | FR / EU by default | Org + Workspace monthly spending limit | "can be suspended" [16][17] | `mistral-small-2603` USD 0.15 / 0.60 [19] | Runner-up |
| 3 | Regolo | IT (Seeweb) / EU servers | Per-key spending limit, daily token caps | Not stated [37] | `qwen3.8-27b` EUR 0.50 / 2.10 [37] | Possible, UNVERIFIED cap |
| 4 | Infomaniak | CH (not EU) / Switzerland | Product spending limit | Not stated [41] | `mistralai/Mistral-Small-4-119B-2603` CHF 0.20 / 0.75 [40] | Possible, non-EU |
| 5 | HostYourAI | NL / EU-EEA | Prepaid balance, auto top-up optional | Not stated [43][44] | Mistral Small 3.2 24B EUR 0.17 / 0.40 [43] | Possible, thin docs |
| - | OVHcloud, Scaleway, IONOS, Nebius, STACKIT, T-Systems, Aleph Alpha | - | alerts / none | No | - | Fail hard cap |

## OVHcloud AI Endpoints

1. HQ France (OVH SAS). "Our infrastructure, located in Gravelines, France" [1]; catalog lists datacenter country `FR` per model [4].
2. Base URL `https://oai.endpoints.kepler.ai.cloud.ovh.net/v1` (catalog `model_base_url`) [4]; API access key per request [1]; "Function Calling (Tools) - Lets the model invoke pre-defined functions" [1]; `function_calling: true` for Qwen3.8-27B and gpt-oss-20b [4].
3. `Qwen3.8-27B` 262k, available; `gpt-oss-20b` 131k; `Mistral-Small-3.2-24B-Instruct-2506` 128k listed but `available: false` [4].
4. Catalog: Qwen3.8-27B 0.40 / 2.70, gpt-oss-20b 0.04 / 0.15 per 1M in/out; the catalog JSON carries no currency field; OVH price pages are per-country, ex. VAT [4][7]. Currency for these numbers: UNVERIFIED (EUR assumed for FR/DE storefronts).
5. **(d) nothing / (c) alerts.** "As of now, the AI Endpoints platform does not impose any usage limits for API requests, apart from the rate and payload size limiting. However, we are considering introducing a usage limit feature in the future." [1]. Prepaid account: "If you do not have enough funds, your account balance will be negative and will remain pending payment" and an alert threshold only sends "a notification email" [5]. Cloud credit: "cloud credit is debited first and any outstanding amount will then be paid by other available payment methods" [6]. Rate limit 400 req/min per project and model [1].
6. "Data is not stored or shared during or after model use" [1]; product page: "Your data will never be used to train or improve our AI models", "Zero data retention" [7]. GDPR/DPA: OVH Public Cloud Special Conditions, Appendix 10 [1].
7. Monthly Public Cloud invoice or prepaid account (which can go negative) [5]; USD 200 free credit for a first project [7]. Individual sign-up: not checked (OVH sells to individuals; UNVERIFIED for this product).

## Scaleway Generative APIs

1. HQ Paris (data processor at 8 rue de la Ville l'Evêque, 75008 Paris) [13]; models served from the Paris region (pricing page heading "Paris") [8].
2. `base_url = "https://api.scaleway.ai/v1"` with a Scaleway API secret key [15]; "Scaleway's Chat Completions API supports function calling as introduced by OpenAI ... All the chat models hosted by Scaleway support function calling." [10]. Docs even have an "Integrating Generative APIs with Openclaw" page [9].
3. `qwen3.6-35b-a3b` 256k, Serverless yes [9]; `gemma-4-26b-a4b-it` 256k [9]; `mistral-small-3.2-24b-instruct-2506` listed (serverless availability not confirmed in the excerpt read) [9]; `gpt-oss-20b` serverless "No" [9].
4. EUR, "Prices before tax": qwen3.6-35b-a3b 0.25 / 1.50; gemma-4-26b-a4b-it 0.25 / 0.50; free tier "on the first 1,000,000 tokens" [8].
5. **(c) alerts only.** "Billing alerts allow you to oversee your expenses efficiently. This feature allows you to create alerts that notify you when predefined budget thresholds are met." [12]. No sentence about stopping or blocking; rate limits are per-minute token/request limits, not budgets [11].
6. "By default we apply a Zero Data Retention Policy, collecting only data required to provide the service reliably and securely"; GDPR compliant; AI Services Specific Conditions PDF [13].
7. Monthly invoice; payment method must be registered (EUR 1 authorisation) [11][14]. Account types include "Personal project" [14], so individuals can sign up.

## Mistral AI La Plateforme

1. HQ Paris. "By default, your data is hosted in the European Union. You may, however, explicitely use our US API endpoint" [18]; some features may temporarily transfer data outside the EU (subprocessors list) [18].
2. `api.mistral.ai` (models overview) [20]; API key; function calling documented with a "non-exhaustive list" of capable models incl. Mistral Small [21]; Mistral Small 4 model card: function calling supported [19].
3. `mistral-small-2603` (Mistral Small 4, "119B parameters with 6.5B active", 256k context, Apache 2.0, released 2026-03-16) [19]. No Qwen models. Ministral 3 8B / 3B exist for smaller needs [20].
4. USD 0.15 / 0.60 per 1M in/out; cached input 10 % [19]. Plan prices shown "Excluding taxes" [22].
5. **(a) hard limit, org and workspace level.** "The Organization monthly spending limit caps API and Vibe consumption across the Organization. If the Organization reaches its monthly spending limit, API access can be suspended until the next month begins or an admin increases the limit." [16]. Workspace: "By default, Workspaces have no monthly cap ... If a Workspace reaches its monthly spending limit, API access for that Workspace is suspended until the next month begins or an admin increases the limit." and "It cannot be higher than the Organization spending limit." [17]. Note the hedge "can be suspended" at org level; set both. Billing page: "Use Monthly spending limit (API and Vibe) to configure a monthly usage cap" [23].
6. Studio Free mode: "we may use your data (input and output) to train our artificial intelligence models" with opt-out; pay-as-you-go: "Customers retain full control over this processing and have the right to opt out at any time" [24a]. ZDR "available only with pay-as-you-go and only for stateless API calls" [24b]. DPA at mistral.ai/terms#data-processing-addendum [18].
7. "Free mode is the default state for new accounts"; "If pay-as-you-go is enabled, additional usage is billed per token" [22b]; Free plan includes "$10 /mo in API credits" [22]. Card-based monthly billing with credits [23]. Individuals can sign up (Free mode default).

## IONOS AI Model Hub

1. HQ Montabaur, Germany. "All inference is performed in IONOS CLOUD data centers in Germany, and your prompts and the generated outputs are processed there and nowhere else." [26].
2. `POST https://openai.inference.de-txl.ionos.com/v1/chat/completions` [25]; token from DCD Token Manager [28]; Qwen3.8-27B "Tool calling: Supported" [25].
3. `Qwen/Qwen3.8-27B` 262K, FP8, launched 2026-08-27 [25]; `Mistral Small 24B Instruct` and `Qwen3.5-9B` also active [29].
4. EUR (German price page): Qwen3.8-27B 0,40 / 2,70; Mistral Small 24B Instruct 0,10 / 0,30; Qwen3.5-9B 0,10 / 0,15 per 1M in/out [4b]; USD page shows 0.45 / 2.70 for Qwen3.8-27B [30b]. VAT wording not found on the page: UNVERIFIED.
5. **(c) alerts only.** "Once the set threshold is exceeded, you will receive a notification via email" and "the Cost Alert Notification feature does not execute any other operation - especially no changes to any service." [24].
6. Prompts/outputs "not written to any log or to persistent storage", "not used to train, fine-tune or otherwise improve any model"; DPA "applies as part of your contract with IONOS CLOUD and does not require separate signature" [26].
7. Monthly invoice; sign-up form has "Company (optional)", USD 200 / 30-day trial, "Payment details are required to activate the full version" [31].

## Nebius Token Factory (formerly AI Studio)

1. HQ Amsterdam (Nebius B.V.). "Data centers are located in Finland and France and US, and meet EU and US data-residency requirements." [27b]. The serverless region used for a given request is not selectable on the pages read; retained speculative-decoding data "stored in Finland (EU)" [27c].
2. `https://api.tokenfactory.nebius.com/v1/` with API key; Google/GitHub login [27a]; function calling documented [27d].
3. `Qwen/Qwen3-32B` is deprecated on 2026-08-31 with `nvidia/Nemotron-3_5-Lightning` as replacement; remaining Qwen is `Qwen/Qwen3.5-397B-A17B` [27e]. A ~27B Qwen3 model: none found.
4. USD; per-model prices are behind login (`tokenfactory.nebius.com/organization/prices`): UNVERIFIED.
5. **(d) no cap.** "Your card is automatically charged in either of the following cases: At the start of the month, if your balance is negative; When the configured billing threshold is reached. The charge amount is calculated to bring your balance back to zero." Manual top-up only avoids automatic charging; "If a card charge fails, your account is suspended." [27].
6. Speculative decoding stores inputs/outputs by default; ZDR opt-in at organization level: "your inputs (prompts) and outputs (responses) are not stored on our systems after each request is processed"; DPA exists [27c].
7. Card mandatory at onboarding, USD 1 trial credit for 30 days, monthly invoice for negative balance; "Bank transfers are available to companies only and are not supported for individual accounts" (so individual accounts exist) [27].

## T-Systems / Open Telekom Cloud AI Foundation Services

1. HQ Germany (T-Systems). Open-source models on T-Cloud, "Hosted on Telekom's sovereign infrastructure"; proprietary models on Azure/GCP; "Data processing happens inside the EU/EEA or in countries with an EU adequacy decision" [30][30c].
2. `https://llm-server.llmhub.t-systems.net/v2`, Bearer API key from apikey.llmhub.t-systems.net [30a].
3. Qwen 3.8 27B FP8, Mistral Small 4, Gemma 4, GPT-OSS 120B listed [30a].
4. EUR 0.20 / 0.65 per 1M in/out (example T-Cloud LLM price) [30].
5. **Fails on price floor, no cap.** "Minimum Monthly Commitment ... Essential 1,000 €" and "Minimum Monthly Commitment is the floor of your monthly billing" [30]; rate limits return 429, no budget feature [30b].
6. "Customer prompts and responses are never saved or used to train or fine-tune any model"; DPA on request [30c].
7. Self-service via T-Cloud Marketplace, business-oriented; individual sign-up UNVERIFIED.

## Aleph Alpha

Enterprise platform (PhariaAI) "for enterprises and governments"; German sites (Heidelberg, Berlin, Bayreuth, Munich); no public self-service pay-as-you-go API, pricing or OpenAI-compatible endpoint found on aleph-alpha.com or docs.aleph-alpha.com [32][32a]. Reports of a Cohere merger come from third-party sites only: UNVERIFIED. **Fails** (no product to cap).

## Infomaniak AI Tools (Switzerland, not EU)

1. HQ Geneva. "end-to-end processing in Switzerland" [41]. Switzerland has an EU adequacy decision but is not EU.
2. Endpoint `https://api.infomaniak.com/2/ai/{product_id}/openai/v1/chat/completions` (developer portal path; page is JS-rendered, content not extracted) [42]; API token [41]. Product page: "Function calling to connect your models to your applications" [40b].
3. `mistralai/Mistral-Small-4-119B-2603`, `mistralai/Ministral-3-14B-Instruct-2512`, `google/gemma-4-31B-it`, `nvidia/NVIDIA-Nemotron-3-Nano-30B-A3B-FP8`; Qwen only as `Qwen/Qwen3.5-122B-A10B-FP8` and 397B [40]. Context windows not on the price page.
4. CHF per 1M in/out: Mistral-Small-4 0.20 / 0.75; Ministral-3-14B 0.30 / 0.40; gemma-4-31B 0.20 / 0.40; Nemotron-3-Nano-30B 0.05 / 0.20; Qwen3.5-122B 0.40 / 3.20. "Prices do not include VAT" [40].
5. **Limit exists, behaviour undocumented.** "A spending limit can be set by a user with billing rights within the organization and for the product, in order to limit unexpected costs." [41]. Whether requests are blocked at the limit: UNVERIFIED. API tokens have no per-token budget [41b].
6. "guarantee data protection through end-to-end processing in Switzerland" [41]; retention/training statement not on the pages read.
7. "You will be billed at the end of the month according to the number of tokens consumed"; "A credit card is required to start using the API"; 1M free credits for one month [41]. Individuals: Infomaniak sells to individuals; not explicitly stated for this product.

## Cortecs (Austria) — router over EU providers

1. HQ "Althanstraße Nr. 4, Floor 6, 1090 Vienna, Austria" [33]. Sovereign Cloud setting: "ensure that your project uses only providers located within the European Union" [36]. Cortecs is a router: "cortecs automatically selects the best available provider for you" [36b]. Which upstream providers run Qwen3.8-27B: UNVERIFIED.
2. `https://api.cortecs.ai/v1`, API key from the console [34b]; catalog shows "Tools" tag on the models listed [33].
3. `Qwen3.8-27B` 262.1K, Sovereign Cloud; also `Qwen3.6-35B-A3B` 256K, `Gemma 4-26B A4B` 256K [33].
4. EUR: Qwen3.8-27B 0.09 / 0.359; Qwen3.6-35B-A3B 0.15 / 0.50; Gemma 4-26B-A4B 0.10 / 0.50 per 1M in/out [33]; "flat 5% service fee ... applied to the token charges calculated using the upstream provider's official published rates" [33b]; VAT via VIES validation for business accounts [34].
5. **(a)+(b).** Prepaid: "Add funds before sending API requests. Requests are charged against the available project balance." and "If the balance reaches zero, API requests fail until more funds are added." Auto top-up is optional ("Set an amount and threshold") [34]. Budgets at Project / Team / User / API-key level: when exceeded "the request is blocked with an error message", monthly reset "1st of the month, 00:00 UTC" [35].
6. "Cortecs never stores your prompts or uses them for model training. All payload data is processed strictly in temporary memory" [33]; ZDR routing option; DPA at cortecs.ai/dpa [33][36c].
7. Prepaid by credit card or SEPA; "Private and Business customer types" [34]. Minimum top-up: not stated.

## Regolo (Italy, Seeweb)

1. "Seeweb S.r.l. with registered office in Italy, Frosinone" ; "Personal Data are stored on servers located within the European Union" [38].
2. OpenAI-compatible endpoint `https://api.regolo.ai/v1/chat/completions` (from docs via search snippet; docs page body not extracted); function-calling feature page exists in the docs nav [37b]. UNVERIFIED beyond that.
3. `qwen3.8-27b`, `gemma4-31b`, `gpt-oss-20b`, `mistral-small-4-119b` [37]. Context windows not on the price page.
4. EUR per 1M in/out: qwen3.8-27b 0.50 / 2.10; gemma4-31b 0.40 / 2.10; gpt-oss-20b 0.10 / 0.42; "Prices exclude VAT, applied only in Italy" [37].
5. **Limit exists, blocking not stated.** "Is there a spending cap or budget limit I can set? Yes. You can configure daily token limits for your account and individual API keys." and "You can set spending limits directly within your key's settings" [37]. Behaviour at the limit: UNVERIFIED.
6. "Zero Data Retention" marketing on the home page; terms: EU servers [38].
7. Pay-as-you-go or subscriptions (Core EUR 39/month); free 30-day trial without card [37]; subscription fees "paid by PayPal in advance" [38]; PAYG billing mechanics: UNVERIFIED.

## HostYourAI (Netherlands)

HostYourAI B.V.; "Your data and your models stay on European GPUs" [44]; `hostyourai.com/api/v1`, "Currency: EUR" [43b]; EUR per 1M in/out: Mistral Small 3.2 24B 0.17 / 0.40, Qwen3.5 9B 0.17 / 0.23, Gemma 4 26B A4B 0.29 / 0.58 [43]. Prepaid: "You pay per token, per model class, from one prepaid credit balance"; "Optional automatic top-up ... refills your balance from a saved card when it drops below your threshold" [44][43b]. Zero-balance behaviour and tool calling: UNVERIFIED.

## Hetzner Inference API (experimental)

Hetzner Online GmbH, Gunzenhausen [39b]. `https://inference.hetzner.com/api/v1`, models `Qwen/Qwen3.6-35B-A3B-FP8` and `Qwen3.8-27B`; "As long as the Inference API remains in experimental status, it is free of charge"; users "should not use the platform for production environments"; per key per 60 s: 4M input, 100k output tokens, 10 requests; "We do not store the content of request and response" [39]. Data-centre location and tool calling not stated. Zero spend by construction, but no SLA.

## Not EU-hosted / excluded

DeepInfra and Together AI are US companies; no official EU inference region documentation was found in this pass (UNVERIFIED, not pursued further).

## Open questions / unverified

- Cortecs: identity of the upstream EU providers behind "Sovereign Cloud" for Qwen3.8-27B; minimum top-up amount.
- Mistral: the org-level wording is "can be suspended"; whether suspension is immediate at the limit or after a billing-cycle lag is not documented. Default training use on PAYG (opt-out wording) should be confirmed in the account settings.
- Regolo, Infomaniak, HostYourAI: whether their spending limit / zero balance actually rejects requests.
- OVHcloud catalog price currency; IONOS VAT wording; Nebius per-model prices (login only).
- Scaleway serverless availability of `mistral-small-3.2-24b-instruct-2506` (row not fully read).
- Individual (non-company) sign-up for OVHcloud, IONOS, T-Systems, Infomaniak AI Tools.

## Sources (all accessed 2026-09-13)

1. https://docs.ovhcloud.com/en/guides/public-cloud/ai-machine-learning/ai-endpoints-capabilities
2. https://docs.ovhcloud.com/en/guides/public-cloud/ai-machine-learning/ai-endpoints-getting-started
3. https://docs.ovhcloud.com/en/guides/public-cloud/ai-machine-learning/ai-endpoints-catalog-api
4. https://catalog.endpoints.ai.ovh.net/rest/v1/models_v2 (JSON catalog)
4b. https://cloud.ionos.de/managed/ai-model-hub (EUR price table)
5. https://docs.ovhcloud.com/en/guides/account-and-service-management/managing-billing-payments-and-services/manage-payment-methods
6. https://docs.ovhcloud.com/en/guides/account-and-service-management/managing-billing-payments-and-services/add-cloud-credit-to-project
7. https://www.ovhcloud.com/en/public-cloud/ai-endpoints/
8. https://www.scaleway.com/en/pricing/model-as-a-service/
9. https://www.scaleway.com/en/docs/generative-apis/reference-content/supported-models/
10. https://www.scaleway.com/en/docs/generative-apis/how-to/use-function-calling/
11. https://www.scaleway.com/en/docs/generative-apis/reference-content/rate-limits/
12. https://www.scaleway.com/en/docs/billing/how-to/use-billing-alerts/
13. https://www.scaleway.com/en/docs/generative-apis/reference-content/data-privacy/
14. https://www.scaleway.com/en/docs/account/how-to/create-an-account/
15. https://www.scaleway.com/en/docs/generative-apis/quickstart/
16. https://docs.mistral.ai/admin/billing-usage/usage-limits
17. https://docs.mistral.ai/admin/workspaces/usage-limits
18. https://help.mistral.ai/en/articles/347629-where-do-you-store-my-data-or-my-organization-s-data
19. https://docs.mistral.ai/models/mistral-small-4-0-26-03
20. https://docs.mistral.ai/getting-started/models/models_overview
21. https://docs.mistral.ai/capabilities/function_calling
22. https://mistral.ai/pricing
22b. https://docs.mistral.ai/admin/billing-usage/subscriptions
23. https://docs.mistral.ai/admin/billing-usage/billing
24. https://docs.ionos.com/cloud/set-up-ionos-cloud/management/usage/cost-alert
24a. https://help.mistral.ai/en/articles/323757-do-you-use-my-user-data-to-train-your-artificial-intelligence-models
24b. https://help.mistral.ai/en/articles/347612-can-i-activate-zero-data-retention-zdr
25. https://docs.ionos.com/cloud/ai/ai-model-hub/models/llms/qwen3-8-27b.md
26. https://docs.ionos.com/cloud/ai/ai-model-hub/governance-and-compliance/data-handling
27. https://docs.tokenfactory.nebius.com/other-capabilities/billing-new
27a. https://docs.tokenfactory.nebius.com/
27b. https://nebius.com/services/token-factory
27c. https://docs.tokenfactory.nebius.com/legal/legal-quick-guide
27d. https://docs.tokenfactory.nebius.com/ai-models-inference/function-calling.md
27e. https://docs.tokenfactory.nebius.com/august-2026-deprecation-notice.md
28. https://docs.ionos.com/cloud/ai/ai-model-hub/how-tos/access-management
29. https://docs.ionos.com/cloud/ai/ai-model-hub/models/llms.md
30. https://docs.llmhub.t-systems.net/plans/
30a. https://docs.llmhub.t-systems.net/
30b. https://docs.llmhub.t-systems.net/reference/rate-limits/ ; https://cloud.ionos.com/managed/ai-model-hub (USD prices)
30c. https://docs.llmhub.t-systems.net/reference/enterprise-trust/
31. https://cloud.ionos.com/compute/sign-up
32. https://www.aleph-alpha.com/
32a. https://docs.aleph-alpha.com/phariaai-home/latest/index.html
33. https://cortecs.ai/serverlessModels ; https://cortecs.ai/
33b. https://cortecs.ai/pricing
34. https://docs.cortecs.ai/web-console/billing.md
34b. https://docs.cortecs.ai/member-quickstart.md
35. https://docs.cortecs.ai/web-console/budgets.md
36. https://docs.cortecs.ai/security-and-compliance/sovereign-cloud.md
36b. https://docs.cortecs.ai/routing/routing-concept.md
36c. https://docs.cortecs.ai/security-and-compliance/zero-data-retention-zdr.md
37. https://regolo.ai/pricing/
37b. https://docs.regolo.ai/
38. https://regolo.ai/terms-and-conditions/
39. https://docs.hetzner.com/general/company-and-policy/experiments/inference/
39b. https://www.hetzner.com/legal-notice/
40. https://www.infomaniak.com/en/hosting/ai-services/prices
40b. https://www.infomaniak.com/en/hosting/ai-services
41. https://www.infomaniak.com/en/support/faq/2845/getting-started-guide-ai-services-sovereign-ai-services
41b. https://www.infomaniak.com/en/support/faq/2582/add-and-manage-infomaniak-api-tokens
42. https://developer.infomaniak.com/docs/api/post/2/ai/%7Bproduct_id%7D/openai/v1/chat/completions
43. https://hostyourai.com/pricing
43b. https://hostyourai.com/docs
44. https://hostyourai.com/en/ ; https://hostyourai.com/en/service/openai-compatible-api

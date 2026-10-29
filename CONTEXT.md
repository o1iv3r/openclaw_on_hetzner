# OpenClaw on Hetzner

A single always-on personal agent (OpenClaw) hosted on one small Hetzner Cloud server, built as a security-first sandbox experiment and as a vehicle for learning infrastructure-as-code.

## Language

**Token Budget**:
The hard monthly cap on model-provider spend, EUR 10. When exhausted, the agent stops taking turns until the next month; it is not merely an alert.
_Avoid_: budget (unqualified), cost limit, quota

**Music Budget**:
The cap on song generation, USD 5 a month: prepaid fal credits with auto top-up off, so fal refuses songs once they are used up, topped up by hand at most USD 5 a month. Separate from the Token Budget: songs do not draw on it, but the agent turns around a song do.
_Avoid_: song quota, music limit

**Server Cost**:
The fixed monthly Hetzner bill for the server, about EUR 7 including VAT (CX23 plus IPv4). Separate from and not counted against the Token Budget.
_Avoid_: hosting fee, infra budget

**Channel**:
A messaging surface through which the operator talks to the agent. Slack is the first Channel; Signal follows once a dedicated phone number exists.
_Avoid_: integration, connector, bot

**Scope**:
A named grant of access to one piece of the operator's data or tooling, added deliberately one at a time. On day one the agent has no Scope beyond its own workspace and web access.
_Avoid_: permission, integration, capability

**Rebuild**:
Destroying the server and recreating it from the infrastructure code, accepting loss of agent memory and workspace. Acceptable at any time during the test phase.
_Avoid_: redeploy, reset

**Routine**:
A recurring task the agent runs on the operator's behalf, created, listed and cancelled by request over a Channel. Each run of a Routine draws on the Token Budget.
_Avoid_: cron job, automation, schedule, heartbeat

**Vault**:
The operator's notes, a folder of Markdown files owned by the agent's workspace and mirrored to one private git repository. The first planned Scope.
_Avoid_: notes app, knowledge base, wiki

**Internal Agent** / **Web Agent**:
Two agents in the one gateway with separate workspaces: the Internal Agent holds the Vault and never reads the web; the Web Agent runs web search and web-reading Routines and never sees the Vault.
_Avoid_: main agent, research agent, bot

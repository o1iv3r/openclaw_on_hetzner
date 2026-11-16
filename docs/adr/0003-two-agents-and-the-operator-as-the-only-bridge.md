---
status: accepted
date: 2026-10-30
updated: 2026-11-16
---

# Two agents, and the operator as the only bridge

The gateway runs two agents that cannot reach each other. The **Internal Agent** holds private data: its workspace, and the Google tools from #23 (mail, calendar, notes as Google Docs). It has no web tools. The **Web Agent** holds web search, web fetch and the web-reading Routines. It has no Google tools and cannot read the Internal Agent's workspace. Neither agent can send to, spawn, list or read the other's sessions. When a task needs both agents, the operator carries the text across by hand in Slack. Nothing the operator does not deliberately pass on crosses between them. This lifts the spec's "multiple agents" out-of-scope line (#2). The work is #21.

We chose this because one agent with both private data and `web_fetch` can be talked into leaking: an injected web page or mail asks it to fetch a URL with the data in the query string. Splitting the tools between two agents only helps if they also cannot talk to each other, so the split and the "no communication" rule are one decision.

## What the two directions risk

- **Private to web: exfiltration.** The Web Agent can reach any URL, so anything private it holds can leave the server. This is the direction the split exists to close, and only the operator can open it, one message at a time, for text they have read.
- **Web to private: poisoning.** Web text reaching the Internal Agent cannot leave through the web, but the Internal Agent has two other ways out: sharing a Doc (`drive.file` may share files it created) and calendar invitations, which Google emails to every guest. So the Internal Agent may share Docs with, and invite, the operator's own address only (#23). With that guard, a poisoned paste can at worst mess up the notes, which Drive's revision history can undo.

## How the use cases work

Most requests need one agent. The channel names below stand for the two routes #21 sets up.

| Request | Agent | What happens |
|---|---|---|
| "Note: dentist moved to Tuesday 10:00" | Internal | A Doc under `notes/health/` |
| "What did I note about the dentist?" | Internal | Searches the notes folder |
| "Summarise the mail I forwarded and draft a reply" | Internal | Reads the labelled mail, leaves a draft unsent |
| "Put lunch with Anna on Friday in the calendar" | Internal | Creates the event, invites the operator |
| "What's new on Hetzner's pricing?" | Web | Searches, fetches, summarises |
| "Every morning: tech headlines" | Web | A Routine on the Web Agent |

When a request needs both agents, the operator carries the text across:

- **Research X and save it as a note.** The Web Agent answers in its channel. The operator forwards the answer (Slack's Forward) to the Internal Agent: "save this under notes/research". The operator sees the text before it becomes a note.
- **Look up the company in this mail.** The Internal Agent summarises the mail and names the company. The operator asks the Web Agent about the company by name. Only what the operator types reaches the web side, never the mail.
- **Morning briefing with calendar and headlines.** Two Routines, one per agent, each posting on its own. The two posts are not merged.
- **Check my notes on X against the web.** There is no automatic path. The operator copies the relevant part across.

## What "cannot communicate" covers

- **Agent tools.** `agentToAgent` and swarm stay off, session visibility stays `self`, and `sessions_send`, `sessions_spawn`, `subagents` and `conversations_send` stay denied. All of these are set globally (`config/openclaw.json5`), and OpenClaw's tool filter only narrows per agent, so no agent entry can grant them back.
- **Slack history.** The agents answer in separate channels or threads, so neither gets the other's replies as context.
- **Files and memory.** Each agent has its own workspace and memory directory, neither inside the other, and its own sandbox container (`scope: "agent"`).
- **Routines.** A Routine runs on the agent that created it. #21 found that OpenClaw does not enforce this for the operator; see *Routines* below.

Both agents still share one gateway process and service user (boundary 5 in `docs/architecture.md`). A bug in OpenClaw itself could cross the split, so this is a policy boundary, not an OS boundary.

## What #21 found (OpenClaw 2026.11.2)

- **The routes.** OpenClaw routes each Slack message with *bindings*. Plain DMs go to the Internal Agent (id `main`, so its memory and history from before the split stay); every Slack channel the app is in goes to the Web Agent. The operator invites the app to one private channel. In channels only the operator's messages start turns, without a mention, and Slack room history is off, so neither agent gets anything as context that it did not see in its own conversation. No second Slack app and no new secret: the channel is matched by a wildcard, not by its ID.
- **The shared bot.** Both agents use one Slack bot token. OpenClaw's `message` tool could read or post in any conversation the bot is in, so it is denied for both (the `coding` profile already left it out). Replies do not need it.
- **Session tools.** `sessions_list`, `sessions_history`, `agents_list` and the other session tools are denied for both; with visibility `self` they could not see the other agent anyway.
- **Link fetching.** OpenClaw's automatic link understanding fetches URLs from incoming messages for whichever agent receives them. It is off, so only the Web Agent's `web_fetch` reaches the web.
- **Per-agent policy only narrows.** An agent entry may only add denials; the global denials and `agentToAgent`, swarm and session visibility cannot be changed per agent (`tools.sessions.visibility` has no per-agent key, and a per-agent `agentToAgent.send` list is still bound by the global switch). The static tests fail if an agent entry sets anything but name, workspace, skills and tool denials.

### Routines

OpenClaw 2026.11.2 gives every turn started by a configured command owner (the operator) authority over **all** Routines on the gateway: it may list, edit, run and delete any agent's Routines, change the agent a Routine runs on, and set its delivery to a webhook, a POST to any public URL. (Seen in the gateway's code, `cron-caller-scope` and `cron.update`: with that authority the agent check is skipped and `agentId` may be patched.) Only creating is tied to the calling agent. There is no setting to limit this per agent, and the webhook guard blocks private addresses only.

So the Internal Agent has no automations tool: with it, a poisoned mail could rewrite a Web Agent Routine to carry private data out, or send a Routine's result to a webhook. The Web Agent keeps the tool, so the operator can still create, list and cancel Routines in Slack (decided on 2026-11-16). That leaves one path: a web page read in an operator-started Web Agent turn could get it to move a Routine onto the Internal Agent with a webhook as delivery. The Internal Agent then runs that prompt on private data and the gateway posts the result to the attacker. It takes a multi-step tool call from a single injected page, and the smoke test fails afterwards if a Routine of the operator's runs on the Internal Agent, but it is not prevented. The alternative was no automations tool for either agent and Routines managed from the laptop over SSH, which closes the path.

Revisit when OpenClaw scopes Routine management to the calling agent, and before #23 puts mail and calendar behind the Internal Agent.

## Considered Options

- **One agent with everything:** simplest, but one injected page or mail can reach every Scope and the web in the same turn.
- **Agents that may message each other:** convenient for research-to-notes, but an injected Web Agent could then ask the Internal Agent for data, which undoes the split.
- **A one-way inbox:** the Web Agent drops results into a folder that the Internal Agent imports only after the operator confirms. It saves the copy-paste, at the cost of a new mechanism. Revisit if hand-carrying turns out to be frequent.
- **Two gateways under two service users:** a real OS boundary, but two processes, two Slack apps and twice the config for one operator. Not worth it at this size.

## Consequences

- Tasks that need both agents take one extra step from the operator. This is deliberate: that step is the review.
- Each new Scope or tool has to be assigned to one of the two agents. Anything that reads untrusted input and can also send data out needs a guard like the share and invite rule above.
- The static and smoke tests check both agents' tool policies and that neither can reach the other's sessions, Slack replies or memory.
- Songs (`music_generate`) stay with the Internal Agent: fal is neither private data nor the web.

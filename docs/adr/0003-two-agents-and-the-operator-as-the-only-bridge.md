---
status: accepted
date: 2026-10-30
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
- **Routines.** A Routine runs on the agent that created it. #21 checks whether OpenClaw lets a Routine target another agent, and blocks that if it does.

Both agents still share one gateway process and service user (boundary 5 in `docs/architecture.md`). A bug in OpenClaw itself could cross the split, so this is a policy boundary, not an OS boundary.

## Considered Options

- **One agent with everything:** simplest, but one injected page or mail can reach every Scope and the web in the same turn.
- **Agents that may message each other:** convenient for research-to-notes, but an injected Web Agent could then ask the Internal Agent for data, which undoes the split.
- **A one-way inbox:** the Web Agent drops results into a folder that the Internal Agent imports only after the operator confirms. It saves the copy-paste, at the cost of a new mechanism. Revisit if hand-carrying turns out to be frequent.
- **Two gateways under two service users:** a real OS boundary, but two processes, two Slack apps and twice the config for one operator. Not worth it at this size.

## Consequences

- Tasks that need both agents take one extra step from the operator. This is deliberate: that step is the review.
- Each new Scope or tool has to be assigned to one of the two agents. Anything that reads untrusted input and can also send data out needs a guard like the share and invite rule above.
- The static and smoke tests check both agents' tool policies and that neither can reach the other's sessions, Slack replies or memory.

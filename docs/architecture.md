# Architecture

What runs where, and which boundary stops what. Vocabulary from [CONTEXT.md](../CONTEXT.md); decisions from [ADR 0001](adr/0001-rootless-podman-not-docker.md) and [ADR 0002](adr/0002-terraform-stops-at-the-cloud-boundary.md).

## Components and security boundaries

Each dashed box is a boundary. Crossing one requires a credential or is impossible by construction. Numbers refer to the table below.

```mermaid
flowchart TB
    subgraph LAPTOP["Laptop  (boundary 1: you hold every credential)"]
        direction TB
        repo["Git repo\nTerraform · cloud-init template\nPodman units · OpenClaw config\ntests · scripts · walkthroughs"]
        tf["terraform CLI\nlocal state, gitignored"]
        env["Two local secrets files (gitignored, owner-only)\nlaptop-only: Hetzner token\nserver-bound: OpenAI key · OpenRouter key · Slack tokens · gateway token"]
        ssh["ssh · scp\nyour private key"]
        browser["Browser\nweb UI via tunnel"]
    end

    subgraph CLOUD["Third-party services  (boundary 2: their accounts, your keys)"]
        hapi["Hetzner Cloud API"]
        slack["Slack\n(your private workspace)"]
        openai["OpenAI API\n(dedicated project,\nhard spend limit)"]
        openrouter["OpenRouter API\n(songs only: Lyria 3 Pro,\nkey with monthly limit)"]
        web["Public web pages\n(untrusted content)"]
    end

    phone["Phone\nSlack app"]

    subgraph SERVER["Hetzner server CX23  (boundary 3: Hetzner firewall, inbound TCP 22 only)"]
        direction TB
        subgraph ROOT["OS as root  (boundary 4: sudo)"]
            sshd["sshd\nkey-only, no root login"]
            ci["cloud-init\nruns once at first boot"]
            upg["unattended-upgrades"]
        end
        subgraph SVC["Service user 'openclaw'  (boundary 5: unprivileged, rootless Podman)"]
            direction TB
            secrets["secrets env file\n(pushed over SSH,\nowner-only)"]
            gw["OpenClaw gateway (container)\npinned stable version\nlistens 127.0.0.1:18789 + token\nholds: OpenAI and OpenRouter keys,\nSlack tokens, session store,\nagent workspace"]
            subgraph SBX["Tool sandboxes  (boundary 6: no network, read-only root, no capabilities)"]
                sb["exec / read / write / process\nsees only the agent workspace"]
            end
        end
    end

    tf -- "1. apply / destroy\n(Hetzner token)" --> hapi
    hapi -- "creates server + firewall,\nhands over cloud-init" --> ci
    ssh -- "2. push server-bound file only\n(SSH key, port 22)" --> sshd
    sshd --> secrets
    secrets -. "read at start" .-> gw
    ssh -- "3. tunnel -L 18789" --> sshd
    sshd -. "loopback" .-> gw
    browser --> ssh
    phone --> slack
    gw -- "outbound websocket\n(socket mode, no inbound port)" --> slack
    gw -- "outbound HTTPS\n(OpenAI key)" --> openai
    gw -- "music_generate\n(OpenRouter key)" --> openrouter
    gw -- "web_fetch / web_search\n(host side, not sandboxed)" --> web
    gw -- "podman run via the user's\nPodman socket (rootless)" --> sb
```

## The boundaries, and what each one stops

| # | Boundary | What crosses it | What it stops |
|---|---|---|---|
| 1 | Your laptop | Nothing inbound. Outbound only: Terraform to Hetzner, SSH to the server, browser to the tunnel. | Nothing on the server can reach your laptop. Terraform state and all secrets exist only here. Losing the laptop is a "rotate every key" event. |
| 2 | Third-party accounts | Your keys, scoped: Hetzner token (laptop only), OpenAI key (server, one project with a hard limit), OpenRouter key (server, monthly limit, one model), Slack tokens (server, one private workspace). | A leaked OpenAI key can spend at most the Token Budget, a leaked OpenRouter key at most the Music Budget. A leaked Slack token reaches an empty workspace. The Hetzner token never leaves the laptop, so the server cannot create servers. |
| 3 | Hetzner firewall | TCP 22 inbound from anywhere. All outbound. | Every other inbound connection is dropped before it reaches the OS. The gateway port is not reachable from the internet even if it were misconfigured to bind publicly. |
| 4 | Root on the OS | sudo from the admin user, which needs your SSH key. | The service user cannot install packages, change the firewall, read root's files, or touch other users. |
| 5 | The service user | The gateway process and rootless Podman run here. Secrets file is readable by this user only. | A compromised gateway is one unprivileged user, not root (ADR 0001). This is the boundary Docker's socket would have erased. |
| 6 | The tool sandbox | Shell, file and process tools run inside. No network. Only the agent workspace is mounted. | Untrusted content the agent reads cannot make a tool reach the internet, read the secrets file, or touch anything outside the workspace. |

Two things are deliberately **not** protected, and the design accepts them:

- **The gateway itself is trusted.** It holds the OpenAI key and Slack tokens in memory and its web-fetch tool runs on the host, outside boundary 6. Prompt injection through a fetched page can make the agent say wrong things or spend tokens; it cannot make a tool escape boundary 6, and boundary 2 caps the spend. That is why day one has no Scope: there is nothing personal behind the gateway to exfiltrate.
- **OpenAI sees every message.** Accepted in the threat ranking; a hosted small model was a requirement.

## Where each credential lives

| Credential | Laptop | Server | Used by |
|---|---|---|---|
| Hetzner API token | laptop-only secrets file | never; the push script refuses to copy it and the smoke test asserts its absence | Terraform (boundary 1 → 2) |
| SSH private key | your key file | never (only the public key) | ssh, scp, tunnel |
| OpenAI API key | server-bound secrets file | service user's env file | gateway → OpenAI |
| Slack bot + app tokens | server-bound secrets file | service user's env file | gateway → Slack |
| Gateway token | server-bound secrets file | service user's env file | browser → gateway through tunnel |

Server-bound secrets reach the server only through the scp push (arrow 2), which copies the server-bound file and nothing else. The Hetzner token is in a separate laptop-only file precisely so that no push can carry it: a read/write cloud token on the server would let a compromised gateway create servers, outside every boundary above and outside the Token Budget. No secret is ever in Terraform state, cloud-init user data (readable from the metadata service by any process on the box), or git.

## The four flows

**Rebuild** (arrows 1 and 2):

```mermaid
sequenceDiagram
    participant You as Laptop
    participant H as Hetzner API
    participant S as Server
    You->>H: terraform destroy (if a server exists)
    You->>H: terraform apply
    H->>S: create CX23 + firewall (TCP 22) + SSH key, boot Debian 13
    S->>S: cloud-init: admin user, sshd hardening, unattended-upgrades, Podman, service user
    Note over S: no OpenClaw yet
    You->>S: push: server-bound secrets file, gateway unit, OpenClaw config (port 22, your key)
    S->>S: pull the pinned OpenClaw version, start gateway unit
    S->>S: gateway starts under service user, connects outbound to Slack
    You->>S: smoke test over SSH and from outside
```

**Upgrade** (arrow 2 only): `scripts/bump-openclaw.sh` moves the pinned version to the latest stable release and runs the static tests; commit, then push. The push replaces the unit and config, pulls the new version and restarts the gateway. Memory and workspace stay. A Rebuild is only needed for changes to the OS itself (cloud-init).

**Chat turn** (phone to reply): phone → Slack → gateway (over the gateway's own outbound websocket, so no inbound port) → OpenAI for the model call → if a tool is needed, either web fetch on the host or a Podman sandbox for shell and files → reply back through Slack. A Routine is the same turn started by the gateway's scheduler instead of by you.

**Web UI** (arrow 3): browser → local port on the laptop → SSH tunnel → server loopback → gateway, with the gateway token. Nothing listens publicly.

## What comes next: the Vault and the agent split

The first planned Scope is a notes **Vault**: a folder of Markdown files inside the agent workspace, mirrored to one private GitHub repository. Three things keep it inside the existing boundaries:

- **The sync runs outside the sandbox.** A systemd timer under the service user commits and pushes; sandboxes have no network, so the agent can write notes but cannot push. The timer authenticates with a GitHub deploy key scoped to that one repository, which cannot see any other repo and cannot be widened. The key lives outside the sandbox; the agent never reads it.
- **The repository metadata is outside the sandbox too.** A normal checkout inside the workspace would hand the agent a writable `.git` directory, and git runs whatever it finds there: hooks, a custom hooks path, an SSH command, a filesystem monitor. The next timer-driven commit would execute it as the service user, with the deploy key and network. So the Vault folder is a plain working tree with no `.git` inside it. The git directory lives elsewhere in the service user's home, and the timer addresses both explicitly (separate git-dir and work-tree). The timer's git configuration also points hooks at an empty directory. The sandbox sees Markdown files and nothing else; symlinks the agent creates are stored as links, not followed, so they cannot pull outside files into a commit. The smoke test asserts that no `.git` directory is visible from inside the sandbox and that the timer's hooks path is empty.
- **Two agents, two workspaces.** The gateway runs an **Internal Agent** (holds the Vault, never reads the web) and a **Web Agent** (web search and web-reading Routines, never sees the Vault). Both sit inside boundary 5 and share the gateway process, so this is not a hard boundary, but it removes the cheapest attack: an injected web page cannot make file tools read the notes.
- **Git history is the undo.** Anything the agent does to the notes can be reverted from the laptop, where the same repo is opened in Obsidian.

Nothing here is GitHub-specific; any git host with repo-scoped deploy keys works. A European host for the Vault is tracked in [#12](https://github.com/o1iv3r/openclaw_on_hetzner/issues/12), and a European Channel to replace Slack in [#11](https://github.com/o1iv3r/openclaw_on_hetzner/issues/11).

With the Vault, the accepted gap "prompt injection cannot reach anything personal" no longer holds for the Internal Agent; the Scope ADR for the Vault must say so.

## How the gateway reaches Podman

Settled by the spike in #5 (ADR 0001 addendum): the gateway runs in a rootless container built from OpenClaw's official image plus a Podman client, and starts sandboxes through the service user's Podman socket. Holding the socket equals being the service user, so the boundaries above are unchanged. Details: [walkthrough 03](../walkthroughs/03-gateway-podman.md).

## Compared with OpenClaw's own Hetzner guide

OpenClaw ships a [Hetzner install guide](https://docs.openclaw.ai/install/hetzner). It gets a gateway running in an afternoon and is the right choice if that is all you want. Three of its ideas are in this design unchanged: a firewall allowing only TCP 22, the gateway bound to localhost, and the web UI reached through an SSH tunnel.

Where this design goes further (checked against the guide on 2026-09-11):

| Concern | The guide | This design |
|---|---|---|
| How the server is created | Clicking through the Hetzner console | Terraform code: reproducible, reviewable, destroyable in one command (ADR 0002) |
| Who runs OpenClaw | SSH in as root, paths under root's home, Docker | One unprivileged service user with rootless Podman, so a compromised gateway is not root (ADR 0001) |
| Tool sandboxing | Not mentioned, left to the reader | On for every session, no network, workspace only, browser and host-escape tools denied |
| Secrets | One `.env` on the server, written by hand as root | Laptop-only and server-bound files; a push script that refuses to carry the Hetzner token; never in cloud-init or state |
| Spending | Not covered | Hard cap on a dedicated OpenAI project, alert at 80 percent, the Token Budget as a named constraint; songs capped separately by a monthly limit on the OpenRouter key (Music Budget) |
| Versions | Deferred to another page, no pinning strategy | Latest stable release, pinned exactly; upgrading is a one-line commit and a push |
| Verification | None | Static tests on the laptop before a server exists, smoke test against the live box after every Rebuild |
| Recovery and learning | Rebuild means redoing the clicks from memory | Rebuild is two commands and a runbook; every piece of infrastructure ships with a walkthrough |

Where the guide wins: speed and support. It is the documented path, so upstream examples and troubleshooting apply directly. This design steps off that path in one place, Podman instead of Docker, and accepts losing the copy-paste help there.

In one sentence: the guide describes how to get OpenClaw onto a Hetzner box; this design describes how to keep it there safely, cheaply and repeatably, which is the part the guide labels as outside its scope.

# 03 · The gateway under rootless Podman

After this step, a fresh server goes from empty to a running OpenClaw gateway with one command, and you open its web UI in your laptop's browser through an SSH tunnel. The same command upgrades OpenClaw later, without a Rebuild.

| File | What it holds |
|---|---|
| `terraform/cloud-init.yaml.tftpl` | Now also installs Podman and creates the `openclaw` service user |
| `config/openclaw-version` | The one OpenClaw version the server runs, e.g. `2026.10.6` |
| `config/gateway.Containerfile` | The recipe for the gateway image: OpenClaw's official image plus a Podman client |
| `config/openclaw-gateway.container` | The systemd unit that runs the gateway container |
| `config/openclaw.json5` | OpenClaw's own configuration |
| `scripts/push.sh` | Laptop side of the push: checks, bundles, copies over SSH |
| `scripts/server/install-gateway.sh` | Server side of the push: installs, builds, validates, restarts |
| `scripts/tunnel.sh` | Opens the SSH tunnel to the web UI |
| `scripts/bump-openclaw.sh` | Moves the pinned version to the latest stable release |

## The ideas, in five minutes

**A container** is a program packed together with everything it needs (its own small Linux file tree, libraries, Node.js), started in a fenced-off view of the machine. An **image** is the packed, read-only form; a container is a running copy of it. OpenClaw publishes an image for every release, e.g. `ghcr.io/openclaw/openclaw:2026.10.6`.

**Rootless Podman.** Docker, the best-known container tool, runs a background service as root, and anyone who can talk to that service can start a container that mounts the whole disk: effectively root. Podman has no such service. Run *rootless*, it starts containers as an ordinary user, and "root" inside a container is only that user outside it. If the gateway is ever compromised, the attacker is the unprivileged user `openclaw`, not the owner of the server. That is [ADR 0001](../docs/adr/0001-rootless-podman-not-docker.md), and why Docker is not installed at all.

**User namespaces** are how rootless works. The kernel lets a container see user IDs 0, 1, 2, ... that are really a private range of IDs reserved for `openclaw` (listed in `/etc/subuid`). cloud-init makes sure that range exists. `keep-id` in the unit is a refinement: it shows the `openclaw` user inside the container as the image's own `node` user, so files the gateway writes belong to `openclaw` on the server.

**A service user** is an account no human logs into. `openclaw` has no password, no SSH key, no sudo and no login shell. You reach it from the `admin` account with `sudo -u openclaw ...`. Everything OpenClaw owns lives in its home, `/home/openclaw`, which only it can read.

**systemd and lingering.** systemd starts and supervises programs on Linux. Each user can have their own systemd ("user services"), which normally exists only while that user is logged in. Nobody ever logs in as `openclaw`, so cloud-init turns on **lingering** (`loginctl enable-linger openclaw`): the user's systemd starts at boot and keeps the gateway running around the clock, and restarts it if it crashes.

**How a systemd unit runs a container.** `config/openclaw-gateway.container` is a *Quadlet* file: a short, systemd-style description of a container (image, user mapping, mounts, environment). Podman reads it from `~/.config/containers/systemd/` and generates a normal service, `openclaw-gateway.service`, whose start command is the long `podman run ...` line you would otherwise type. Two lines matter most for safety:

- `ConditionPathExists=%h/.config/openclaw/server.env`: until the push has delivered the secrets, systemd will not start the gateway.
- `Network=host` together with `bind: "loopback"` in `openclaw.json5`: the gateway listens on `127.0.0.1:18789`, the server's private loopback address. Nothing on the internet can reach it, and the Hetzner firewall would drop the port anyway.

**The tunnel.** `scripts/tunnel.sh` runs `ssh -N -L 127.0.0.1:18789:127.0.0.1:18789 admin@<server>`. SSH listens on port 18789 on *your laptop*, and carries whatever arrives there inside the encrypted SSH connection to port 18789 on the *server's* loopback. Your browser talks to `localhost`, the gateway sees a connection from its own machine, and the only open port remains SSH. Close the tunnel and the web UI is unreachable again.

**Why secrets are pushed, not baked in.** cloud-init's file is readable by any program on the server (through Hetzner's metadata service) and Terraform keeps a copy in its state file. Neither may ever hold a key. So the server is created empty, and the secrets arrive afterwards over SSH, straight into a file only `openclaw` can read (`chmod 600`). It also means you change a key by re-running the wizard and pushing, with no Rebuild.

## How the gateway reaches Podman (the spike)

OpenClaw runs tools (shell commands, file edits) in *sandboxes*: separate, network-less containers it starts on demand (next ticket). So the gateway must be able to start containers. Two shapes were possible: the gateway in a container, talking to the service user's Podman, or the gateway as a plain Node program under `openclaw`. The ticket said to try the container first.

**Outcome: the gateway runs in a container.** Tried on a live server on 2026-10-22 with OpenClaw 2026.10.6 and Debian 13's Podman 5.4.2:

- OpenClaw's official image has no Podman client, so `config/gateway.Containerfile` adds one (Debian 12's `podman`, version 4.3.1) on top of the pinned image. The push builds it on the server in about 15 seconds.
- The service user's Podman *socket* (a file Podman listens on, `/run/user/<uid>/podman/podman.sock`) is mounted into the gateway container, and `CONTAINER_HOST` points the client at it. From inside, `podman --remote ps` lists the server's containers, OpenClaw's own Podman check accepts the connection as rootless and local, and a test container with the sandbox settings (no network, read-only root, all capabilities dropped, `--init`, workspace mounted) started, read and wrote the workspace, and could not resolve a hostname.
- The agent's state is mounted at the same path inside as outside (`/home/openclaw/.openclaw`). Sandboxes are started by the server's Podman, which resolves mount paths on the server, so the gateway must use server paths ([OpenClaw docs](https://docs.openclaw.ai/gateway/sandboxing/podman-backend)).

What this does and does not buy: the socket lets the gateway do anything `openclaw` can do with Podman, so a compromised gateway is still exactly the `openclaw` user, no more, the same as a native gateway would be. The container adds a pinned, self-contained runtime (Node and OpenClaw come from OpenClaw's own image, no separate Node install to keep current) and makes an upgrade a swap of images. The cost is one version gap to watch: the Podman client in the image (4.3) is older than the server's (5.4). If a future sandbox feature trips over it, the fallback is the native shape.

## Run it

From the repo root, with your key loaded (`ssh-add secrets/id_ed25519`):

```bash
scripts/static-tests.sh                    # checks, no server needed
set -a; . secrets/laptop.env; set +a
terraform -chdir=terraform apply           # empty server, as in 02
scripts/push.sh                            # secrets + gateway (first run about 3 minutes, then seconds)
scripts/smoke-test.sh                      # every check, including the gateway's
scripts/tunnel.sh                          # leave running; open http://localhost:18789/
```

In the browser, paste `OPENCLAW_GATEWAY_TOKEN` from `secrets/server.env` when the web UI asks for the gateway token.

What the push does, in order: refuses to continue if `secrets/server.env` contains the Hetzner token (or any `HCLOUD_` variable); copies exactly five files and the server script over SSH into a private temporary folder; on the server, creates `openclaw`'s folders (owner-only), switches on its Podman socket, builds the gateway image if this version is not built yet, checks `openclaw.json5` with the pinned OpenClaw's own `openclaw config validate`, and only then moves it and `server.env` (`chmod 600`) into place, installs the unit with the version filled in, and restarts the gateway only if something changed. It waits until the gateway answers, then deletes images of other versions. The temporary copy is removed even if a step fails.

When the push changes the OpenClaw version, the restart has a fixed order, because the first command of a new version may migrate the state so the old version can no longer open it. Before anything stops, a pin older than the running version is refused. Then the gateway stops; the *old* version writes a backup of its own state with `openclaw backup create`, checks it with `openclaw backup verify`, and the push keeps the Slack plugin and the old config next to it in `~/.openclaw-backups/` (owner-only, last 3). Only then does the new version touch the state: it updates the Slack plugin, runs `openclaw doctor --fix --non-interactive` for its migrations, and starts. From the stop until the gateway answers, any failure triggers the rollback: the state as it failed is kept aside, the backup is restored, the old config and unit go back, and the old version starts. The old images are deleted only after the new gateway answers, so the old version is always there to go back to.

## Upgrade, reconfigure, or Rebuild?

| You want to | Do | Memory and workspace |
|---|---|---|
| Move to the latest OpenClaw | `scripts/bump-openclaw.sh`, commit, `scripts/push.sh` | kept |
| Go back to the previous version | `git revert` the bump commit, `scripts/push.sh --allow-downgrade` | as of the backup before the upgrade |
| Change OpenClaw's settings | edit `config/openclaw.json5`, commit, `scripts/push.sh` | kept |
| Change a key or token | re-run `scripts/wizard.sh`, `scripts/push.sh` | kept |
| Change the OS: packages, users, SSH (cloud-init) | edit the template, then Rebuild: `destroy`, `apply`, `push` | lost |

`bump-openclaw.sh` asks npm for OpenClaw's current stable release (the `latest` tag), checks that the matching image exists, writes it into `config/openclaw-version`, and runs the static tests. The pin is always an exact version, never a moving tag like `latest`: the version you tested is the version that runs, and each upgrade is one commit you can revert. Read the release notes it links before pushing; OpenClaw ships several stable releases a month, and some change config meaning. A new version migrates the state, so going *back* means going back to the state from before: `--allow-downgrade` restores the backup the push made before the upgrade, and whatever the agent remembered or wrote since is set aside in `~/.openclaw.newer-<time>`, not merged.

The config is read-only on the server (`OPENCLAW_CONFIG_READONLY=1`): the web UI and `openclaw config set` cannot change it, so the repo stays the one place where settings live.

## Looking around on the server

You rarely need this: the web UI goes through `scripts/tunnel.sh`, and changes go through the repo and `scripts/push.sh`. Log in when something seems off.

**1. Log in**, on your laptop, from the repo folder (both paths below are relative to it):

```bash
ssh -i secrets/id_ed25519 -o IdentitiesOnly=yes \
  admin@$(terraform -chdir=terraform output -raw ipv4_address)
```

`IdentitiesOnly` makes SSH offer only this key; without it, keys loaded in your SSH agent are tried first and the server may give up before reaching the right one ("Too many authentication failures"). On the first login SSH asks whether to trust the server's fingerprint: answer `yes`. After a Rebuild the server has a new fingerprint and SSH refuses with "REMOTE HOST IDENTIFICATION HAS CHANGED"; forget the old one with `ssh-keygen -R <address>` and log in again.

**2. Define a shortcut**, on the server, once per login (it is gone when you log out):

```bash
cd /; s() { sudo -u openclaw XDG_RUNTIME_DIR=/run/user/$(id -u openclaw) "$@"; }
```

The gateway, its container and its systemd service all belong to the `openclaw` user, so `systemctl`, `journalctl` and `podman` only see them when run as that user. `s <command>` does that. (The `cd /` is because `sudo` keeps your current folder, and `openclaw` may not enter `admin`'s home.)

**3. Look around:**

```bash
s systemctl --user status openclaw-gateway        # running? since when? (q to quit)
s journalctl --user -u openclaw-gateway -n 50     # its last 50 log lines
s journalctl --user -u openclaw-gateway -f        # follow the log live (Ctrl-C to stop)
s podman ps                                       # the gateway container, "Up ..."
s podman exec openclaw-gateway openclaw status    # OpenClaw's own view
s podman exec openclaw-gateway openclaw <command> # any other OpenClaw command
```

`exit` logs out. Look, don't change: the config on the server is read-only, and the next push replaces anything you edit by hand.

After logging in and defining s (steps 1 and 2), start a shell inside the container:

```bash
s podman exec -it openclaw-gateway bash
```

## When something goes wrong

- **The push stops with "contains the Hetzner token"**: the wizard's last stage should have caught this. Remove the line from `secrets/server.env` and push again. Nothing was copied.
- **"gateway did not become healthy"**: the push prints the last 40 log lines. A config error shows up earlier, at the validate step, naming the line and the allowed values, and leaves the running gateway and its files untouched.
- **Validate says `read failed at ... Shared-state read and cleanup failed`**: OpenClaw 2026.10 sometimes trips over a brand-new state database. The push validates against a scratch state in `~/.cache/openclaw-validate` and retries this one error a few times; if it still fails, push again.
- **After a reboot**: nothing to do. Lingering starts `openclaw`'s systemd, which starts the gateway; it answers again about a minute after boot.
- **Smoke test: unit not active, before any push**: expected. The gateway exists only after the first push.
- **`bind [127.0.0.1]:18789: Address already in use` from the tunnel**: another tunnel (or a local OpenClaw) already uses the port on your laptop. Close it, or change the first `18789` in `scripts/tunnel.sh`.
- **The web UI says "pairing required"**: it trusts each browser once. Run `s podman exec openclaw-gateway openclaw devices list` on the server, then `... openclaw devices approve <requestId>`.

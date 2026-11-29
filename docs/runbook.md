# Runbook

What to do, and check, on the live system. Creating, upgrading and taking down the server are in the [README](../README.md). Shortcut used below, from walkthrough 03: `s` runs a command on the server as the service user.

## Reading token usage

Two views, and they answer different questions. OpenClaw counts what it sent; OpenAI counts what it bills, and only OpenAI's number counts against the Token Budget.

**From OpenClaw** (estimates from its own session logs):

| Where | What it shows |
|---|---|
| `/openclaw /status` in Slack | This conversation: model, thinking level, tokens in context, estimated cost |
| `/openclaw /usage cost` in Slack | Estimated cost today, last 30 days, and this conversation |
| `/openclaw /usage tokens` in Slack | Adds a token line under every reply from now on; `/openclaw /usage off` removes it |
| Web UI → **Usage** (`scripts/tunnel.sh`) | Tokens and estimated cost per day, session and model, last 30 days by default |
| `s podman exec openclaw-gateway openclaw gateway usage-cost` | The same totals on the command line |

**Keeping a conversation small.** Every turn resends the conversation so far, so a long one costs more per message. `/openclaw /new` archives it and starts an empty one (`/openclaw /new sol` starts it on Sol), without a model call. `/openclaw /compact` keeps going with a summary in place of the history; writing the summary is one model call. Your Slack DM and the web UI's chat are the same conversation.

**Scheduled turns you did not ask for.** OpenClaw ships a Heartbeat, an agent turn every 30 minutes in your conversation. The config turns it off (`agents.defaults.heartbeat.every: "0m"`), and the smoke test checks that it stays off. One built-in job stays on: *Memory Dreaming Promotion*, one turn a day at 03:00 UTC, which moves often-recalled notes into the agent's `MEMORY.md`. `s podman exec openclaw-gateway openclaw automations list --all` shows every scheduled job, yours and OpenClaw's.

These are estimates: OpenClaw multiplies tokens by its price table. They miss calls made outside OpenClaw with the same key (there should be none) and can lag OpenAI's prices.

**From OpenAI** (what is billed): [platform.openai.com/usage](https://platform.openai.com/usage), filtered to the project the wizard created. It shows spend per day and per model, usually a few minutes to an hour behind. The month's total there is what the hard limit compares against.

## Memory search paused

If the agent says memory search is unavailable because its index does not match the configured model, the index was built under other memory settings (before the config chose keyword-only search, or by an older OpenClaw). `scripts/push.sh` rebuilds it whenever it restarts the gateway. By hand, the gateway has to be stopped first (since 2026.11.2 the memory CLI needs the state to itself): `s systemctl --user stop openclaw-gateway`, then the same `podman run ... openclaw memory status --index` that `scripts/server/install-gateway.sh` runs, then `s systemctl --user start openclaw-gateway`. With `memory.search.provider: "none"` the rebuild indexes keywords only and costs nothing. The smoke test fails while the mismatch remains.

## Known vulnerabilities: the CVE scan

Every morning at about 05:23 UTC a GitHub workflow scans the gateway and sandbox images pinned on `main` for known vulnerabilities (CVEs) rated HIGH or CRITICAL that already have a fix. How it works: [walkthrough 07](../walkthroughs/07-cve-scan.md). What reaches you:

| You get | It means | What to do |
|---|---|---|
| An issue labelled `cve-scan`, *Known vulnerabilities in OpenClaw &lt;version&gt;* | The pinned version has findings. The issue's *What to do* says which of the three cases below applies; it is edited daily and gets a comment only when the findings change | Read *What to do* |
| … and a pull request *Bump OpenClaw to &lt;version&gt; (fixes N known vulnerabilities)* | A newer release fixes N of them; the bump is made and the static tests ran on it | Ship it, below |
| … saying the latest release fixes none, or there is nothing newer | The fixes wait on OpenClaw | Nothing; the issue stays open and updates itself |
| … saying the bump script stopped | OpenClaw changed its sandbox recipe | Run `scripts/bump-openclaw.sh` locally, or hand the issue to Claude Code |
| The issue closes itself | The pinned version is clean | Make sure the server runs it (`scripts/push.sh`) |
| A Dependabot pull request for the workflows' actions | A pinned GitHub Action has a release at least a week old | Merge once the static tests pass |

**Shipping a bump pull request.** Read the release notes linked in it first, then from the laptop:

```bash
git fetch && git switch bot/openclaw-<version>
scripts/push.sh && scripts/smoke-test.sh     # then merge the pull request
```

**An upgrade is one-way for the state, so the push backs up first.** The first command of a new OpenClaw version that touches the server's state may migrate its databases to a schema the old version cannot open. On 2026-11-09 the move from 2026.10.6 to 2026.11.2 failed half-way like this, with no backup, and the way out was a Rebuild, which lost memory, workspace and Routines. Since [#38](https://github.com/o1iv3r/openclaw_on_hetzner/issues/38) a version-changing push has the old version back up its state before the new one opens it, and puts the old version back if anything fails (README, *Update OpenClaw*). Pushing an older pin over a newer one is refused; see *Restore a backup by hand* below.

**On demand.** `gh workflow run cve-scan.yml` runs the daily routine now; `scripts/ci/cve-scan.sh` scans the current pins on the laptop (needs Podman, about two minutes).

**Not covered.** The scan sees `main`, not the server: a merged bump protects nothing until it is pushed. The host's own packages are not scanned; unattended upgrades install Debian's security fixes daily. Debian packages inside the images are as old as the last bump unless you rebuild them: `scripts/push.sh --rebuild`, about monthly, rebuilds both images from scratch and restarts the gateway onto them. A released tag is also never followed blindly: the gateway image is built from the digest in `config/openclaw-image-digest`, and `scripts/bump-openclaw.sh` stops if a version's tag ever points at a different image.

## Host hardening on a server built before it

cloud-init runs only at a Rebuild, which loses memory, workspace and Routines. A server built before the SSH allow-list, the night-time reboots and the host firewall can take them by hand instead; `scripts/smoke-test.sh` checks all three afterwards.

```bash
ssh -i secrets/id_ed25519 admin@<server>
echo 'AllowUsers admin' | sudo tee -a /etc/ssh/sshd_config.d/00-hardening.conf
sudo sshd -t && sudo systemctl reload ssh       # keep this session open; log in again from a second terminal before closing it
printf 'Unattended-Upgrade::Automatic-Reboot "true";\nUnattended-Upgrade::Automatic-Reboot-Time "04:00";\n' |
  sudo tee /etc/apt/apt.conf.d/52unattended-upgrades-reboot
sudo apt-get install -y nftables
sudo nano /etc/nftables.conf                    # paste the rule set from terraform/cloud-init.yaml.tftpl
sudo nft -c -f /etc/nftables.conf && sudo systemctl enable --now nftables
```

To allow SSH only from your own addresses, put `ssh_source_ips = ["<your IPv4>/32", "<your IPv6 prefix>/64"]` in `terraform/terraform.tfvars` (git ignores it) and run `terraform apply`: only the firewall changes, the server stays. If your address changes, the Hetzner web console still gets you in.

## Routines after the agent split

Since #21 the Internal Agent (your DM) has no web tools and no automations tool; Routines live on the Web Agent, in your private web channel ([walkthrough 08](../walkthroughs/08-agent-split.md)). Routines made before the split sit on the Internal Agent and fail there, and the smoke test lists them. Recreate each one on the Web Agent and delete the old one:

```bash
s podman exec openclaw-gateway openclaw automations list --agent main    # yours, without OpenClaw's own (Memory Dreaming, Heartbeat)
```

Ask the Web Agent in the web channel for each Routine again ("every morning at 7, ..."), so it runs there and posts there. Then remove the old one: `s podman exec openclaw-gateway openclaw automations rm <id>`. Moving it with `automations edit <id> --agent web` would keep its delivery to your DM, so the Web Agent's output would land in the Internal Agent's conversation; recreating avoids that.

The same applies if the smoke test later finds a Routine of yours on the Internal Agent: nothing you do creates one, so it was moved there from a Web Agent turn (ADR 0003, *Routines*). Look at it before deleting it (`automations get <id>`), in particular its delivery: a webhook URL you don't know means a web page got the Web Agent to set it up.

## Restore a backup by hand

`scripts/push.sh` restores on its own when a version change fails, and `scripts/push.sh --allow-downgrade` goes back to the newest backup of the pinned (older) version. By hand, for when that is not enough:

Each backup is a folder `~openclaw/.openclaw-backups/<UTC time>-<version>`, named after the version that wrote the state, holding OpenClaw's archive (`*-openclaw-backup.tar.gz`), the Slack plugin it ran with (`plugins.tar.gz`, which OpenClaw's archive leaves out) and the config, secrets and unit of that day (`previous/`). Only the last 3 are kept. A failed push also leaves the state as it failed in `~openclaw/.openclaw.failed-<time>` (and a downgrade the newer state in `.openclaw.newer-<time>`); these are not cleaned up, delete them once you no longer need them.

Logged in as the admin user (walkthrough 03, *Looking around on the server*), with `s` as defined there and `B` the backup folder, `V` its version:

```bash
A=$(sudo sh -c "ls $B/*-openclaw-backup.tar.gz")    # admin cannot list openclaw's folders itself
s systemctl --user stop openclaw-gateway
sudo mv ~openclaw/.openclaw ~openclaw/.openclaw.replaced-$(date -u +%Y%m%dT%H%M%SZ)
t=$(s mktemp -d -p ~openclaw/.cache)
s podman run --rm --userns=keep-id:uid=1000,gid=1000 --user 1000:1000 --network none \
  -e HOME=/home/node -e OPENCLAW_STATE_DIR=$t/scratch -v $t:$t -v $B:$B:ro \
  localhost/openclaw-gateway:$V openclaw backup restore $A --target $t/out
sudo sh -c "mv $t/out/*/payload/posix/home/openclaw/.openclaw ~openclaw/.openclaw && rm -rf $t"
s tar -C ~openclaw/.openclaw -xzf $B/plugins.tar.gz
sudo install -o openclaw -g openclaw -m 600 $B/previous/openclaw.json ~openclaw/.openclaw/openclaw.json
sudo install -o openclaw -g openclaw -m 600 $B/previous/server.env ~openclaw/.config/openclaw/server.env
sudo install -o openclaw -g openclaw -m 644 $B/previous/openclaw-gateway.container ~openclaw/.config/containers/systemd/
echo $V | sudo tee ~openclaw/.config/openclaw/deployed-version
s systemctl --user daemon-reload && s systemctl --user start openclaw-gateway
```

The image `localhost/openclaw-gateway:$V` must exist; if a later push removed it, push the pin `V` with `--allow-downgrade` instead, which builds it. Then pin `V` in `config/openclaw-version` so the next push does not upgrade again, and run `scripts/smoke-test.sh`.

## Monthly check: OpenAI hard limit and 80 percent alert

The Token Budget is enforced by OpenAI, not by anything on the server, so it is checked by hand: after a Rebuild, after any change in the OpenAI dashboard, and once a month.

1. `grep OPENAI_ secrets/laptop.env` shows the values you entered in the wizard: `OPENAI_HARD_LIMIT_USD` (suggested 11) and `OPENAI_ALERT_USD` (80 percent of it, 8.80).
2. Open [platform.openai.com](https://platform.openai.com/settings/organization/projects), switch to the project `openclaw-hetzner` (project picker, top left) → **Project settings** → **Limits**.
3. Under **Spend**: **Enforce a hard limit** is on, and the limit equals `OPENAI_HARD_LIMIT_USD`. This is what makes requests fail with `429 project_spend_limit_exceeded` once the month's spend reaches it. A limit on the organization instead of the project does not count: it would also stop your other projects, and nothing records it.
4. The **alert** is saved and equals `OPENAI_ALERT_USD`. An alert only sends an e-mail; it does not stop anything.
5. The key sees only the three models the config uses: the two chat models and the transcription model. This lists them without printing the key:

   ```bash
   ( . secrets/server.env; printf 'Authorization: Bearer %s\n' "$OPENAI_API_KEY" ) |
     curl -fsS -H @- https://api.openai.com/v1/models | python3 -c 'import json,sys; print(sorted(m["id"] for m in json.load(sys.stdin)["data"]))'
   ```

   Expected: `['gpt-6-luna', 'gpt-6.1-sol', 'gpt-transcribe']`: `modelPolicy.allow` and `tools.media.models` in `config/openclaw.json5`. More models mean the key's or project's model restriction was widened; OpenClaw's allowlist still holds, but the second fence is gone.
6. Record the check in the table below with the date. If anything differs, fix it in the dashboard, or re-run the wizard's OpenAI stage so `laptop.env` matches what is set.

## Monthly check: fal credits and key

The Music Budget is the prepaid fal balance: fal has no spending limit on keys, so nothing else stops songs. Check it when you check OpenAI's.

1. On [fal.ai/dashboard/billing](https://fal.ai/dashboard/billing): auto top-up is off, and the balance is what you expect. Buy credits by hand only, at most USD 5 a month.
2. On [fal.ai/dashboard/keys](https://fal.ai/dashboard/keys): no keys you don't recognise.
3. On [fal.ai/dashboard/usage](https://fal.ai/dashboard/usage): the agent's calls are `google/lyria-3.5`, at about USD 0.10 each. Other models are your own use of the key; they share the balance.
4. Record the check in the table below.

## Manual checklist

Run after every Rebuild, and after a push that touched Slack or the model. Record the date and result.

| Check | How | Last done |
|---|---|---|
| OpenAI hard limit and 80 percent alert are on the project | Section above | 2026-10-25 |
| fal auto top-up is off | Section above | not yet |
| A Slack message from your phone gets a reply | Walkthrough 05, "Check it yourself", 1 | 2026-10-25 |
| Thinking level and model switch take effect | Walkthrough 05, 2 to 5 | 2026-10-25 |
| A model outside the allowlist is refused | Walkthrough 05, 6 | 2026-10-25 |
| An image sent in Slack is described | Walkthrough 05, 7 | 2026-10-27 |
| A voice clip sent in Slack is understood | Walkthrough 05, 8 | 2026-10-27 |
| A second Slack user gets no reply | Walkthrough 05, 9 | 2026-10-25 |
| A song asked for in Slack arrives as an mp3, after the agent asked about the style | Walkthrough 06, 1 to 3 | 2026-10-30 |
| A plain DM reaches the Internal Agent, which cannot read the web | Walkthrough 08, "Check it yourself", 1 and 2 | not yet |
| A message in the private web channel reaches the Web Agent, which can | Walkthrough 08, 3 and 4 | not yet |
| A Routine asked for in the web channel runs on schedule and posts its summary there | Walkthrough 08, 5 | not yet |
| Routines can be listed and cancelled in the web channel; a cancelled one stays quiet | Ask for the list, cancel one | 2026-10-25 |
| A pasted recipe yields a shopping list | Paste a recipe | 2026-10-25 |

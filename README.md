# OpenClaw on Hetzner

[![static tests](https://github.com/o1iv3r/openclaw_on_hetzner/actions/workflows/static-tests.yml/badge.svg)](https://github.com/o1iv3r/openclaw_on_hetzner/actions/workflows/static-tests.yml)

A personal, always-on AI agent ([OpenClaw](https://docs.openclaw.ai)) running on one small [Hetzner Cloud](https://docs.hetzner.com/cloud/) server, built entirely from code in this repo. Two goals:

1. **A sandboxed personal agent with a hard budget.** The agent starts with access to nothing of mine, runs its tools inside network-less Podman sandboxes, is reachable only through Slack and an SSH tunnel, and cannot spend more than EUR 10 a month on model tokens.
2. **Learning infrastructure as code.** The server is created with Terraform and configured with cloud-init. Every piece of infrastructure code ships with a plain-language walkthrough, written for someone with no prior infra experience.

The server is disposable: destroying it and recreating it from the code (a *Rebuild*) is a normal operation.

## Before you start

- **Accounts:** Hetzner Cloud, OpenAI (API billing) and a free Slack workspace. The wizard walks you through each.
- **On your laptop (Linux, macOS or WSL):** `bash`, `git`, `curl`, `ssh`, `python3`, [Terraform](https://developer.hashicorp.com/terraform/install) 1.17 or newer, `cloud-init` (for its schema check) and Podman or Docker (to run OpenClaw's config validator locally).
- **Costs:** about EUR 7 a month for the server, plus at most EUR 10 a month in model tokens and USD 5 for songs ([CONTEXT.md](CONTEXT.md)).

## How to

All commands run on your laptop, from the repo root.

| Command | When | What it changes |
|---|---|---|
| `scripts/push.sh` | after any change to `config/`, `secrets/server.env` or the pin | the server: copies config and secrets, builds images, restarts the gateway if anything changed; on a version change backs up first and rolls back on failure |
| `scripts/push.sh --dry-run` | before a push you are unsure about | nothing: prints the plan (versions, backup, images, restart) and stops |
| `scripts/smoke-test.sh` | after every push | nothing: checks the live server |
| `scripts/tunnel.sh` | to open the web UI | nothing: forwards port 18789 while it runs |
| `scripts/bump-openclaw.sh` | to move to a newer OpenClaw by hand (the daily CVE scan often does it for you) | the pin, image digest and sandbox base in `config/`, then runs the static tests |
| `scripts/static-tests.sh` | before every commit (GitHub runs them too) | nothing |
| `scripts/push.sh --rebuild` | now and then, or when the CVE scan flags Debian packages | the same as a push, with both images rebuilt from scratch |
| `scripts/push.sh --allow-downgrade` | only to go back to an older pin | the server's state, restored from that version's backup |
| `scripts/wizard.sh` | once, and when a key changes | `secrets/` on this laptop |

Every script prints its usage with `--help`. Each push prints its plan, then numbered steps, then what to run next. `scripts/ci/` holds what the GitHub workflows run; `scripts/server/` is the half of the push that runs on the server.

**Once: accounts and secrets.** Creates the Hetzner, OpenAI, fal and Slack credentials and writes them to `secrets/` ([walkthrough 01](walkthroughs/01-accounts-and-secrets.md)).

```bash
scripts/wizard.sh
```

**Create the server and start the agent.**

```bash
scripts/static-tests.sh                   # checks everything locally; creates nothing
set -a; . secrets/laptop.env; set +a      # Hetzner token into this shell
terraform -chdir=terraform init           # first time only
terraform -chdir=terraform apply          # creates the server; type "yes"
ssh-add secrets/id_ed25519                # once per login session, if your key has a passphrase
scripts/push.sh                           # secrets, config and OpenClaw onto the server
scripts/smoke-test.sh                     # checks the live server; must end with "all checks passed"
```

Then write to the OpenClaw app in Slack. Your DM reaches the Internal Agent, which holds memory and your files and never reads the web. For the web (search, pages, Routines), create one private channel, `/invite @OpenClaw`, and write there: that reaches the Web Agent, which holds nothing private. Neither agent can reach the other; copy things across yourself ([walkthrough 08](walkthroughs/08-agent-split.md)).

**Change the config or a secret.** Edit `config/openclaw.json5`, or re-run a wizard stage, then:

```bash
scripts/static-tests.sh && scripts/push.sh
```

**Update OpenClaw.**

```bash
git switch -c bump-openclaw
scripts/bump-openclaw.sh                  # moves the pin to the latest stable release, runs the static tests
git commit -am "OpenClaw <version>" && git push -u origin bump-openclaw   # then open a pull request
scripts/push.sh --dry-run                 # optional: the plan (versions, backup, restart), nothing changes
scripts/push.sh                           # backs up, rebuilds and restarts; memory and workspace stay
scripts/smoke-test.sh
```

Merge the pull request once the smoke test passes.

A push that changes the version backs up first: it stops the gateway, has the *old* version write and verify a backup of its own state (config, credentials, sessions, memory, workspace and the Slack plugin) into `~openclaw/.openclaw-backups/` on the server, owner-only, last 3 kept, and only then lets the new version open the state. If anything fails after the stop, the push restores that backup, starts the old version again and exits with an error naming the backup and the failed state it kept (`~openclaw/.openclaw.failed-<time>`). A push with an older pin than the server runs stops before touching anything; `scripts/push.sh --allow-downgrade` instead restores the newest backup that older version made. Pushes without a version change make no backup. The backups live on the server only: a Rebuild loses them along with everything else that is not in the repo or `secrets/`. Restoring by hand: [runbook](docs/runbook.md#restore-a-backup-by-hand).

**Known vulnerabilities.** A daily scan opens an issue labelled `cve-scan` when the pinned images have fixable HIGH or CRITICAL CVEs, and a `bot/openclaw-<version>` branch with the bump when a newer release fixes some. Ship it as above, starting with `git switch bot/openclaw-<version>`. `scripts/ci/cve-scan.sh` runs the same scan locally. What to do with each kind of report: [runbook, *Known vulnerabilities*](docs/runbook.md#known-vulnerabilities-the-cve-scan); how the scan works: [walkthrough 07](walkthroughs/07-cve-scan.md).

**Changing the repo.** `main` takes changes only through a pull request, and only once the static tests pass on GitHub ([`.github/rulesets/protect-main.json`](.github/rulesets/protect-main.json)). Pushes to other branches run nothing; the tests start when the pull request is opened and rerun on each push to it.

**Open the web UI.** `scripts/tunnel.sh`, leave it running, open http://localhost:18789/ ([walkthrough 03](walkthroughs/03-gateway-podman.md)).

**Check usage and the spend limit.** See the [runbook](docs/runbook.md).

**Take the server down.** This deletes the server, the agent's memory and its workspace. Nothing is billed afterwards.

```bash
set -a; . secrets/laptop.env; set +a
terraform -chdir=terraform destroy        # type "yes"
```

A Rebuild is `destroy` followed by the "create" steps above.

The GitHub workflows never connect to the server, so they keep working after a `destroy` and cost nothing. The daily CVE scan still runs, though, and opens issues and bump branches for a server that no longer exists. If you are not rebuilding soon, switch the workflows off, and turn them back on when you rebuild:

```bash
gh workflow disable "cve scan"            # later: gh workflow enable "cve scan"
gh workflow disable "static tests"        # later: gh workflow enable "static tests"
```

You can also do this on GitHub: open the Actions tab, pick the workflow, and choose **Disable workflow** from the "…" menu. The static tests run only on pull requests and pushes to `main`, so leaving them on costs nothing while the repo is idle. While they are off, no pull request can merge into `main`, because the ruleset waits for them to pass. GitHub also switches off scheduled workflows by itself after 60 days without activity in the repo.

## Where to read

| What | Where |
|---|---|
| Vocabulary (Token Budget, Scope, Routine, Rebuild, ...) and costs | [CONTEXT.md](CONTEXT.md) |
| Architecture: what runs where, security boundaries, flows | [docs/architecture.md](docs/architecture.md) |
| Decisions and why | [docs/adr/](docs/adr/) |
| Operating the live system | [docs/runbook.md](docs/runbook.md) |
| Spec and tickets | [Issue #2](https://github.com/o1iv3r/openclaw_on_hetzner/issues/2) |
| Research notes and external references | [docs/research/](docs/research/README.md) |
| Plain-language walkthroughs, one per ticket | [walkthroughs/](walkthroughs/) |

## License

[Apache 2.0](LICENSE).

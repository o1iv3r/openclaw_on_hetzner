# OpenClaw on Hetzner

A personal, always-on AI agent ([OpenClaw](https://docs.openclaw.ai)) running on one small [Hetzner Cloud](https://docs.hetzner.com/cloud/) server, built entirely from code in this repo. Two goals:

1. **A sandboxed personal agent with a hard budget.** The agent starts with access to nothing of mine, runs its tools inside network-less Podman sandboxes, is reachable only through Slack and an SSH tunnel, and cannot spend more than EUR 10 a month on model tokens.
2. **Learning infrastructure as code.** The server is created with Terraform and configured with cloud-init. Every piece of infrastructure code ships with a plain-language walkthrough, written for someone with no prior infra experience.

The server is disposable: destroying it and recreating it from the code (a *Rebuild*) is a normal operation.

## Status

In progress. Done: the accounts-and-secrets wizard (#3, run `scripts/wizard.sh`) and Terraform creating a locked-down empty server (#4, see [walkthrough 02](walkthroughs/02-terraform-server.md)), the gateway under rootless Podman with push, upgrade and tunnel (#5, see [walkthrough 03](walkthroughs/03-gateway-podman.md)), and sandboxed tool execution with a locked tool policy (#6, see [walkthrough 04](walkthroughs/04-sandbox-and-tool-policy.md)). Next: Slack and the model (#7). The [spec issue](https://github.com/o1iv3r/openclaw_on_hetzner/issues/2) lists every ticket in order.

## Where to read

| What | Where |
|---|---|
| Vocabulary (Token Budget, Scope, Routine, Rebuild, ...) | [CONTEXT.md](CONTEXT.md) |
| Architecture: what runs where, security boundaries, flows | [docs/architecture.md](docs/architecture.md) |
| Decisions and why | [docs/adr/](docs/adr/) |
| Spec and tickets | [Issue #2](https://github.com/o1iv3r/openclaw_on_hetzner/issues/2) |
| Research notes with cited sources | [docs/research/](docs/research/) |
| Plain-language walkthroughs, one per ticket | [walkthroughs/](walkthroughs/) |

## Research notes

- [OpenClaw sandboxing and scoping](docs/research/openclaw-sandboxing-and-scoping.md): architecture, sandbox and tool-policy config, deployment guidance.
- [Hetzner Terraform provider](docs/research/hetzner-terraform-provider.md): resources, prices, cloud-init, firewall semantics, state.
- [Signal channel and OpenAI budget](docs/research/signal-channel-and-openai-budget.md): why Slack came first, OpenAI hard spend limits.
- [OpenAI model ids and reasoning control](docs/research/openai-model-ids-and-reasoning-control.md): the gpt-5.6 family (the spec now uses gpt-6-luna; see the note's update) and OpenClaw's chat commands.
- [STACKIT model serving](docs/research/stackit-model-serving.md): Qwen3.8 27B on an EU OpenAI-compatible endpoint, and why the Token Budget goes soft there.
- [EU model providers with spend caps](docs/research/eu-model-providers-with-spend-caps.md): twelve EU providers ranked by hosting, API, price and whether a spend cap really blocks requests.
- [OpenClaw observability](docs/research/openclaw-observability.md): content-free token and activity metrics via the Prometheus plugin; why traces and log export stay off.

## External references

- [OpenClaw docs](https://docs.openclaw.ai) and [source](https://github.com/openclaw/openclaw)
- [Hetzner Cloud Terraform provider](https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs)
- [Terraform docs](https://developer.hashicorp.com/terraform/docs)
- [cloud-init docs](https://cloudinit.readthedocs.io/)
- [Podman rootless guide](https://github.com/containers/podman/blob/main/docs/tutorials/rootless_tutorial.md)
- [OpenAI usage limits](https://platform.openai.com/settings/organization/limits)

## Expected cost

About EUR 7 per month for the server including VAT, plus up to EUR 10 per month in model tokens, hard-capped on the OpenAI side. Zero while the server is destroyed.

# Research notes

Each note cites its primary sources. Read the matching note before touching an area.

- [OpenClaw sandboxing and scoping](openclaw-sandboxing-and-scoping.md): architecture, sandbox and tool-policy config, deployment guidance.
- [OpenClaw Slack channel](openclaw-slack-channel.md): Socket Mode, DM allowlist, the `/openclaw` slash command, the config keys used.
- [Hetzner Terraform provider](hetzner-terraform-provider.md): resources, prices, cloud-init, firewall semantics, state.
- [Signal channel and OpenAI budget](signal-channel-and-openai-budget.md): why Slack came first, OpenAI hard spend limits.
- [OpenAI model ids and reasoning control](openai-model-ids-and-reasoning-control.md): gpt-6-luna and gpt-6.1-sol, the model allowlist, runtime pinning, thinking levels and chat commands.
- [STACKIT model serving](stackit-model-serving.md): Qwen3.8 27B on an EU OpenAI-compatible endpoint, and why the Token Budget goes soft there.
- [EU model providers with spend caps](eu-model-providers-with-spend-caps.md): twelve EU providers ranked by hosting, API, price and whether a spend cap really blocks requests.
- [Music generation providers](music-generation-providers.md): OpenRouter vs fal for full songs, price, arena quality, hosting, spend caps; chosen: Lyria 3.5 on fal.
- [OpenClaw observability](openclaw-observability.md): content-free token and activity metrics via the Prometheus plugin; why traces and log export stay off.

## External references

- [OpenClaw docs](https://docs.openclaw.ai) and [source](https://github.com/openclaw/openclaw)
- [Hetzner Cloud Terraform provider](https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs)
- [Terraform docs](https://developer.hashicorp.com/terraform/docs)
- [cloud-init docs](https://cloudinit.readthedocs.io/)
- [Podman rootless guide](https://github.com/containers/podman/blob/main/docs/tutorials/rootless_tutorial.md)
- [OpenAI usage limits](https://platform.openai.com/settings/organization/limits)

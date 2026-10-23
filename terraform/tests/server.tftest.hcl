# Static test: plans against a mocked provider, so it needs no token, no
# network after `terraform init`, and creates nothing. Run with `terraform test`.

mock_provider "hcloud" {}

variables {
  ssh_public_key_path = "tests/fixtures/id_ed25519.pub"
}

run "agreed_shape" {
  command = plan

  # terraform test cannot list a plan's resources, so this reads the .tf
  # files instead: every resource block, by type and name.
  assert {
    condition = sort([
      for m in regexall("(?m)^resource\\s+\"([a-z0-9_]+)\"\\s+\"([a-z0-9_]+)\"",
      join("\n", [for f in fileset(path.module, "*.tf") : file("${path.module}/${f}")])) : "${m[0]}.${m[1]}"
      ]) == tolist([
      "hcloud_firewall.ssh_only",
      "hcloud_server.openclaw",
      "hcloud_ssh_key.operator",
    ])
    error_message = "Exactly one SSH key, one firewall and one server; no other resources."
  }

  assert {
    condition     = length(regexall("(?m)^(module|data)\\s", join("\n", [for f in fileset(path.module, "*.tf") : file("${path.module}/${f}")]))) == 0
    error_message = "No modules or data sources: they could hide extra resources."
  }

  assert {
    condition     = hcloud_server.openclaw.server_type == "cx23"
    error_message = "Server type must be cx23."
  }

  assert {
    condition     = hcloud_server.openclaw.image == "debian-13"
    error_message = "Image must be debian-13."
  }

  assert {
    condition     = contains(["fsn1", "nbg1"], hcloud_server.openclaw.location)
    error_message = "Location must be in Germany (fsn1 or nbg1)."
  }

  assert {
    condition = (
      one(hcloud_server.openclaw.public_net).ipv4_enabled &&
      one(hcloud_server.openclaw.public_net).ipv6_enabled
    )
    error_message = "Server must have both IPv4 and IPv6."
  }

  assert {
    condition     = length(hcloud_server.openclaw.firewall_ids) == 1
    error_message = "The firewall must be attached in the server resource, so it is on before first boot."
  }

  assert {
    condition     = length(hcloud_server.openclaw.ssh_keys) == 1
    error_message = "The server gets exactly the operator's SSH key."
  }

  assert {
    condition     = length(hcloud_firewall.ssh_only.rule) == 1
    error_message = "The firewall has exactly one rule. Any outbound rule would turn outbound into deny-by-default."
  }

  assert {
    condition = alltrue([
      for r in hcloud_firewall.ssh_only.rule :
      r.direction == "in" && r.protocol == "tcp" && r.port == "22" &&
      toset(r.source_ips) == toset(["0.0.0.0/0", "::/0"])
    ])
    error_message = "The one rule is inbound TCP 22 from all IPv4 and IPv6 sources."
  }

  assert {
    condition     = length(local.user_data) < 32768
    error_message = "Hetzner limits user data to 32 KiB."
  }

  assert {
    condition     = startswith(local.user_data, "#cloud-config\n")
    error_message = "User data must start with #cloud-config or cloud-init ignores it."
  }

  assert {
    condition     = length(regexall("(?m)^  - podman$", local.user_data)) == 1 && length(regexall("(?m)^\\s*-\\s*(docker|podman-docker|containerd)", local.user_data)) == 0
    error_message = "cloud-init installs Podman and never Docker (ADR 0001)."
  }

  assert {
    condition     = strcontains(local.user_data, "loginctl enable-linger openclaw")
    error_message = "The service user needs lingering so the gateway runs without a login."
  }

  assert {
    condition     = length(regexall("(?i)openclaw/openclaw|npm install|OPENAI_API_KEY|SLACK_|OPENCLAW_GATEWAY_TOKEN", local.user_data)) == 0
    error_message = "cloud-init neither installs OpenClaw nor carries a secret: the push does both."
  }
}

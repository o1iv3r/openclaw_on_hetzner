# Exactly three resources (ADR 0002). Everything inside the server is
# cloud-init's job; tests/server.tftest.hcl fails if a fourth appears.

locals {
  name           = "openclaw"
  ssh_public_key = trimspace(file(startswith(var.ssh_public_key_path, "/") ? var.ssh_public_key_path : "${path.module}/${var.ssh_public_key_path}"))

  user_data = templatefile("${path.module}/cloud-init.yaml.tftpl", {
    admin_user     = var.admin_user
    ssh_public_key = local.ssh_public_key
    service_user   = var.service_user
  })
}

resource "hcloud_ssh_key" "operator" {
  name       = local.name
  public_key = local.ssh_public_key
}

resource "hcloud_firewall" "ssh_only" {
  name = local.name

  # The only way in. No "out" rules, so all outbound traffic is allowed.
  rule {
    description = "SSH"
    direction   = "in"
    protocol    = "tcp"
    port        = "22"
    source_ips  = ["0.0.0.0/0", "::/0"]
  }
}

resource "hcloud_server" "openclaw" {
  name        = local.name
  server_type = "cx23"
  image       = "debian-13"
  location    = "fsn1"

  ssh_keys     = [hcloud_ssh_key.operator.id]
  firewall_ids = [hcloud_firewall.ssh_only.id] # attached before first boot
  user_data    = local.user_data

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }
}

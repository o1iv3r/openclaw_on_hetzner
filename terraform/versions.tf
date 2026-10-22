terraform {
  # Exact versions: an upgrade is a deliberate commit, like the OpenClaw tag.
  required_version = "1.16.7"

  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "1.70.0"
    }
  }
}

# No token here: the provider reads HCLOUD_TOKEN from the environment.
provider "hcloud" {}

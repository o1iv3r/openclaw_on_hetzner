terraform {
  # Any Terraform 1.x from 1.17 on: the CLI keeps 1.x compatible, so upgrading
  # it needs no commit. The provider is exact, because it decides what gets
  # created; .terraform.lock.hcl holds its checksums.
  required_version = "~> 1.17"

  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "1.70.0"
    }
  }
}

# No token here: the provider reads HCLOUD_TOKEN from the environment.
provider "hcloud" {}

# Hetzner Cloud Terraform provider: minimal always-on Docker host (~EUR 10/month)

Research date: 2026-09-10. All sources accessed that day unless noted. Primary sources only; blog posts were not used.

## Summary

- Provider `hetznercloud/hcloud`, latest v1.68.0 (2026-07-28). Token via `HCLOUD_TOKEN` env var or `token` argument. Works with Terraform >= 1.0 (plugin protocol 6); tested against Terraform 1.14/1.15 and OpenTofu 1.10-1.12, so OpenTofu is a drop-in here [1][2][3][4][15].
- Four resources are enough: `hcloud_ssh_key`, `hcloud_firewall`, `hcloud_server` (with `user_data` cloud-init, `firewall_ids`, `public_net`), optionally `hcloud_primary_ip`/`hcloud_volume` [5][6][7][8][9][10].
- Cheapest EU types since the 15 June 2026 price adjustment (excl. VAT, excl. IPv4): CX23 2 vCPU/4 GB/40 GB at EUR 5.49/mo (0.0088/h); CAX11 (Arm) same specs at EUR 5.99/mo; CX33 4 vCPU/8 GB/80 GB at EUR 8.49/mo. Primary IPv4 adds EUR 0.50/mo; IPv6 is free; 20 TB traffic included. CX23 + IPv4 = ~EUR 5.99/mo, CX33 + IPv4 = ~EUR 8.99/mo, both inside budget [11][12][13][14].
- Hetzner firewalls: no inbound rules = all inbound dropped; no outbound rules = all outbound allowed; stateful; rules take IPv4 and IPv6 CIDRs; private networks are not filtered [7][16][17][18].
- Hetzner has budget *alerts* (email) but no spending limit or hard cost cap; servers are billed while powered off, and Primary IPs are billed even when unassigned [19].

## 1. Provider basics

- Registry ID / source: `hetznercloud/hcloud` [1]. Latest release: v1.68.0, 2026-07-28 (previous: v1.67.0 2026-07-24, v1.66.1 2026-07-15) [2].
- Required-provider block from the provider docs [1]:

```hcl
terraform {
  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.45"   # docs example; pin "~> 1.68" for a new project
    }
  }
}

provider "hcloud" {
  token = var.hcloud_token
}
```

- Token: `token` "is the Hetzner Cloud API Token, can also be specified with the `HCLOUD_TOKEN` environment variable" [1]. Other provider args: `endpoint`, `endpoint_hetzner`, `poll_interval` (default 500ms), `poll_function` (`constant`|`exponential`) [1].
- Minimum Terraform: the provider docs state no minimum [1]. The README says tests "run with Terraform or OpenTofu releases that are supported upstream" and the provider speaks plugin protocol 6 [3]; HashiCorp: "Protocol version 6 is compatible with Terraform CLI version 1.0 and later" [15]. CHANGELOG: v1.64.0 dropped Terraform 1.13 and OpenTofu 1.9, added Terraform 1.15 and OpenTofu 1.12; earlier entries added Terraform 1.14, OpenTofu 1.10/1.11 [4]. Practical floor: Terraform >= 1.14 or OpenTofu >= 1.10.
- Breaking change to know: v1.67.0 removed the deprecated `datacenter` attribute from `hcloud_server` and `hcloud_primary_ip`; use `location` [2][4].
- OpenTofu: "OpenTofu works with the current Terraform providers, but it uses a separate registry" (search.opentofu.org) [20]; the same `source = "hetznercloud/hcloud"` string resolves there. OpenTofu's `s3` backend exposes the same `endpoints`, `skip_*`, `use_path_style`, `use_lockfile` arguments [21]. Drop-in for this use case.

## 2. Resources and key arguments

`hcloud_ssh_key` [5]: `name` (required), `public_key` (required; `file("~/.ssh/id_ed25519.pub")`), `labels`. Exports `id`, `fingerprint`.

`hcloud_server` [6]: `name` (required, RFC 1123), `server_type` (required, e.g. `cx23`), `image` (required, e.g. `debian-12`, `ubuntu-24.04`), `location` (e.g. `fsn1`, `nbg1`, `hel1`), `user_data` ("Cloud-Init user data; limited to 32KiB"), `ssh_keys` (list of IDs/names; "cannot be updated after creation"), `firewall_ids`, `public_net { ipv4_enabled, ipv4, ipv6_enabled, ipv6 }`, `backups`, `labels`, `delete_protection`/`rebuild_protection` (must match), `shutdown_before_deletion`, `keep_disk`, `network {}`. Without a `public_net` block "the system automatically generates and assigns both IPv4 and IPv6 addresses". Exports `ipv4_address`, `ipv6_address`, `ipv6_network`, `status`, `primary_disk_size`.

`hcloud_firewall` [7]: `name`, `labels`, repeated `rule { direction (in|out), protocol (tcp|udp|icmp|gre|esp), port ("22", "80-85", "any"), source_ips (for in), destination_ips (for out), description }`, optional `apply_to { server | label_selector }`.

Attachment options: (a) `firewall_ids` on `hcloud_server`; (b) `apply_to` on the firewall; (c) `hcloud_firewall_attachment { firewall_id, server_ids | label_selectors }` -- "Only one `hcloud_firewall_attachment` per Firewall is allowed", and the docs note `firewall_ids` on the server "ensures attachment before first boot while the attachment resource does not" [8]. For a single server use `firewall_ids`.

`hcloud_primary_ip` [9]: `name`, `type` (`ipv4`|`ipv6`), `location`, `assignee_type`, `assignee_id`, `auto_delete`, `delete_protection`. Link with `public_net { ipv4 = hcloud_primary_ip.main.id }`. Only needed if the IP must survive server re-creation; otherwise let the server auto-create IPs.

`hcloud_volume` [10]: `name`, `size` (GB), exactly one of `server_id` or `location`, `automount` (needs `server_id`), `format` (`ext4`|`xfs`). Exports `linux_device`. Optional for this workload; the 40 GB root disk is usually enough.

Minimal assembled example (argument names and values taken from [1][5][6][7]):

```hcl
variable "hcloud_token"   { type = string, sensitive = true }
variable "ssh_public_key" { type = string }          # e.g. file("~/.ssh/id_ed25519.pub")
variable "admin_cidr"     { type = string }          # e.g. "203.0.113.4/32"

resource "hcloud_ssh_key" "admin" {
  name       = "admin"
  public_key = var.ssh_public_key
}

resource "hcloud_firewall" "web" {
  name = "docker-host"
  rule {                       # SSH only from one address
    direction  = "in"
    protocol   = "tcp"
    port       = "22"
    source_ips = [var.admin_cidr]
  }
  rule {                       # optional: public HTTPS from anywhere (v4 + v6)
    direction  = "in"
    protocol   = "tcp"
    port       = "443"
    source_ips = ["0.0.0.0/0", "::/0"]
  }
  # no "out" rules => all outbound allowed (Hetzner default) [16][17]
}

resource "hcloud_server" "docker" {
  name         = "docker-host"
  server_type  = "cx23"          # or "cax11" (Arm, EU only)
  image        = "debian-12"
  location     = "fsn1"
  ssh_keys     = [hcloud_ssh_key.admin.id]
  firewall_ids = [hcloud_firewall.web.id]
  user_data    = templatefile("${path.module}/cloud-init.yaml", { ssh_key = var.ssh_public_key })
  public_net {
    ipv4_enabled = true          # EUR 0.50/mo; set false for IPv6-only
    ipv6_enabled = true
  }
}

output "ipv4" { value = hcloud_server.docker.ipv4_address }
```

## 3. Cheapest server types and prices (September 2026)

Prices from the Hetzner Docs price-adjustment notice, effective "15 June 2026; 8 AM CEST", table "Germany (FSN/NBG) / Finland (HEL)", "All prices are excluding VAT", "Monthly price excl. IPv4" [11]. Specs and included traffic from the Cost-Optimized product page [12].

| Type | Arch | vCPU | RAM | NVMe | Traffic | EUR/h | EUR/mo (excl. IPv4) | + IPv4 |
|---|---|---|---|---|---|---|---|---|
| CX23 | x86 shared | 2 | 4 GB | 40 GB | 20 TB | 0.0088 | 5.49 | 5.99 |
| CAX11 | Arm shared | 2 | 4 GB | 40 GB | 20 TB | 0.0096 | 5.99 | 6.49 |
| CX33 | x86 shared | 4 | 8 GB | 80 GB | 20 TB | 0.0136 | 8.49 | 8.99 |
| CAX21 | Arm shared | 4 | 8 GB | 80 GB | 20 TB | 0.0168 | 10.49 | 10.99 |

- IPv4: Primary IPv4 "EUR 0.50/month ... (excluding VAT)", "IPv6: Free"; a server "does not have a public network interface unless at least one Primary IP is assigned" [13]. Primary IPs and servers are billed separately; unassigned Primary IPs are still billed [19].
- Billing: "Servers have both a monthly price cap and a price per hour. Your server's bill will never exceed its monthly price cap"; hourly usage is rounded up; servers are billed while powered off [19]. Outgoing traffic only is billed, in 100 MB blocks; the EUR/TB overage rate could not be read from an official page (UNVERIFIED, see below) [19][12].
- Availability: Arm ("Cloud Shared AMPERE", CAX) and "Cloud Shared INTEL/AMD" are offered only in Falkenstein, Nuremberg, Helsinki; "Cloud Shared AMD" (CPX) in all six locations; "Cloud instances may occasionally be unavailable for ordering" [14]. Older cx22/cx32 and cpx11/cpx21 types were withdrawn from ordering on 2026-01-01; cx23/cx33/cpx22 etc. replaced them [22]. Since v1.53.0 the provider evaluates server-type deprecation per location and v1.68.0 warns on deprecated types [4].
- Budget verdict: CX23 (EUR ~5.99 incl. IPv4) or CX33 (EUR ~8.99) fit EUR 10/month with headroom; CAX21 does not.

## 4. cloud-init on Hetzner

- Hetzner FAQ: "you can inject cloud-init user data ... In order for cloud-init to work, you must use the system images we provide as they include a special cloud-init datasource" [23]. All standard Hetzner Linux images therefore work; images with cloud-init >= 25.3 (Ubuntu 22.04/24.04/26.04, Fedora 44) additionally auto-configure private networks [22]. Debian 11 is withdrawn after 2026-11-30 [22].
- Passed as the `user_data` argument (string); "this field is limited to 32KiB" [6][24]. Since 2026-01-16 `user_data` can also be overridden on rebuild [22]. Note `ssh_keys` on the server injects keys for root; the cloud-init below adds a separate non-root user.
- cloud-init module semantics [25][26]: `users[].name/groups/sudo/shell/ssh_authorized_keys/lock_passwd`; `disable_root` ("Set false to allow root login via SSH"; cloud-init disables root SSH login by default); `ssh_pwauth: false`; `package_update`/`package_upgrade`/`packages`; `runcmd` "will be run only on first boot". Docker install steps follow Docker's official Debian instructions (keyring at `https://download.docker.com/linux/debian/gpg`, deb822 `docker.sources`, packages `docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin`) [27].

```yaml
#cloud-config
users:
  - name: deploy
    groups: [sudo, docker]
    sudo: "ALL=(ALL) NOPASSWD:ALL"
    shell: /bin/bash
    lock_passwd: true
    ssh_authorized_keys:
      - ${ssh_key}
disable_root: true
ssh_pwauth: false
package_update: true
package_upgrade: true
packages: [ca-certificates, curl]
runcmd:
  - install -m 0755 -d /etc/apt/keyrings
  - curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  - chmod a+r /etc/apt/keyrings/docker.asc
  - |
    printf 'Types: deb\nURIs: https://download.docker.com/linux/debian\nSuites: %s\nComponents: stable\nArchitectures: %s\nSigned-By: /etc/apt/keyrings/docker.asc\n' \
      "$(. /etc/os-release && echo "$VERSION_CODENAME")" "$(dpkg --print-architecture)" > /etc/apt/sources.list.d/docker.sources
  - apt-get update
  - apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  - systemctl enable --now docker
```

Group `docker` is created by the package; cloud-init creates users before `runcmd`, so if the group does not exist yet add `- usermod -aG docker deploy` as the last `runcmd` line. Because `${ssh_key}` is a `templatefile` placeholder, escape any literal `${` in the file as `$${`.

## 5. Firewall semantics

- "If you do not set any rule, all inbound traffic will automatically be blocked and all outbound traffic will automatically be permitted" [16]. Inbound: "If no IP address is added, all connections will be dropped." Outbound: "If no IP address is added, this restriction will not be active and all outbound traffic will be allowed" [18]. Once any outbound rule exists, outbound becomes implicit deny [17].
- Stateful: firewalls "track individual network connections and their states"; replies to outbound connections need no inbound rule [17].
- Only TCP, UDP, ICMP, ESP, GRE are filtered; everything else is dropped. Limits: 5 firewalls per server, 50 per project, 500 effective rules per firewall [16][17].
- SSH from one CIDR only: single `in`/`tcp`/`22` rule with `source_ips = ["203.0.113.4/32"]` [7]. Nothing else inbound is needed for a deny-by-default posture.
- IPv6: the official provider example uses `"::/0"` alongside `"0.0.0.0/0"` in `source_ips` [7], and the FAQ's only IPv6 caveat is "GRE protocol has only IPv4 support. GRE traffic over IPv6 will be dropped" [17] -- i.e. rules apply to both families; add both CIDRs when a port should be public.
- Private networks are not filtered: "Not yet, because we consider the private networks to be 'secure'" [17]. Firewalls are available in all locations [14].

## 6. Terraform state

- "Terraform uses a backend called `local` by default. The `local` backend type stores state as a local file on disk" [28]. Remote state exists mainly for teams: with a local file "each user must make sure they always have the latest state data ... and make sure that nobody else runs Terraform at the same time" [29]. For a solo learner, local `terraform.tfstate` is acceptable if it is never committed: "Treat your state file as sensitive data by excluding it from Git workflows" [30]; with local state Terraform "stores the state as plain text, including variable values, even if you have flagged them as `sensitive`" [31].
- Hetzner Object Storage is "S3-compatible", endpoints `fsn1|nbg1|hel1.your-objectstorage.com`, credentials created in Console [32]. HashiCorp: "Support for S3 Compatible storage providers is offered as 'best effort'" [33]. The Hetzner-published community tutorial (author Aleksandre Ghvineria, 2026-01-20) uses [34]:

```hcl
terraform {
  backend "s3" {
    bucket                      = "YOUR_BUCKET_NAME"
    key                         = "docker-host/terraform.tfstate"
    region                      = "eu-central"            # required but unused
    endpoints                   = { s3 = "https://nbg1.your-objectstorage.com" }
    skip_credentials_validation = true   # no STS
    skip_region_validation      = true   # region name is not an AWS region
    skip_requesting_account_id  = true   # no IAM/STS
    skip_metadata_api_check     = true   # no EC2 metadata
    use_path_style              = true
    # skip_s3_checksum = true            # if PutObject fails with XAmzContentSHA256Mismatch [36]
  }
}
```

with `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_DEFAULT_REGION=eu-central` exported [34]. The flag meanings are per the s3 backend reference (`skip_region_validation`: "Skip validation of provided region name"; `endpoint`/`force_path_style` are deprecated in favour of `endpoints.s3`/`use_path_style`) [33]. Omitting `skip_requesting_account_id` makes Terraform call real AWS STS/IAM and fail (hashicorp/terraform #36924, closed "not planned") [35]; Terraform >= 1.11.2 may need `skip_s3_checksum = true` against Ceph-based S3 such as Hetzner (#37130) [36]. Native S3 locking (`use_lockfile`) landed in Terraform 1.10 [37]; whether it works on Hetzner Object Storage is UNVERIFIED. Object Storage carries a monthly base fee (1 TB storage + 1 TB egress included, excl. VAT) [32][38] -- for a EUR 10 budget, local state is the cheaper choice.

## 7. Secrets hygiene

- Provider: prefer `HCLOUD_TOKEN` in the environment over a `token` literal [1]; the README's own examples use `HCLOUD_TOKEN=...` [3].
- Terraform: "use the `sensitive` argument to prevent Terraform from displaying the value in CLI output", but "Terraform still stores the values of sensitive variables in your state" [39]. Values can come from `TF_VAR_<name>` env vars, `terraform.tfvars`, or `*.auto.tfvars` (auto-loaded) [39]. HashiCorp's tutorial: "many practitioners use a separate file to set sensitive or secret values" and "GitHub's recommended .gitignore file for Terraform configuration is configured to ignore files matching the pattern `*.tfvars`"; env vars "will be in your environment and command-line history" [31].
- Recommended for this project: `variable "hcloud_token" { sensitive = true }`, supply it with `export HCLOUD_TOKEN=...` (provider reads it directly; the variable can then be dropped) or `TF_VAR_hcloud_token`; add `*.tfvars`, `*.tfstate`, `*.tfstate.backup`, `.terraform/` to `.gitignore`; scope the Hetzner API token to one project with Read & Write.

## 8. Hetzner-side cost controls

- Budget alerts exist: "You can set alerts that will send you an email if you exceed a certain cost limit ... console.hetzner.com/usage ... These alerts are optional and are meant to help you keep track of your spending. They are a convenience feature rather than a spending limit, so your usage is billed as usual" [19].
- No spending limit, hard cost cap, or auto-shutdown is documented anywhere in the Billing FAQ [19]. The only caps are structural: each server's monthly price cap [19], and the fact that a single small server plus one IPv4 is the whole bill. Servers cost money while stopped ("you pay for a server ... regardless of whether it is turned on or not"); snapshot-and-delete is the documented way to pause spend [19]. Usage for the current month is visible in Console; past months only on the invoice [19].

## Open questions / unverified

- Traffic overage EUR/TB for EU locations: the hetzner.com product page states "For each additional TB at EU-Central locations we charge ..." but the figure is JS-rendered and hetzner.com blocked automated retrieval ("Request on Hold"); docs.hetzner.com does not list it. UNVERIFIED (irrelevant below 20 TB/month).
- Object Storage EUR base fee and overage rates: same JS-rendering problem; only the structure (1 TB/1 TB included, hourly base price with monthly cap) is confirmed [32][38].
- `use_lockfile = true` (S3 conditional writes) against Hetzner Object Storage: no official statement found. UNVERIFIED.
- Whether Hetzner offers a `debian-13` image name: not checked; `debian-12` and `ubuntu-24.04` appear in the provider docs [6]. Docker supports Debian 12 and 13 [27].
- IPv6-only server (ipv4_enabled=false) to save EUR 0.50: supported [6][13], but reachability of IPv4-only registries/APIs from such a host was not researched.
- Whether the listed hetzner.com "Price incl. IPv4" figures equal the docs table + EUR 0.50: the docs table is explicitly "excl. IPv4" [11]; the product page could not be read. Treat EUR 0.50 as additive [13].

## Sources

1. Provider docs index (registry mirror of `docs/index.md`): https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs (read via https://raw.githubusercontent.com/hetznercloud/terraform-provider-hcloud/main/docs/index.md), 2026-09-10
2. Provider releases: https://github.com/hetznercloud/terraform-provider-hcloud/releases, 2026-09-10
3. Provider README: https://github.com/hetznercloud/terraform-provider-hcloud/blob/main/README.md, 2026-09-10
4. Provider CHANGELOG: https://github.com/hetznercloud/terraform-provider-hcloud/blob/main/CHANGELOG.md, 2026-09-10
5. hcloud_ssh_key: https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs/resources/ssh_key (docs/resources/ssh_key.md), 2026-09-10
6. hcloud_server: https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs/resources/server (docs/resources/server.md), 2026-09-10
7. hcloud_firewall: https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs/resources/firewall (docs/resources/firewall.md), 2026-09-10
8. hcloud_firewall_attachment: https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs/resources/firewall_attachment, 2026-09-10
9. hcloud_primary_ip: https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs/resources/primary_ip, 2026-09-10
10. hcloud_volume: https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs/resources/volume, 2026-09-10
11. Hetzner Docs, Price Adjustment 15 June 2026: https://docs.hetzner.com/general/infrastructure-and-availability/price-adjustment/, 2026-09-10
12. Hetzner Cloud Cost-Optimized plans (specs/traffic; prices JS-rendered): https://www.hetzner.com/cloud/cost-optimized/, 2026-09-10
13. Hetzner Docs, Primary IPs overview: https://docs.hetzner.com/cloud/servers/primary-ips/overview, 2026-09-10
14. Hetzner Docs, Locations: https://docs.hetzner.com/cloud/general/locations/, 2026-09-10
15. Terraform plugin protocol: https://developer.hashicorp.com/terraform/plugin/terraform-plugin-protocol, 2026-09-10
16. Hetzner Docs, Firewalls overview: https://docs.hetzner.com/cloud/firewalls/overview, 2026-09-10
17. Hetzner Docs, Firewalls FAQ: https://docs.hetzner.com/cloud/firewalls/faq, 2026-09-10
18. Hetzner Docs, Creating a Firewall: https://docs.hetzner.com/cloud/firewalls/getting-started/creating-a-firewall/, 2026-09-10
19. Hetzner Docs, Cloud Billing FAQ: https://docs.hetzner.com/cloud/billing/faq/, 2026-09-10
20. OpenTofu FAQ: https://opentofu.org/faq/, 2026-09-10
21. OpenTofu s3 backend: https://opentofu.org/docs/language/settings/backends/s3/, 2026-09-10
22. Hetzner Cloud API changelog: https://docs.hetzner.cloud/changelog, 2026-09-10
23. Hetzner Docs, Servers FAQ: https://docs.hetzner.com/cloud/servers/faq/, 2026-09-10
24. Hetzner Docs, Creating a Server: https://docs.hetzner.com/cloud/servers/getting-started/creating-a-server, 2026-09-10
25. cloud-init module reference: https://docs.cloud-init.io/en/latest/reference/modules.html, 2026-09-10
26. cloud-init examples: https://docs.cloud-init.io/en/latest/reference/examples.html, 2026-09-10
27. Docker Engine on Debian: https://docs.docker.com/engine/install/debian/, 2026-09-10
28. Terraform backends: https://developer.hashicorp.com/terraform/language/backend, 2026-09-10
29. Terraform remote state: https://developer.hashicorp.com/terraform/language/state/remote, 2026-09-10
30. Terraform sensitive data in state: https://developer.hashicorp.com/terraform/language/state/sensitive-data, 2026-09-10
31. Terraform tutorial, Protect sensitive input variables: https://developer.hashicorp.com/terraform/tutorials/configuration-language/sensitive-variables, 2026-09-10
32. Hetzner Docs, Object Storage overview: https://docs.hetzner.com/storage/object-storage/overview/, 2026-09-10
33. Terraform s3 backend: https://developer.hashicorp.com/terraform/language/backend/s3, 2026-09-10
34. Hetzner Community tutorial (Hetzner-hosted, community-authored): https://community.hetzner.com/tutorials/howto-hcloud-s3-terraform-backend/ (source: https://github.com/hetzneronline/community-content/blob/master/tutorials/howto-hcloud-s3-terraform-backend/1.en.md), 2026-09-10
35. hashicorp/terraform #36924: https://github.com/hashicorp/terraform/issues/36924, 2026-09-10
36. hashicorp/terraform #37130: https://github.com/hashicorp/terraform/issues/37130, 2026-09-10
37. Terraform v1.10.0 CHANGELOG (S3 native state locking): https://github.com/hashicorp/terraform/blob/v1.10.0/CHANGELOG.md, 2026-09-10
38. Hetzner Object Storage product page (prices JS-rendered): https://www.hetzner.com/storage/object-storage/, 2026-09-10
39. Terraform input variables: https://developer.hashicorp.com/terraform/language/values/variables, 2026-09-10

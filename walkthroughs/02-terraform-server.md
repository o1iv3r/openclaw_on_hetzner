# 02 · Terraform creates the server

After this step one command rents a small server in Germany, locks it down, and hands you an address you can SSH into. A second command deletes it again. Nothing is installed on it yet: OpenClaw arrives in #5.

The code is in `terraform/`. It is short; read it next to this page.

| File | What it holds |
|---|---|
| `versions.tf` | The oldest Terraform that works (1.17), and the exact Hetzner plugin version |
| `variables.tf` | The two inputs you can change: your SSH key's path and the admin user's name |
| `main.tf` | The three things we rent: an SSH key, a firewall, a server |
| `cloud-init.yaml.tftpl` | What the server does to itself the first time it boots |
| `outputs.tf` | What Terraform prints when it is done: the server's addresses |
| `tests/server.tftest.hcl` | Checks that run on your laptop without creating anything |
| `.terraform.lock.hcl` | Checksums of the plugin, so a tampered download is refused |

## The ideas, in five minutes

**Terraform** reads files that describe what should exist ("one server of this size, one firewall with this rule") and makes the real world match. You describe the end state; it works out the steps. That is the difference from a script, which describes steps.

**A provider** is the plugin that teaches Terraform one company's API. `hetznercloud/hcloud` knows how to ask Hetzner for servers and firewalls. Terraform downloads it on `terraform init`. The provider needs your Hetzner token, and it reads it from the environment variable `HCLOUD_TOKEN`, so the token never appears in any file Terraform writes or that git sees.

**A resource** is one thing the provider creates. Each `resource "type" "name" { ... }` block in `main.tf` is one:

- `hcloud_ssh_key.operator` uploads the *public* half of your SSH key to Hetzner, so Hetzner can place it on the new server.
- `hcloud_firewall.ssh_only` is a firewall in Hetzner's network, in front of the server. It has one rule: let TCP port 22 (SSH) in, from any IPv4 or IPv6 address. Anything else arriving from the internet is dropped before it reaches the server. Because there are no outbound rules, the server can reach out to anything (it needs to, for updates and later for Slack and OpenAI). Adding even one outbound rule would flip that to "block everything else outbound", which is why the tests forbid it.
- `hcloud_server.openclaw` is the machine: type `cx23` (2 vCPUs, 4 GB memory, 40 GB disk, about EUR 7 a month with VAT and IPv4), image `debian-13`, location `fsn1` (Falkenstein, Germany), with both an IPv4 and an IPv6 address. `firewall_ids` attaches the firewall *as the server is created*, so there is no moment when the server is online without it. `user_data` hands over the cloud-init file, described below.

Names like `hcloud_firewall.ssh_only.id` connect them: the server refers to the firewall's id, so Terraform knows to create the firewall first.

**State** is Terraform's memory. After `apply`, it writes `terraform/terraform.tfstate`, a JSON file mapping each resource block to the real thing it created (server id 12345678 is `hcloud_server.openclaw`). Next time, it compares the files, the state and the real world, and only changes the differences. Two rules:

- State stays on your laptop and out of git (`.gitignore` covers it). It contains every attribute of every resource in plain text. Ours holds no secrets, but treat it as if it did.
- If you lose it, Terraform forgets the server exists. Delete the server by hand in the Hetzner Console (project "openclaw" → Servers, plus Firewalls and Security → SSH keys), then apply again.

**cloud-init** is a program already on Hetzner's Debian image. On the very first boot it reads the `user_data` it was given and configures the machine. It never runs again on that server; to change what it does, edit the template and Rebuild (`destroy`, then `apply`). Ours:

- creates a user `admin` with your public key and passwordless `sudo` (the account has no password at all, so key login is the only way in);
- stops root from logging in over SSH (`disable_root`, and `PermitRootLogin no`);
- turns off password logins (`ssh_pwauth: false`, and `PasswordAuthentication no`), so guessing passwords is pointless;
- installs all pending updates, then switches on `unattended-upgrades`, which installs Debian security updates every day by itself.

The file is a *template*: Terraform fills in `${admin_user}` and `${ssh_public_key}` before sending it. It must never contain a secret, because any program on the server can read it back from Hetzner's metadata service.

## Before the first run

1. Install Terraform **1.17 or newer** (any 1.x) from HashiCorp's [install page](https://developer.hashicorp.com/terraform/install). Check with `terraform version`. `versions.tf` says `~> 1.17`, meaning "1.17 or later, but not 2.0": HashiCorp keeps 1.x backwards compatible, while a 2.0 could break things and should be a deliberate change. The Hetzner plugin, by contrast, is pinned exactly, because it decides what actually gets created.
2. For the static tests, install cloud-init (`sudo apt install cloud-init` on Debian/Ubuntu; it does nothing unless the machine boots from a cloud image).
3. If your SSH key has a passphrase, load it once per session: `ssh-add secrets/id_ed25519`.

## Run it

From the repo root:

```bash
scripts/static-tests.sh                    # 1. checks, no token, creates nothing

set -a; . secrets/laptop.env; set +a       # 2. puts HCLOUD_TOKEN in this shell
terraform -chdir=terraform init            #    once: downloads the provider
terraform -chdir=terraform plan            # 3. shows what would happen
terraform -chdir=terraform apply           # 4. shows the plan again, asks "yes"
scripts/smoke-test.sh                      # 5. checks the live server
ssh -i secrets/id_ed25519 admin@$(terraform -chdir=terraform output -raw ipv4_address)

terraform -chdir=terraform destroy         # 6. deletes all three, asks "yes"
```

`-chdir=terraform` means "run as if you were in the `terraform/` folder". If you chose your own key path in the wizard, add `-var ssh_public_key_path=/path/to/key.pub` to `plan`, `apply` and `destroy`.

## Reading a plan

`plan` and `apply` print what they are about to do before doing it. Read this every time; it is the main safety net.

```
  # hcloud_server.openclaw will be created
  + resource "hcloud_server" "openclaw" {
      + image        = "debian-13"
      + ipv4_address = (known after apply)
      + location     = "fsn1"
      + server_type  = "cx23"
      ...
    }

Plan: 3 to add, 0 to change, 0 to destroy.
```

- `+` create, `-` delete, `~` change in place, `-/+` delete and recreate (the server's data is lost).
- `(known after apply)`: Hetzner decides it, for example the IP address.
- The last line is the summary. On a first apply it must read **3 to add, 0 to change, 0 to destroy**. On a second apply with no edits it must read "No changes". Anything with `destroy` in it deserves a second look before you type `yes`.
- `user_data` shows as a short hash, not the file: the provider stores a fingerprint of it. A different hash means the cloud-init file changed. cloud-init only runs on first boot, so the plan will wipe and recreate the server to apply it.

## The tests

**Static** (`scripts/static-tests.sh`): formatting, `terraform validate`, then `terraform test`, which builds a plan against a *mock* Hetzner provider, so it needs no token and creates nothing. It fails if the server type, image, location, IP families or firewall rule change, if the firewall stops being attached in the server block, or if any resource other than the three appears. Last, it renders the cloud-init file with a test key and runs cloud-init's own schema check on it, and checks it is under Hetzner's 32 KiB limit.

**Live** (`scripts/smoke-test.sh`): run after each apply. It waits for cloud-init to finish, then checks from your laptop that only port 22 answers (it tries about 1,030 ports; a port the firewall drops goes silent, while any port it lets through answers at once), that `admin` gets in with your key and has `sudo`, that root is refused, that the server offers no password login, and that unattended upgrades are on. It prints a ✓ or ✗ per check and exits with an error if any check failed.

## When something goes wrong

- **`Unsupported Terraform Core version`**: your Terraform is older than 1.17 (or a future 2.x); install the latest 1.x.
- **An error mentioning the token, or `401 Unauthorized`**: `HCLOUD_TOKEN` is not in this shell (repeat step 2), or the token was revoked (re-run the wizard's Hetzner token stage).
- **An error saying the server type or location is unavailable**: Hetzner is out of cx23 in Falkenstein for the moment. Change `location` in `main.tf` to `nbg1` (Nuremberg, also Germany) and apply again.
- **`REMOTE HOST IDENTIFICATION HAS CHANGED` when you SSH in**: expected after a Rebuild, because the new server has a new host key at an address you have seen before. Remove the old entry with `ssh-keygen -R <address>`. The smoke test uses a throwaway known-hosts file and is not affected.
- **Smoke test: `cloud-init did not finish cleanly`**: SSH in and run `cloud-init status --long` and `sudo cat /var/log/cloud-init-output.log`.
- **You ran `apply` from a different folder and it wants to create everything again**: state lives in `terraform/`; always use `-chdir=terraform`.

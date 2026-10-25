---
status: accepted
date: 2026-09-10
---

# Terraform stops at the cloud boundary

Terraform manages only Hetzner Cloud resources: the server, its firewall, and the SSH key. Everything inside the server is configured by cloud-init on first boot (OS user, SSH hardening, rootless Podman install) and by Podman systemd units and container definitions committed to this repo (OpenClaw and its sandboxes; see ADR 0001). No Ansible, no Terraform provisioners, no custom machine images. We chose this to keep the learning load to two tools and to keep the server disposable: a Rebuild is `terraform destroy` followed by `terraform apply`.

## Considered Options

- **Ansible for the inside**: idempotent re-configuration of a running server, but a third tool and a second state model.
- **Terraform provisioners**: HashiCorp's own docs call them a last resort; they blur the boundary this ADR draws.
- **Pre-built image (Packer)**: fast boots, but adds an image pipeline for a single server.
- **Pulumi instead of Terraform**: the same state-based model written in Python rather than HCL, a potential alternative worth a look once the state model is understood, set aside for now because Terraform has far more Hetzner examples and HCL is the more transferable skill. OpenTofu, the open-source Terraform fork, is a drop-in and could replace it at any time.

## Consequences

- Changing anything inside the server means editing cloud-init or the container definitions and doing a Rebuild, not patching the live box. This is deliberate.
- cloud-init runs once; drift after first boot is not corrected by Terraform.

Revisited on 2026-10-25, kept: `scripts/push.sh` already re-applies config to a running server idempotently, so Ansible would add a third tool for one disposable server without a matching gain (#1).

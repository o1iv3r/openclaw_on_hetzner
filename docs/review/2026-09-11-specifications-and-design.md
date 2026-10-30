# Specifications and design review

Review date: 2026-09-11.

**Status: both findings resolved.** Finding 1: secrets are split into a laptop-only and a server-bound file (spec #2, #3, #5). Finding 2: the git-backed Vault was dropped on 2026-10-30 (notes moved to Google Drive, #23), so the hook risk no longer applies. Kept as a record only; line numbers below refer to the documents as they were on the review date.

Scope: repository specifications and design documents, including the linked [specification #2](https://github.com/o1iv3r/openclaw_on_hetzner/issues/2) and implementation tickets. Only high or critical issues are reported. This is a design review; implementation has not started. No corrections are proposed.

Two high-severity findings. No critical findings.

## 1. High: the secrets-push workflow transfers the Hetzner token to the server

**Locations:** [docs/architecture.md](../architecture.md), line 81; [ticket #3](https://github.com/o1iv3r/openclaw_on_hetzner/issues/3), “What to build” and first acceptance criterion; [ticket #5](https://github.com/o1iv3r/openclaw_on_hetzner/issues/5), “What to build,” first paragraph.

The architecture requires the Hetzner token to remain exclusively on the laptop. However, ticket #3 puts it in the shared local environment file, and ticket #5 explicitly copies that local file into the service user's home. Implemented as written, the workflow transfers the cloud-management token to the server despite the laptop-only requirement.

**Impact:** A gateway compromise exposes the cloud-management token. Its read/write authority permits creating and deleting cloud resources, extending the compromise beyond the unprivileged server user and allowing additional charges outside the Token Budget. Hetzner documents that read/write tokens authorize GET, DELETE, PUT and POST requests in its [API token permissions reference](https://docs.hetzner.com/cloud/api/getting-started/generating-api-token/).

## 2. High: the planned Vault sync lacks a boundary against executing agent-controlled Git hooks on the host

**Location:** [docs/architecture.md](../architecture.md), lines 115–117.

The design places the Vault inside the writable agent workspace and runs Git commits and pushes outside the sandbox as the service user. It specifies no protection for the repository's Git metadata or hooks. With a normal checkout there, the agent can write an executable `.git/hooks/pre-commit`; the next timer-driven commit executes it outside the sandbox. Git documents this hook execution behavior in its [hooks reference](https://git-scm.com/docs/githooks).

**Impact:** The hook executes with access to the service user's credentials, deploy key and network, contradicting the claim that the agent cannot reach the key or push. The failure path depends on the checkout's Git metadata being writable from the sandbox; the design does not specify a boundary that excludes it. This finding concerns the planned Vault Scope, not the initial deployment.

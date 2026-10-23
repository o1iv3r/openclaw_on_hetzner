---
status: accepted
date: 2026-09-10
---

# Rootless Podman, not Docker, runs the gateway and its sandboxes

OpenClaw's documented deployment runs the gateway in a Docker container with the host Docker socket mounted so it can spawn tool sandboxes; whoever holds that socket is effectively root on the server. We instead run everything under rootless Podman as one unprivileged service user: the gateway as a container managed by systemd, and tool sandboxes via OpenClaw's built-in Podman backend (`sandbox.backend: "podman"`, which reuses the Docker sandbox settings). Docker is not installed on the server at all. A compromise of the gateway then yields one unprivileged user, not the whole box. We accepted being off OpenClaw's beaten path because security is the project's first priority and nothing had been built yet when the choice was made.

## Considered Options

- **Docker with the socket mounted into the gateway container** (OpenClaw's official Compose layout): fastest to get working and best documented, but root-equivalent. Rejected.
- **Gateway in a container with sandbox mode off, tool deny lists only**: gives up OpenClaw's strongest control. Rejected.
- **Second server for sandboxes over SSH**: breaks the Server Cost. Rejected.

## Consequences

- OpenClaw does not support browser sandboxing under Podman. A future "sandboxed browser" Scope would mean installing Docker after all and revisiting this ADR.
- OpenClaw's Hetzner guide and Compose file assume Docker; the Compose file is translated to Podman systemd units in this repo, and troubleshooting leans on the research notes rather than upstream examples.
- Rootless Podman maps the service user's ID into sandboxes; sandbox images that need root at start-up must be prebuilt. Expect file-ownership issues in the workspace to be the first thing to debug.
- The service user needs systemd lingering enabled so containers survive logout; cloud-init must set this up.

## Addendum, 2026-10-22: how the gateway reaches Podman (spike in #5)

The gateway stays a container, as decided above, but it needs two things the original text did not foresee. OpenClaw's official image ships no Podman client, so the repo builds a thin derived image (`config/gateway.Containerfile`) that adds one. And the gateway reaches Podman through the service user's Podman socket, mounted into its container. Holding that socket means the gateway can do anything the service user can do with Podman, so a compromised gateway equals the unprivileged service user, exactly as with a native Node gateway, and still not root. The trade-off: the client in the image (Debian 12, Podman 4.3) is older than the engine on the server (Debian 13, Podman 5.4). If that gap breaks sandboxing, the fallback is to run the gateway natively as a Node process under the service user; boundary 5 is unchanged either way. Details and the evidence are in `walkthroughs/03-gateway-podman.md`.

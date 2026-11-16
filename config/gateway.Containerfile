# The gateway image: OpenClaw's official image at the pinned version, plus a
# Podman client so the gateway can start tool sandboxes through the service
# user's Podman socket (the spike in walkthroughs/03). Built on the server by
# scripts/server/install-gateway.sh; nothing else is added.
# The base is pinned by digest as well as by tag (config/openclaw-image-digest,
# moved by scripts/bump-openclaw.sh): a tag can be re-pointed, a digest cannot,
# and this image runs with every key in server.env.
ARG OPENCLAW_VERSION
ARG OPENCLAW_DIGEST
FROM ghcr.io/openclaw/openclaw:${OPENCLAW_VERSION}@${OPENCLAW_DIGEST}

USER root
# Debian's published security fixes first: the base is only as new as the
# OpenClaw release, and scripts/push.sh --rebuild picks up newer ones.
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends podman \
 && rm -rf /var/lib/apt/lists/*
USER node

# The gateway image: OpenClaw's official image at the pinned version, plus a
# Podman client so the gateway can start tool sandboxes through the service
# user's Podman socket (the spike in walkthroughs/03). Built on the server by
# scripts/server/install-gateway.sh; nothing else is added.
ARG OPENCLAW_VERSION
FROM ghcr.io/openclaw/openclaw:${OPENCLAW_VERSION}

USER root
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends podman \
 && rm -rf /var/lib/apt/lists/*
USER node

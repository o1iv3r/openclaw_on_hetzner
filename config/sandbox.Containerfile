# The tool sandbox image: OpenClaw's own default sandbox recipe
# (scripts/docker/sandbox/Dockerfile at the pinned release), with the Debian
# base pinned by digest exactly as upstream pins it. Built on the server by
# scripts/server/install-gateway.sh; scripts/bump-openclaw.sh moves the digest
# with each release. The image needs no root at start-up: it runs as "sandbox".
# One difference from upstream: apt-get upgrade, so Debian's security fixes
# reach the image without waiting for the pinned base to move. The bump script
# compares only the apt-get install package list with upstream.
FROM docker.io/library/debian:bookworm-slim@sha256:3783cc01769c7b2b1b83a5c5ad96c815348e28ed7da68e2e3687004faa906251

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
 && apt-get upgrade -y \
 && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    git \
    jq \
    python3 \
    ripgrep \
 && rm -rf /var/lib/apt/lists/*

RUN useradd --create-home --shell /bin/bash sandbox
USER sandbox
WORKDIR /home/sandbox

CMD ["sleep", "infinity"]

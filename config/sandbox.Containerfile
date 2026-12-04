# The tool sandbox image: OpenClaw's own default sandbox recipe
# (scripts/docker/sandbox/Dockerfile at the pinned release), with the Debian
# base pinned by digest exactly as upstream pins it. Built on the server by
# scripts/server/install-gateway.sh; scripts/bump-openclaw.sh moves the digest
# with each release. The image needs no root at start-up: it runs as "sandbox".
# One difference from upstream: apt-get upgrade, so Debian's security fixes
# reach the image without waiting for the pinned base to move. The bump script
# compares only the apt-get install package list with upstream.
FROM docker.io/library/debian:trixie-slim@sha256:a29215f6a35e51e22adffa17f89e9d2ef06214e64a2bad10d765c46aea49f11f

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

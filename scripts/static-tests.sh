#!/usr/bin/env bash
#
# Static tests: run on the laptop before a server exists, and before every
# commit. They need Terraform and cloud-init installed, no token, and create
# nothing. Exits non-zero on the first failure.
#
#   scripts/static-tests.sh

set -euo pipefail

cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/terraform"
FIXTURE_KEY=tests/fixtures/id_ed25519.pub
USER_DATA_LIMIT=32768 # Hetzner: "limited to 32KiB"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

step() { printf '\n▸ %s\n' "$1"; }

step "terraform fmt"
terraform fmt -recursive -check -diff

step "terraform init (downloads the pinned provider once)"
terraform init -input=false -backend=false >/dev/null

step "terraform validate"
terraform validate

step "terraform test (mocked provider, plan only)"
terraform test

step "render cloud-init user data"
echo 'jsonencode(local.user_data)' |
  terraform console -var "ssh_public_key_path=$FIXTURE_KEY" |
  python3 -c 'import json, sys; sys.stdout.write(json.loads(json.loads(sys.stdin.read())))' \
    >"$work/user-data.yaml"
size=$(wc -c <"$work/user-data.yaml")
echo "rendered $size bytes"
if ((size >= USER_DATA_LIMIT)); then
  echo "user data is $size bytes; Hetzner's limit is $USER_DATA_LIMIT" >&2
  exit 1
fi

step "cloud-init schema"
# On a laptop that runs cloud-init itself it warns about its own files; only
# show that noise when validation fails.
if ! cloud-init schema --config-file "$work/user-data.yaml" 2>"$work/schema.err"; then
  cat "$work/schema.err" >&2
  exit 1
fi

cd ..

step "pinned OpenClaw version"
version=$(tr -d '[:space:]' <config/openclaw-version)
if [[ ! "$version" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]]; then
  echo "config/openclaw-version must be an exact stable release like 2026.10.6, not '$version'" >&2
  exit 1
fi
echo "$version"

step "gateway unit and image use the pinned version"
grep -q '^Image=localhost/openclaw-gateway:{{OPENCLAW_VERSION}}$' config/openclaw-gateway.container
grep -q '^FROM ghcr.io/openclaw/openclaw:${OPENCLAW_VERSION}$' config/gateway.Containerfile
if grep -qiE '(:latest|docker\.sock)' config/openclaw-gateway.container config/gateway.Containerfile; then
  echo "no moving tags and no Docker socket in the gateway unit or image" >&2
  exit 1
fi
echo "ok"

step "shell scripts parse"
for f in scripts/*.sh scripts/server/*.sh; do bash -n "$f"; done
if command -v shellcheck >/dev/null; then
  shellcheck -x scripts/*.sh scripts/server/*.sh
else
  echo "(shellcheck not installed; syntax check only)"
fi

printf '\n✓ all static tests passed\n'

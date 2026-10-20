# openclaw_on_hetzner

## Handover

Before any ticket, read `README.md` (status, map of the docs), `CONTEXT.md`, and `docs/architecture.md`. Then read the ADRs and research notes for the area you are about to touch. Work lives in GitHub Issues: spec #2, plus one ticket per slice; take them in their "Blocked by" order.

Layout and conventions:

- `scripts/`: operator-run scripts. `scripts/wizard.sh` holds every human-only step; when a ticket needs a new account or credential, add a wizard stage instead of asking the operator in chat.
- `secrets/`: gitignored output of the wizard. `laptop.env` (Hetzner token, SSH key path) never goes to the server; `server.env` is the only file the push script copies. Variable names are listed in `walkthroughs/01-accounts-and-secrets.md`; use them as written.
- `config/`: OpenClaw and Slack configuration committed to the repo.
- `walkthroughs/NN-<topic>.md`: one per ticket that adds infrastructure, written for a reader with no infrastructure background.
- Keep docs short and in one place each: the spec states decisions, the walkthroughs explain them, and the research notes hold sources.

## Agent skills

### Issue tracker

Issues live in GitHub Issues on `o1iv3r/openclaw_on_hetzner`, driven via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical triage roles, each label string equal to its name. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `CONTEXT.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

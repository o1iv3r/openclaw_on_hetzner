# openclaw_on_hetzner

## Handover

Before any ticket, read `README.md` (map of the docs), `CONTEXT.md`, and `docs/architecture.md`. Then read the ADRs and research notes for the area you are about to touch. Work lives in GitHub Issues, one ticket per slice; take open tickets in their "Blocked by" order. The original spec (#2, closed) records the founding decisions; later ones are ADRs.

Layout and conventions:

- `scripts/`: operator-run scripts. `scripts/wizard.sh` holds every human-only step; when a ticket needs a new account or credential, add a wizard stage instead of asking the operator in chat.
- `secrets/`: gitignored output of the wizard. `laptop.env` (Hetzner token, SSH key path) never goes to the server; `server.env` is the only file the push script copies. Variable names are listed in `walkthroughs/01-accounts-and-secrets.md`; use them as written.
- `config/`: OpenClaw and Slack configuration committed to the repo.
- `walkthroughs/NN-<topic>.md`: one per ticket that adds infrastructure, written for a reader with no infrastructure background.
- Keep docs short and in one place each: the spec and ADRs state decisions, the walkthroughs explain them, and the research notes hold sources.
- Issues live on `o1iv3r/openclaw_on_hetzner`; use the `gh` CLI (`gh issue view <n> --comments`).

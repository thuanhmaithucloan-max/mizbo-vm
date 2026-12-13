# mizbo-vm

Temporary virtual machines for the mizbo bot, run on GitHub Actions (free runners because this repository is public).

- Sessions are started by the bot with `workflow_dispatch`. Each session lives for a limited number of minutes and is destroyed afterwards.
- Credentials are never printed here: the VM reports its URL and password straight to the bot, authenticated with GitHub's OIDC token.
- Supported: ubuntu, kali, debian (Docker on an Ubuntu runner) and windows. Modes: terminal, desktop, command.

This repository is managed by the bot. Please do not delete or modify it.

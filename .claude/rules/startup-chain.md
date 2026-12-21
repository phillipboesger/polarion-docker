---
paths:
  - "entrypoint.d/**"
  - "polarion_starter.sh"
  - "scripts/**"
  - "docker-compose*.yml"
---
# Startup chain and runtime state

**Startup chain.** `ENTRYPOINT ./polarion_starter.sh` sources every `entrypoint.d/*.sh` in filename order. Because they are *sourced* into one shell, not executed: they share variables and PIDs, must `return` (not `exit`) to signal failure, and a failing script is logged but does not stop later ones or the container, except `00-install-polarion.sh`, `00-load-profile.sh`, and in the `prod` profile every script except the optional Script Monitor and Copilot steps (exit 1). The numeric prefix is the ordering contract (timezone → postgres config/start → URLs → SVN bootstrap → properties → apache → Copilot seats and runtime properties → java → license perms → admin password reset (2612+) → mailpit → `99` starts Polarion). `polarion_starter.sh` also traps SIGTERM to stop Polarion, Apache, and Postgres in order (compose sets `stop_grace_period: 120s` for this).

**Config is rewritten on every start, not baked in.** `/opt/polarion/etc/polarion.properties` is edited in place by `entrypoint.d/03-configure-urls.sh`, `04-configure-properties.sh` (add-or-update list of properties, driven by env vars such as `ALLOWED_HOSTS`, `SMTP_HOST`, `MAILPIT_EMBEDDED`), and again by `99-start-polarion.sh`, which force-sets `repo`/`controlHostname` to `localhost`, and `base.url` too unless the opt-in `BASE_URL` (validated in `05-configure-apache.sh`) overrides it. When changing URL/host behaviour, check all three, since a later script silently overrides an earlier one. `base.url` must stay `http://localhost` by default (maintainer decision); any base-URL fix has to be an opt-in override, not a changed default.

**Base image.** `00-install-polarion.sh` installs Polarion at the first start and is a no-op in the full image. Volumes are mounted at `/data/svn` and `/data/extensions` and linked into `/opt/polarion` after the installation: the Siemens installer needs an empty SVN directory, because it writes the generated passwords to the database only while it creates the repository. So `/opt/polarion/data/svn` can be a link: use a trailing slash with `chown -R` and `find`.

**Persisted state.** Only the `svn` and `extensions` directories survive `docker rm`. Postgres index data and `/opt/polarion/etc` do not, which is why the properties are re-applied at every start.

**Helper scripts** (`scripts/`): `polarion-runtime-lib.sh` abstracts Docker vs Apple `container` and host timezone detection (sourced by `polarionctl.sh`); `redeploy.sh` backs the VS Code tasks (plugin redeploy into a running container); `download_polarion_zip.py` fetches installers.

<div align="center">

# 🐳 Polarion Docker

**Run Siemens Polarion ALM in reproducible, OCI-compatible containers — on macOS, Windows, and Linux.**

[![Build and Push](https://github.com/phillipboesger/polarion-docker/actions/workflows/build-and-push.yml/badge.svg)](https://github.com/phillipboesger/polarion-docker/actions/workflows/build-and-push.yml)
[![PR Checks](https://github.com/phillipboesger/polarion-docker/actions/workflows/pr-checks.yml/badge.svg)](https://github.com/phillipboesger/polarion-docker/actions/workflows/pr-checks.yml)
[![License](https://img.shields.io/github/license/phillipboesger/polarion-docker)](./LICENSE)
[![Last commit](https://img.shields.io/github/last-commit/phillipboesger/polarion-docker)](https://github.com/phillipboesger/polarion-docker/commits/main)
[![Open issues](https://img.shields.io/github/issues/phillipboesger/polarion-docker)](https://github.com/phillipboesger/polarion-docker/issues)
[![Stars](https://img.shields.io/github/stars/phillipboesger/polarion-docker?style=social)](https://github.com/phillipboesger/polarion-docker/stargazers)

</div>

---

## Overview

Polarion's installer is proprietary and manual to set up — PostgreSQL, Apache proxying, SVN, mail, and JVM tuning all need hand configuration. This repository turns that install into a self-configuring Docker image: bring your own Polarion license and installer ZIP, run one `docker build` + `docker run`, and get a fully wired-up instance.

|                         |                                                           |
| :---------------------- | :-------------------------------------------------------- |
| **Runtimes**            | Docker (primary) · Podman · Apple `container`             |
| **Platforms**           | macOS (Apple Silicon & Intel) · Windows (WSL2) · Linux    |
| **Maintained versions** | [`v2612`, `v2606`, `v2512`, `v2506`, `v2410`](#supported-versions) |
| **License**             | [MIT](./LICENSE)                                          |

### Table of Contents

- [🐳 Polarion Docker](#-polarion-docker)
  - [Overview](#overview)
    - [Table of Contents](#table-of-contents)
  - [Features](#features)
  - [Getting Started](#getting-started)
    - [Runtime Support](#runtime-support)
    - [Option A: Local Build (Recommended)](#option-a-local-build-recommended)
    - [Option B: Pre-built Images](#option-b-pre-built-images)
    - [Via Docker Compose](#via-docker-compose)
    - [Data volumes](#data-volumes)
    - [Image tags and versions](#image-tags-and-versions)
    - [Supported versions](#supported-versions)
  - [Configuration \& Customization](#configuration--customization)
    - [Modular Customization](#modular-customization)
    - [Default Polarion Properties](#default-polarion-properties)
    - [Configuration profiles](#configuration-profiles)
    - [Environment Variables](#environment-variables)
    - [Small instances and large documents](#small-instances-and-large-documents)
    - [Polarion Copilot \& SALT Licensing](#polarion-copilot--salt-licensing)
    - [External SVN Endpoints](#external-svn-endpoints)
  - [Development \& Debugging](#development--debugging)
    - [Remote Debugging (JDWP)](#remote-debugging-jdwp)
    - [Mail Notifications (built-in Mailpit)](#mail-notifications-built-in-mailpit)
    - [Polarion Scripting (out of the box)](#polarion-scripting-out-of-the-box)
    - [Graceful shutdown](#graceful-shutdown)
    - [Container Shell Aliases](#container-shell-aliases)
    - [Plugin Development](#plugin-development)
    - [Apple `container` Workflow](#apple-container-workflow)
      - [Selecting which Polarion version to start](#selecting-which-polarion-version-to-start)
    - [Automated Tests (CI)](#automated-tests-ci)
  - [🖥️ Platform Support](#️-platform-support)
  - [Troubleshooting](#troubleshooting)

## Features

The Docker image and its entrypoint scripts (`polarion_starter.sh` & `entrypoint.d/`) automatically handle many complex configurations that are usually manual:

- **Modular Entrypoint System**: Startup logic is split into lightweight scripts in `/opt/polarion/entrypoint.d/` for easy extensibility.
- **Sensible Polarion Defaults**: REST API with Swagger UI and REST API tokens, permissive CORS, collaboration notifications, and UI stack traces are pre-enabled in `polarion.properties` on every start (see [Default Polarion Properties](#default-polarion-properties)).
- **WebSocket Support**: Automatically configures Apache `ProxyPassMatch` to enable Polarion LiveDoc collaboration and other real-time features.
- **External SVN Access**: Exposes the bundled Subversion repository to SVN clients under `/repo-local` with Polarion user credentials on every supported version (`/repo` stays Polarion-internal, see [External SVN Endpoints](#external-svn-endpoints)).
- **PostgreSQL Auto-Config**: Sets up `listen_addresses` and `pg_hba.conf` to allow external connections (essential for container networking).
- **URL Correction**: Automatically fixes `localhost` references in configuration files to `127.0.0.1` for proper container behavior.
- **Polarion Copilot \& SALT (opt-in)**: Environment variables switch on SALT licensing against a Siemens License Server, enable Polarion Copilot, assign Copilot seats, and seed the Copilot model configuration (see [Polarion Copilot & SALT Licensing](#polarion-copilot--salt-licensing)).
- **Polarion Scripting (out of the box)**: The scripting engine, scheduled scripts, the ad hoc `/polarion/scripting` servlet and the Script Monitor (with its own PostgreSQL role/database) are pre-configured on every start (see [Polarion Scripting (out of the box)](#polarion-scripting-out-of-the-box)).
- **Remote Debugging (JDWP)**: One-click remote debugging support on port 5005.
- **Memory Management**: Easy configuration of JVM memory via `JAVA_OPTS`.
- **Automatic Timezone Detection**: The container clock matches the host's real timezone with no configuration (`polarionctl.sh` detects and passes it; the `docker run`/Compose examples pass it via `TZ` with a bind-mounted `/etc/localtime` as fallback); set `TZ=Region/City` to force a different zone instead.
- **Always-Current JDK**: The build fetches the latest Eclipse Temurin GA release for the configured major version (`--build-arg JDK_MAJOR_VERSION=21` by default) from the Adoptium API on every build, so images always ship the newest patch/security updates instead of a pinned build.
- **Automatic Workspace Cleanup**: On every container start, stale Eclipse workspace metadata (`.config` and `.metadata`) is removed from `/opt/polarion/data/workspace/` before Polarion launches, preventing stale data caused by changed plugins in the `/opt/polarion/polarion/extensions/` directory.

## Getting Started

### Runtime Support

| Runtime           | Status                       | Notes                                                                                                                               |
| :---------------- | :--------------------------- | :---------------------------------------------------------------------------------------------------------------------------------- |
| Docker            | Primary                      | Supported for local development, Docker Compose, and CI publishing workflows.                                                       |
| Podman            | Secondary                    | Supported for local builds.                                                                                                         |
| Apple `container` | Local Apple silicon workflow | Supported for local macOS 26+ development through CLI commands and VS Code tasks. Docker Compose is not available for this runtime. |

There are two ways to use this image: building it yourself (recommended for most users) or requesting access to pre-built images.

### Option A: Local Build (Recommended)

Since Polarion requires a license and the installation media is proprietary, you can build this Docker image locally using your own Polarion ZIP file.

1.  **Download** the Polarion for Linux ZIP distribution (e.g., `PolarionALM_2512.zip`) from Siemens.
2.  **Place** the downloaded ZIP file in the `data` directory of this repository.
    - _Note: With a single archive present, the build automatically picks up any file matching `polarion*.zip`._
    - _Note: When several `polarion*.zip` files coexist (one per version), select the one to build with `--build-arg POLARION_ZIP=<filename>` (see below) or the **Container: Build Image** task._
    - _Note: On Linux systems with SELinux enabled, set the context on `data` with `chcon -Rt 'container_file_t' data/`._
3.  **Place** your license files in the repo:
    - Put the Polarion core XML license in `files/` as `polarion.lic`. The start scripts sync XML `polarion.lic` files from `files/` into `/opt/polarion/polarion/license/polarion.lic`.
    - Put the avasis extension license in `data/` as `avasis.licence`. The start scripts sync it into `/opt/polarion/polarion/license/avasis.licence`.
4.  **Build** the Docker image:

    ```bash
    # With Docker
    docker build --platform linux/amd64 -t polarion:local .
    # With Podman
    podman build --network private -t polarion:local .
    # With Apple container
    container system start
    container builder start --cpus 8 --memory 8g
    container build --platform linux/amd64 -t polarion:local .
    container builder stop
    ```

    **Selecting a version when multiple ZIPs are present.** Pass `--build-arg POLARION_ZIP=<filename>` to install a specific archive and tag the image per version:

    ```bash
    docker build --platform linux/amd64 \
      --build-arg POLARION_ZIP=PolarionALM_2512.zip \
      -t polarion:2512 -t polarion:local .
    ```

    The helper script does this for you — it derives the version tag from the ZIP name (e.g. `PolarionALM_2512.zip` → `polarion:2512`) and keeps `polarion:local` pointing at the most recent build:

    ```bash
    # Builds the only ZIP in data/, or prompts via POLARION_ZIP when several exist
    POLARION_ZIP=PolarionALM_2512.zip bash scripts/polarionctl.sh build-image
    bash scripts/polarionctl.sh list-zips   # show selectable archives
    ```

    In VS Code, the **Container: Build Image** task offers the same picker (it lists `data/*.zip` and skips the prompt when only one exists). It relies on the recommended `augustocdias.tasks-shell-input` extension.

5.  **Run** the container using the locally built image:

    ```bash
    # With Docker. -e TZ passes the host's timezone by name, which works on every runtime
    # (Docker Desktop on macOS/Windows serves an /etc/localtime mount from its Linux VM, i.e.
    # UTC). The mount is the fallback for hosts where readlink prints nothing. On Windows,
    # write the zone directly: -e TZ=Europe/Berlin
    docker run -d \
      --name polarion \
      --platform linux/amd64 \
      --memory 4g \
      --stop-timeout 120 \
      -p 80:80 \
      -p 127.0.0.1:5433:5433 \
      -p 127.0.0.1:5005:5005 \
      -e JAVA_OPTS="-Xmx3g -Xms3g" \
      -e JDWP_ENABLED=true \
      -e TZ="$(readlink /etc/localtime | sed 's#.*zoneinfo/##')" \
      -v /etc/localtime:/etc/host-localtime:ro \
      --volume polarion_repo:/opt/polarion/data/svn \
      --volume polarion_extensions:/opt/polarion/polarion/extensions \
      polarion:local
    # With Podman
    podman run -d \
      --name polarion \
      --memory 4g \
      --stop-timeout 120 \
      -p 80:80 \
      -p 127.0.0.1:5433:5433 \
      -p 127.0.0.1:5005:5005 \
      -e JAVA_OPTS="-Xmx3g -Xms3g" \
      -e JDWP_ENABLED=true \
      -e TZ="$(readlink /etc/localtime | sed 's#.*zoneinfo/##')" \
      -v /etc/localtime:/etc/host-localtime:ro \
      --volume polarion_repo:/opt/polarion/data/svn \
      --volume polarion_extensions:/opt/polarion/polarion/extensions \
      polarion:local
    # With Apple container (single-file bind mounts aren't verified for this runtime, so pass
    # the host's zone by name instead of mounting /etc/localtime)
    container run -d \
      --name polarion \
      --platform linux/amd64 \
      --rosetta \
      --cpus 8 \
      --memory 4g \
      -p 127.0.0.1:8080:80 \
      -p 127.0.0.1:5433:5433 \
      -p 127.0.0.1:5005:5005 \
      -e JAVA_OPTS="-Xmx3g -Xms3g" \
      -e JDWP_ENABLED=true \
      -e TZ="$(readlink /etc/localtime | sed 's#.*zoneinfo/##')" \
      -v polarion_repo:/opt/polarion/data/svn \
      -v polarion_extensions:/opt/polarion/polarion/extensions \
      polarion:local
    ```

    `scripts/polarionctl.sh start` detects and passes the host's timezone the same way automatically; set `POLARION_TZ=Region/City` (or plain `TZ`) before running it to force a different zone.

    Polarion, Apache and PostgreSQL now shut down in order on SIGTERM (see [Graceful shutdown](#graceful-shutdown) below); `--stop-timeout 120` above gives that room to finish instead of a `docker stop`/`podman stop` SIGKILLing after Docker's default 10s. `scripts/polarionctl.sh stop` and `start` already do this for you. For Apple `container`, pass the same grace period explicitly when stopping: `container stop --time 120 polarion`.

### Option B: Pre-built Images

Pre-built images are hosted on the GitHub Container Registry (`ghcr.io/phillipboesger/polarion-docker`).
**Note:** Access to these images is **restricted**. You must request access from the repository owner to pull them.

If you have access:

1.  **Create a Personal Access Token (PAT)**:
    - Go to **GitHub Settings** > **Developer settings** > **Personal access tokens** > **Tokens (classic)**.
    - Generate a new token with the `read:packages` scope selected.
2.  **Login to the registry**:
    Replace `YOUR_GITHUB_TOKEN` and `YOUR_GITHUB_USERNAME` with your details:
    ```bash
    echo "YOUR_GITHUB_TOKEN" | docker login ghcr.io -u YOUR_GITHUB_USERNAME --password-stdin
    ```
3.  **Run the container**:
    This command pulls the latest image and starts Polarion immediately:
    ```bash
    docker run -d \
    --name polarion \
    --platform linux/amd64 \
    --memory 4g \
    --stop-timeout 120 \
    -p 80:80 \
    -p 127.0.0.1:5433:5433 \
    -p 127.0.0.1:5005:5005 \
    -e JAVA_OPTS="-Xmx3g -Xms3g" \
    -e JDWP_ENABLED=true \
    -e TZ="$(readlink /etc/localtime | sed 's#.*zoneinfo/##')" \
    -v /etc/localtime:/etc/host-localtime:ro \
    --volume polarion_repo:/opt/polarion/data/svn \
    --volume polarion_extensions:/opt/polarion/polarion/extensions \
    ghcr.io/phillipboesger/polarion-docker:latest
    ```
    _(Replace `polarion:latest` with the appropriate image name depending on how you built or pulled it)_

For Apple `container`, authenticate and run the same OCI image with explicit local port publishing:

```bash
container registry login ghcr.io
container run -d \
    --name polarion \
    --platform linux/amd64 \
    --rosetta \
    --cpus 8 \
    --memory 4g \
    -p 127.0.0.1:8080:80 \
    -p 127.0.0.1:5433:5433 \
    -p 127.0.0.1:5005:5005 \
    -e JAVA_OPTS="-Xmx3g -Xms3g" \
    -e JDWP_ENABLED=true \
    -e TZ="$(readlink /etc/localtime | sed 's#.*zoneinfo/##')" \
    -v polarion_repo:/opt/polarion/data/svn \
    -v polarion_extensions:/opt/polarion/polarion/extensions \
    ghcr.io/phillipboesger/polarion-docker:latest
```

### Via Docker Compose

A `docker-compose.yml` is included for convenience.

Note: Docker Compose files in this repository are Docker-only. Apple `container` support is provided through direct CLI commands and the VS Code tasks documented in [docs/apple-container.md](./docs/apple-container.md).

1.  Clone this repository.
2.  Build the local image once (default compose image is `polarion:local`):
    ```bash
    DOCKER_BUILDKIT=1 docker build --platform linux/amd64 -t polarion:local -f Dockerfile .
    ```
    Use `POLARION_IMAGE=ghcr.io/phillipboesger/polarion-docker:latest` only if you explicitly want to run the registry image.
3.  Start the container, passing the host's timezone by name (Docker Desktop on macOS/Windows can't read it through the compose file's `/etc/localtime` mount; on Windows PowerShell set it directly: `$env:TZ="Europe/Berlin"; docker compose up -d`):
    ```bash
    TZ="$(readlink /etc/localtime | sed 's#.*zoneinfo/##')" docker compose up -d
    ```

The checked-in Compose files cap the Polarion container at `4g` RAM and default the JVM to `-Xmx3g -Xms3g`.

### Data volumes

Only the SVN repository (`/opt/polarion/data/svn`) and the extensions (`/opt/polarion/polarion/extensions`) live in named volumes and survive `docker rm`. By default `scripts/polarionctl.sh`, the VS Code tasks and the examples above use `polarion_repo` and `polarion_extensions` for every Polarion version. To keep versions apart, pick your own names, e.g. `POLARION_DATA_VOLUME=polarion_repo_v2506 POLARION_EXTENSIONS_VOLUME=polarion_extensions_v2506 bash scripts/polarionctl.sh start`, or different `-v` names with `docker run`.

When versions share the volumes, keep in mind that extensions are built for one Polarion version (2606 needs Jakarta builds), so the shared extensions volume must hold builds that fit the version you start. The container records its Polarion version in the SVN volume and logs a note when the volume was last used by a different version.

### Image tags and versions

Each Polarion version lives on its own branch, and that branch name drives everything else (a manual **Run workflow** can override it with the `version` input):

| Branch  | Installer archive          | Published image tags      |
| :------ | :------------------------- | :------------------------ |
| `v2612` | `PolarionALM_2612.zip`     | `v2612`, `polarion-v2612` |
| `v2512` | `PolarionALM_2512.zip`     | `v2512`, `polarion-v2512` |
| `main`  | newest `PolarionALM_*.zip` | `main`, `latest`          |

A version branch must be named exactly `v` plus four digits — the build workflow only triggers on `v[0-9][0-9][0-9][0-9]`. Working branches such as `v2410-sync` therefore start no build at all; previously they matched a broad `v*` trigger, downloaded the wrong installer and published a stray tag under their own name.

`v<NNNN>` is a floating tag: every build of that branch re-points it at the newest image, exactly like `latest`. Pull it to update, no matter how many containers still use the old one:

```bash
docker run --pull=always ghcr.io/phillipboesger/polarion-docker:v2512
```

Existing containers keep running on the image they were started from — a container is bound to the image ID, not the tag. To tell which build a container is actually on, read the provenance labels:

```bash
docker ps --format '{{.Names}}\t{{.Image}}\t{{.Label "polarion.build"}}'
docker inspect --format '{{json .Config.Labels}}' ghcr.io/phillipboesger/polarion-docker:v2512
# polarion.version=v2512
# polarion.build=v2512-260728-d0450b0   ← identifies the exact build behind the floating tag
# polarion.zip=PolarionALM_2512.zip     ← the Siemens archive it was built from
# org.opencontainers.image.revision / .created
```

`polarion.zip` is what distinguishes two builds of the same Polarion version. Images built before these labels existed do not carry them at all.

Locally built images are tagged `polarion:<NNNN>` (no `v`) plus `polarion:local`.

### Supported versions

This repository tracks roughly the same ~2-year window Siemens supports, one branch per Polarion version. Once a branch falls outside that window and has diverged too far for a merge to still be a straightforward sync, it is declared EOL: its head is tagged (`eol/vNNNN`) so the exact state remains buildable, and the branch itself is removed so the branch list only shows what's actively maintained.

| Branch  | Status                    |
| :------ | :------------------------ |
| `v2612` | maintained (released)     |
| `v2606` | maintained                |
| `v2512` | maintained                |
| `v2506` | maintained                |
| `v2410` | maintained                |
| `v2404` | EOL — see tag `eol/v2404` |

`main` always builds the newest installer archive available and is where changes land first; the maintained version branches are synced from it.

**Keeping the version branches in sync.** Every version branch is `main` plus a short, explicit list of version-specific differences (JDK major version, startup fixes a particular Polarion release needs), kept in that branch's `.github/version-branch-overrides`. Everything else, features and docs included, must match `main`. To sync, merge `main` into a `sync/vNNNN-<date>` branch, keep only what the overrides file allows, and open a PR into `vNNNN`; a permanent new difference goes into the overrides file in the same PR. The [Version Branch Drift](./.github/workflows/version-branch-drift.yml) workflow compares every version branch's content with `main` on each push to `main` and weekly: unsynced changes younger than 14 days are warnings, older ones fail the run. It compares content rather than git history because PRs are squash-merged, so ancestry can't show what a branch already has.

`v2404` predated the `POLARION_ZIP` refactor, had no multi-arch (Apple silicon) support and no Mailpit catcher, and had not been touched since 2026-03-04 — declared EOL and archived per [#77](https://github.com/phillipboesger/polarion-docker/issues/77).

## Configuration & Customization

### Modular Customization

The entrypoint system allows you to inject custom startup logic without modifying the base image. The container looks for scripts in `/opt/polarion/entrypoint.d/` and executes them in alphanumeric order.

To add your own configuration:

1.  Create a shell script (e.g., `90-custom-setup.sh`).
2.  Mount it into the container:
    ```yaml
    volumes:
      - ./my-script.sh:/opt/polarion/entrypoint.d/90-custom-setup.sh
    ```

### Default Polarion Properties

`entrypoint.d/04-configure-properties.sh` writes these system properties into `/opt/polarion/etc/polarion.properties` on every container start (existing values are updated in place, missing ones appended):

| Property                                                   | Value                               | Purpose                                                                                                  |
| :--------------------------------------------------------- | :---------------------------------- | :------------------------------------------------------------------------------------------------------- |
| `com.siemens.polarion.rest.enabled`                        | `true`                              | Enables the REST API (off by default in Polarion)                                                        |
| `com.siemens.polarion.rest.swaggerUi.enabled`              | `true`                              | Enables the Swagger UI (only effective together with `rest.enabled`)                                     |
| `com.siemens.polarion.rest.security.restApiToken.enabled`  | `true`                              | Enables the session-bound `X-Polarion-REST-Token` header (`top.getRestApiToken()`), e.g. for Report Page widgets |
| `com.siemens.polarion.rest.cors.allowedOrigins`            | `*`                                 | CORS for the REST API                                                                                    |
| `com.siemens.polarion.tomcat.cors.allowedOrigins` / `allowedHeaders` / `allowedMethods` | `*`     | CORS for Polarion's Tomcat                                                                               |
| `com.siemens.polarion.collaborationNotifications.enabled`  | `true`                              | Enables collaboration notifications                                                                      |
| `com.siemens.polarion.ui.showStackTraces`                  | `true`                              | Shows stack traces in UI error dialogs (hidden by default for security; useful for development)          |
| `com.siemens.polarion.license.salt.enabled`                | `false` (`true` with `SALT_LICENSE_SERVER`) | Legacy activation (trial / `polarion.lic`) by default; SALT licensing when `SALT_LICENSE_SERVER` is set |
| `com.siemens.polarion.license.salt.server`                 | from `SALT_LICENSE_SERVER`          | Only written when `SALT_LICENSE_SERVER` is set |
| `com.siemens.polarion.copilot.enabled`                     | from `POLARION_COPILOT_ENABLED` (`true`/`false`) | Enables Polarion Copilot (needs a Copilot license and a configured LLM); left untouched when unset |
| `com.siemens.polarion.analytics.enabled`                   | `false`                             | Disables Polarion analytics |
| `com.siemens.polarion.mcp.enabled`                         | `true`                              | Official MCP server (`/polarion/mcp/`); older Polarion versions ignore it |
| `com.siemens.polarion.scripting.enabled`                   | `true`                              | Enables the Polarion Scripting engine (see [Polarion Scripting (out of the box)](#polarion-scripting-out-of-the-box)) |
| `com.siemens.polarion.scripting.scheduledScripts.enabled`  | `true`                              | Enables scheduled scripts |
| `com.siemens.polarion.scripting.monitoringDb.connectionUri` | `postgresql://scripting:scripting@localhost:5433/scripting` | Script Monitor database (role/database `scripting`, created by `entrypoint.d/03-configure-script-monitor-db.sh`) |
| `com.siemens.polarion.scripting.monitoringDb.preserveHours` | `720`                               | Keeps Script Monitor history for 30 days |
| `com.siemens.polarion.scripting.maxScriptExecutionTime`    | `60`                                | Max seconds a single script may run |
| `com.siemens.polarion.scripting.maxTotalScriptsExecutionTime` | `120`                            | Max seconds all scripts together may run per cycle |
| `com.polarion.scripting.servlet.enabled`                   | `true`                              | Ad hoc script execution servlet at `/polarion/scripting` (administrators) |
| `com.polarion.platform.internalPG`                         | `polarion:polarion@localhost:5433`  | Bundled PostgreSQL connection                                                                            |
| `com.siemens.polarion.platform.locationIndex.enabled`      | `true`                              | Enables the location index |
| `TomcatService.request.safeListedHosts`                    | from `ALLOWED_HOSTS`                | See [Environment Variables](#environment-variables)                                                      |

These defaults target local development: the wildcard CORS origins and visible stack traces are not meant for an internet-facing instance. To change one, add a script such as `90-custom-setup.sh` (see [Modular Customization](#modular-customization)); it runs after `04-configure-properties.sh` and can rewrite the value. The [Configuration profiles](#configuration-profiles) switch a curated set of these (plus PostgreSQL and Mailpit defaults) in one go.

### Configuration profiles

The image ships two configuration profiles, selected with `POLARION_PROFILE`:

| | `dev` (default) | `prod` |
| :--- | :--- | :--- |
| Purpose | Local development, unchanged behaviour | Hardened defaults for an instance reachable beyond localhost |
| JDWP remote debugging (5005) | on (`JDWP_ENABLED=true`) | off (set `JDWP_ENABLED=true` to turn it back on) |
| Swagger UI | on | off |
| Stack traces in UI error dialogs | shown | hidden |
| Ad hoc scripting servlet (`/polarion/scripting`) | on | off |
| Script execution limits | 60 s per script, 120 s total | 10 s per script, 10 s total |
| Script Monitor history | 720 h (30 days) | 168 h (7 days) |
| CORS (REST and Tomcat) | wildcard `*` | not written at all |
| PostgreSQL listening | all addresses, external access rule (`host all all 0.0.0.0/0 md5`) added | `localhost` only, no external rule (Polarion and the Script Monitor keep working via localhost:5433) |
| Built-in Mailpit catcher | on | off (point `SMTP_HOST` at a real mail server; an explicit `SMTP_HOST` is configured in both profiles) |
| Admin password reset to `admin` (Polarion 2612+) | on: the generated secret is reset to the documented `admin` | off: the generated admin password is kept (see below for how to read it) |

Unchanged in both profiles: the REST API, token auth, the MCP server, the scripting engine, scheduled scripts, the Script Monitor database and logging.

**Selecting a profile**

```bash
# docker run
docker run -d --name polarion -e POLARION_PROFILE=prod polarion:local

# Compose (bare pass-through, the value comes from the host shell)
POLARION_PROFILE=prod docker compose up -d

# polarionctl.sh
bash scripts/polarionctl.sh start --profile prod   # flag beats the environment variable
POLARION_PROFILE=prod bash scripts/polarionctl.sh start
```

Unset or empty `POLARION_PROFILE` means `dev`, which behaves exactly as this image always did. Anything else (a typo) stops the container before any service is configured: `entrypoint.d/00-load-profile.sh` prints the valid values, `polarion_starter.sh` exits before any later entrypoint script runs, and `polarionctl.sh` rejects an invalid profile before docker is ever called. With `--restart unless-stopped` (Compose, `polarionctl.sh`) a typo shows up as a restart loop.

**Explicit values beat the profile.** A setting you pass yourself always wins, whichever profile is active: `JDWP_ENABLED=true` with `POLARION_PROFILE=prod` re-enables debugging, `MAILPIT_EMBEDDED=false` with `dev` disables the catcher, `SMTP_HOST`, and `POLARION_RESET_ADMIN_PASSWORD=true|false` work the same way. Compose forwards `POLARION_PROFILE`, `POLARION_RESET_ADMIN_PASSWORD`, `JDWP_ENABLED`, `MAILPIT_EMBEDDED` and `SMTP_HOST`/`SMTP_PORT` as bare pass-through, so setting them on the host shell is enough.

**Changing the profile means recreating the container** (`docker rm` plus a new `docker run`, or `polarionctl.sh start`): the environment is fixed when a container is created, so `docker start` always keeps the old profile. Settings already stored on a reused repository volume (Configuration Properties such as `scripting.httpClient.allowedHosts`) are **not** changed by a profile.

**Check that `prod` is really active.** An image or version tag built without profile support ignores `POLARION_PROFILE` and runs with developer settings. The startup log (`docker logs polarion`) must contain `Polarion configuration profile: prod`.

**Honest limits: `prod` is hardened, not production-ready.** The container still runs as root (the Apache/SVN permission model depends on it, see issue #89), the bundled PostgreSQL keeps its documented default credentials internally, and PostgreSQL index data is lost on `docker rm` (only the SVN and extensions volumes survive). On 2606 and older the `admin`/`admin` login stays in `prod` too: change it yourself. Treat `prod` as "less exposed by default", not as a supported internet-facing deployment.

**The generated admin password on 2612+ in prod.** Polarion 2612 generates a random admin password into its Secrets Manager; the dev profile resets it to the documented `admin`, the prod profile keeps the generated secret. Read it inside the container:

```bash
docker exec -it polarion bash -c 'cd /opt/polarion/polarion/secrets-cli && java -jar secrets-cli.jar get --key polarion.admin.user.password.key --non-interactive'
```


### Environment Variables

| Variable           | Description                                                                                                                                                                                                                                                                                                                             | Default                       |
| :----------------- | :-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | :---------------------------- |
| `POLARION_PROFILE` | Configuration profile: `dev` (default, the image's long-standing behaviour) or `prod` (hardened defaults: JDWP, Swagger UI, stack traces, ad hoc scripting servlet and Mailpit off, CORS not written, PostgreSQL localhost-only, scripting limits 10 s/10 s, 7 days of monitor history, 2612+ admin password kept). See [Configuration profiles](#configuration-profiles). | `dev` |
| `JAVA_OPTS`        | Java memory and VM arguments. `-Xms`/`-Xmx` set the heap. Further `-XX:`, `-Xss`, `-Xlog:` and `-D` flags are appended in one marked line at the end of Polarion's `config.sh` on every start, so they win over the shipped flags and disappear when removed. Entries with quotes, spaces, `$`, `*` or other shell characters, `-agentlib`, `-javaagent` and flags that load option files or run programs are skipped with a warning. `-D` values are hidden in this script's log, but remain readable in `config.sh` and the process list, and Polarion's own start script prints that process list to `docker logs`: never put secrets in `JAVA_OPTS`. | `-Xmx3g -Xms3g`               |
| `POSTGRES_SHARED_BUFFERS` | Explicit PostgreSQL `shared_buffers` for containers with a small memory limit: Polarion otherwise keeps the value its installer wrote at image build (about 15% of the build machine's RAM, 2398 MB on a 16 GB VM) regardless of the container limit, which can crowd a small container into an OOM kill. Written as a marked line at the end of `postgres-data/postgresql.conf` on every start (the same rebuild-on-start pattern as `JAVA_OPTS` in `config.sh`), so PostgreSQL uses the last occurrence; unset or empty removes the line again on the next start, and `shared_buffers` lines without the marker (your own edits) are never touched. Format: a number without leading zero plus `kB`/`MB`/`GB` (at least `128kB`), e.g. `512MB`; anything else leaves `shared_buffers` as it is and reports the start step as failed. See [Small instances and large documents](#small-instances-and-large-documents). | _(unset → Polarion's baked-in value)_ |
| `JDWP_ENABLED`     | Enable Java Debug Wire Protocol. The profile decides the default (`dev`: on, `prod`: off); an explicit value beats the profile.                                                                                                                                                                                                          | profile: `true` (dev) / `false` (prod) |
| `POLARION_RESET_ADMIN_PASSWORD` | Polarion 2612+ resets the generated admin password to the documented `admin` (the dev profile) or keeps the generated secret (the prod profile). An explicit `true`/`false` beats the profile. | profile: `true` (dev) / `false` (prod) |
| `ALLOWED_HOSTS`    | Comma-separated list of allowed host headers                                                                                                                                                                                                                                                                                            | `localhost,127.0.0.1,0.0.0.0` |
| `SMTP_HOST`        | Route mail to a **real** SMTP server instead of the built-in catcher. When set, the entrypoint points Polarion's `announcer.smtp.host` at it and the catcher steps aside.                                                                                                                                                               | _(unset → built-in catcher)_  |
| `SMTP_PORT`        | SMTP port used together with `SMTP_HOST`                                                                                                                                                                                                                                                                                                | `25`                          |
| `MAILPIT_EMBEDDED` | Built-in Mailpit catcher (SMTP `:25`, web UI `:8025`). **On by default** — captures Polarion's outgoing mail so no real mailbox is needed. Set `false` to disable.                                                                                                                                                                      | `true`                        |
| `SALT_LICENSE_SERVER` | Use **SALT licensing** against a Siemens License Server instead of the trial / `polarion.lic` activation, e.g. `29000@salt.example.com` (or a node-locked SALT license file path). The server's lmgrd port (default `29000`) and saltd vendor-daemon port (default `29001`) must be reachable from the container. | _(unset → legacy activation)_ |
| `POLARION_COPILOT_ENABLED` | `true`/`false` switches Polarion Copilot (`com.siemens.polarion.copilot.enabled`). Licensing and LLM setup still happen in Polarion's administration. | _(unset → untouched)_ |
| `POLARION_COPILOT_USERS` | Comma-separated user IDs that get a Polarion Copilot add-on seat in the license `users` file (existing Copilot seats are replaced). | _(unset → untouched)_ |
| `POLARION_COPILOT_LICENSE` | Seat type used for `POLARION_COPILOT_USERS`: `concurrent` or `named`. | `concurrent` |
| `POLARION_RUNTIME_PROPERTIES` | Global **Configuration Properties** (runtime properties, e.g. `copilot.model.*`), separated by newlines or `;`. Each key is committed to the repository's `/.polarion/context.properties` **only if it is not defined there yet**, so later changes in the UI win. Values must not contain `;`. Never put secrets here. | _(unset → only the image defaults are seeded: `scripting.httpClient.allowedHosts`, and `polarionapp.enabled` on 2612+; a deleted key is seeded again on the next start)_ |
| `SCRIPTING_ALLOWED_HOSTS` | Outbound HTTP hosts Polarion scripts may call, seeded as the `scripting.httpClient.allowedHosts` **Configuration Property** in `/.polarion/context.properties` (an existing value there wins, same as `POLARION_RUNTIME_PROPERTIES`). **Applies only while the key does not exist yet** (normally the first start on a repository volume); afterwards change it in *Administration → Configuration Properties*, a differing value only logs a warning. A value containing a line break or `;` is rejected with a warning. | `http://localhost` |
| `BASE_URL_REWRITE` | `false` turns off the Apache filter that rewrites Polarion's fixed `base.url` (`http://localhost/`) in JSON/HTML answers to the host:port the client used. **On by default**: any published host port works without extra parameters (REST `links`, Apps, core plugins). `base.url` itself stays `http://localhost`. | `true` |
| `BASE_URL` | Production behind a domain or reverse proxy: public URL as `scheme://host[:port]`, e.g. `https://polarion.example.com`. Written into `base.url` on every start (emails, jobs, exports and REST links then carry it) and replaces the Host-based filter. Invalid values are ignored with a warning. Unset = `http://localhost` plus the per-request filter. | unset |
| `TZ`               | Container clock timezone (IANA name, e.g. `Europe/Berlin`). **Auto-detected by default** — `polarionctl.sh` detects and passes it; the `docker run`/Compose examples pass it as `TZ` and also bind-mount `/etc/localtime` as a fallback. The mount alone is not enough on Docker Desktop (macOS/Windows), which serves it from its Linux VM (UTC); the container then logs a NOTE. A `docker run` without `TZ` or the mount stays on UTC and logs a warning. Set `TZ`/`POLARION_TZ` to force a different zone. Version-branch images built before 2026-10-13 don't auto-detect at all (re-pull). | _(auto-detected)_             |

### Small instances and large documents

Polarion's installer writes its bundled PostgreSQL's `shared_buffers` at **image build**, about 15%
of the build machine's RAM (2398 MB on a 16 GB VM), regardless of the container's memory limit. On a small container
that baked-in value alone can push the container over its limit. `POSTGRES_SHARED_BUFFERS`
(e.g. `512MB`) writes an explicit `shared_buffers` line into `postgres-data/postgresql.conf` on
every start; unset or empty restores the previous behaviour and removes that line again (lines
you added to the file yourself are never touched).

**For normal work with large documents of up to about 500 items, the default 4 GB container is
enough**, with `POSTGRES_SHARED_BUFFERS=512MB` and `JAVA_OPTS="-Xmx2g -Xms1g"`. One run, on a
MacBook with OrbStack, against the bigdoc fixture (a 500-item LiveDoc in a project with about
20000 further work items):

| Container memory limit | Settings | Result |
| :--------------------- | :------- | :----- |
| 4096 MB | `-Xmx2g -Xms1g`, `shared_buffers` 512MB | Passed, all 500 items returned on every repetition. Peak container memory 3772 MB of the 4096 limit. Boot 52 s. First open of the document 7.9 s, later opens 0.4 to 0.6 s. First save 10.9 s, later saves 0.2 to 0.7 s. List export of 6667 items 3.2 s warm, 26 s cold. |

**5000-item load tests.** A 5000-item LiveDoc is an extreme load test, not a normal document.
One run each, on a MacBook with OrbStack, opening one LiveDoc with 5000 items in a project with
about 20000 further work items, with `-Xms1g`:

| Container memory limit | Settings | Result |
| :--------------------- | :------- | :----- |
| 6144 MB | `-Xmx2g`, `shared_buffers` 512MB | Passed. Peak container memory 4488 MB. First open of the document 330 s, later opens about 10 s. |
| 4608 MB | same settings | No errors, but the run was cut off; first open of the document took 771 s. |
| 4096 MB | `-Xmx2g -Xms1g`, `shared_buffers` 512MB | Failed. The first open returned only 4800 items; the next two opens returned 0 items with HTTP 503. Container memory peaked at the 4096 MB limit, the kernel counted 3 OOM kills, and the JVM did not survive the workload. |
| 4096 MB and below | heap `-Xmx` 1.5g to 2.5g, `shared_buffers` 256MB to the default | OOM-killed. |
| 5120 MB |   | Not measured. |

These are single runs, not a benchmark: treat them as orientation, not as guarantees.
**Only for 5000-item load tests, size the container at 6144 MB**, for example:

```bash
docker run -d --name polarion --memory 6g \
  -e JAVA_OPTS="-Xmx2g -Xms1g" \
  -e POSTGRES_SHARED_BUFFERS=512MB \
  polarion:local
```

`polarionctl.sh` and the Compose files pass `POSTGRES_SHARED_BUFFERS` through from the host shell.
The Compose files also fix `mem_limit: 4g` and `JAVA_OPTS=-Xmx3g -Xms3g`; the 4 GB limit fits the
500-item sizing above, but for 5000-item load tests edit both (`6g`, `-Xmx2g -Xms1g`) or set them
in an override file.

### Polarion Copilot & SALT Licensing

[Polarion Copilot](https://docs.sw.siemens.com/en-US/doc/230235217/PL20251205943446859.polarion_help_sc.xid1465510/vzl6388042200012) (Content Validation, Similarity Analysis, Consistency Check and the Copilot API, Polarion 2512+) needs a Copilot add-on license, a Copilot seat per user, a connected LLM, and the feature switch. Everything except the LLM secret can be set from the container environment:

```yaml
services:
  polarion:
    image: ghcr.io/phillipboesger/polarion-docker:v2606
    environment:
      SALT_LICENSE_SERVER: "29000@salt.example.com"   # Siemens License Server with pln_copilot_c|n
      POLARION_COPILOT_ENABLED: "true"                 # com.siemens.polarion.copilot.enabled
      POLARION_COPILOT_USERS: "admin"                  # concurrentCopilotUser1=admin in license/users
      POLARION_RUNTIME_PROPERTIES: |                   # seeded into /.polarion/context.properties once
        copilot.model.gpt.provider=azure
        copilot.model.gpt.azureServiceUrl=https://<resource>.openai.azure.com/openai/deployments/gpt-4o
        copilot.model.gpt.azureApiKey=azureSecret
        copilot.default.model=gpt
```

Then, once, in Polarion (global scope):

1. **Store the API key** in *Administration → User Management → User Account Vault*: key `copilot.<provider>.<name>` (here `copilot.azure.azureSecret`), any user name, the API key as password. The vault is encrypted, so the image never handles the secret.
2. **Grant permissions**: *Polarion Copilot: Permission to USE* (and *USE API* for the REST/Java API) in *User Management → Permissions Management*. Global administrators already have them.
3. **Use it**: the sparkle icon in the top header opens the Copilot sidebars in the Work Item editor, Table view and Documents.

Notes:

- **LLM providers.** Azure is Polarion's only built-in provider. Other providers (OpenAI, Anthropic, local models) need a custom `ILlmProvider` OSGi bundle (see `com.siemens.polarion.example.llmprovider` in the Polarion SDK); mount it into `/opt/polarion/polarion/extensions/<name>/eclipse/plugins/` like any other [plugin](#plugin-development).
- **SALT ports.** Both the license manager port (default `29000`) and the `saltd` vendor-daemon port (default `29001`) must be reachable from the container. If the vendor port is not fixed with `VENDOR saltd saltd PORT=29001` in the server's license file, it changes on every server restart.
- **License version.** The SALT license must cover the Polarion version you run (e.g. feature version `2026.06` for 2606); otherwise every module is reported as "not present" and Polarion starts unactivated.
- **Shared license servers.** The image's default `license/users` file also assigns `admin` to named seats. On a SALT server shared with other Polarion installations, remove those lines (or prefer concurrent seats) so the container does not occupy named licenses other users depend on.
- **Check the result** in `/opt/polarion/data/logs/main/log4j-*.log` (`STATS:concurrentCopilotUser … limit:N`, `Reconfigured LLM registry with available models: [...]`). Every LLM request and response, with token counts, is logged to `log4j-ai-*.log`.

### External SVN Endpoints

After startup, Apache serves the bundled Subversion repository through two authenticated endpoints:

- `http://<host>/repo-local`: for SVN clients, scripts and plugins that log in with a Polarion user and that user's current Polarion password (`admin` / `admin` as long as the Polarion default is unchanged); which paths a user may read or write is still governed by the repository's access file. On 2512+ it answers once Polarion is up, because the user table is Polarion's.
- `http://<host>/repo`: Polarion's own internal endpoint. Don't point external clients at it.

`/repo` only knows Polarion's system user on every version: on 2410/2506 it checks the `passwd` file, which [since 21 R1](https://blogs.sw.siemens.com/polarion/polarion-alm-21-r1-whats-new-and-noteworthy/) only holds system secrets, on 2512+ the `polarion_internal.svnauthn` table. A user login there is rejected (Apache answers 500, `svn` reports errors such as `E175002`, or `E215004` *"no more credentials"*). `/repo-local` instead authenticates against the store Polarion's own login uses for user passwords:

| Polarion | `/repo-local` checks against |
| :------- | :--------------------------- |
| 2410, 2506 | `passwd_credentials` file in the SVN volume |
| 2512+ | `polarion_internal.userauthn` table (same database connection as `/repo`) |

## Development & Debugging

### Remote Debugging (JDWP)

The container exposes port **5005** for Java remote debugging.

1.  Ensure `JDWP_ENABLED` is `true` (it is by default in the `dev` profile; the `prod` profile turns it off unless you pass it explicitly, see [Configuration profiles](#configuration-profiles)).
2.  Connect your IDE (Eclipse, IntelliJ, VS Code) to `localhost:5005`.

Included `.vscode/launch.json` configuration:

```json
{
  "name": "Debug Polarion Container",
  "type": "java",
  "request": "attach",
  "hostName": "127.0.0.1",
  "port": 5005
}
```

### Mail Notifications (built-in Mailpit)

A [Mailpit](https://github.com/axllent/mailpit) mail catcher is **built into the image and runs by default**, so every Polarion notification mail is captured for inspection — no second container, no setup, no real mailbox. Polarion is a pure SMTP client; the built-in catcher plays the SMTP server.

Just start the container and open the catcher UI:

```bash
docker run -d --name polarion -p 80:80 -p 127.0.0.1:8025:8025 polarion:local
# open http://localhost:8025 to read captured mail
```

- The catcher listens for SMTP on `127.0.0.1:25` inside the container; the entrypoint auto-sets `announcer.smtp.host=127.0.0.1` and enables notifications.
- Publish `-p 127.0.0.1:8025:8025` to reach the web UI from the host (loopback only; use `0.0.0.0:8025:8025` only on a trusted network). `docker compose up -d` and `scripts/polarionctl.sh start` publish it on loopback for you.
- Trigger a notification in Polarion (e.g. assign a Work Item to a user that has an e-mail address; notification rules must be configured in the project), then read it at **http://localhost:8025**.

> Notifications are delivered on Polarion's notification cron, so a captured mail can take a short moment to appear.

**Want real mail instead?** Point Polarion at a real SMTP server with `SMTP_HOST` / `SMTP_PORT` (e.g. `host.docker.internal`) — the built-in catcher then steps aside automatically. To turn the catcher off entirely, set `MAILPIT_EMBEDDED=false`.

### Polarion Scripting (out of the box)

Polarion's Scripting engine is enabled by default — no extra configuration needed. `entrypoint.d/04-configure-properties.sh` writes the feature switches (engine, scheduled scripts, ad hoc servlet, monitor database, execution limits) into `polarion.properties` on every start, and `entrypoint.d/03-configure-script-monitor-db.sh` idempotently creates the PostgreSQL role and database `scripting` (`scripting` / `scripting`) the Script Monitor stores its history in.

What works immediately:

- **Script Monitor**: *Administration → Scripting* is usable right away. A script only shows up there once **Monitored** and **Logs Stored** are ticked for it in its script configuration.
- **Script logs**: everything a monitored script writes with `console.log` ends up in `/opt/polarion/data/logs/main/log4j-scripts-*.log`.
- **Scheduled scripts**: enabled (`com.siemens.polarion.scripting.scheduledScripts.enabled=true`).
- **Ad hoc execution**: the servlet at `/polarion/scripting` is enabled; it requires administrator credentials.
- **Outbound HTTP**: scripts may call `http://localhost` by default; widen it with `SCRIPTING_ALLOWED_HOSTS` on the first start, later in *Administration → Configuration Properties* (see [Environment Variables](#environment-variables)).

Limits and caveats (developer defaults):

- A single script may run **60 s**, all scripts together **120 s** per cycle; monitor history is kept **720 h** (30 days).
- There is **no step debugger** — develop scripts with `console.log` and the `log4j-scripts-*.log` files.
- The Script Monitor **history is lost with the container**: it lives in the container's own PostgreSQL, which is not a persisted volume. Scripts themselves are repository content and survive; the history rebuilds as monitored scripts run again.
- **Do not expose these defaults to an untrusted network.** The monitor database password is the fixed development default `scripting`, and in the `dev` profile the container's PostgreSQL accepts password logins from any address (`prod` listens on localhost only). The database (5433), JDWP debugger (5005) and Mailpit (8025) ports are published on `127.0.0.1` only, by the compose files, the `docker run` / `podman run` examples above and `scripts/polarionctl.sh` alike. `polarionctl.sh` reads `POLARION_DEBUG_BIND_HOST` (an IP address, default `127.0.0.1`) for these three ports; set it to `0.0.0.0` or a LAN address only when another machine must reach them. **Warning:** that exposes an unauthenticated Java debugger (arbitrary code execution in the container) and the PostgreSQL dev credentials to every host on that network. Do it only on a trusted network with a firewall in front, and never on a public or shared network. To publish them yourself, use `-p 5433:5433` / `-p 5005:5005` / `-p 8025:8025` explicitly, understanding that the same exposure follows. The HTTP port (80) is still published on all host interfaces; `POLARION_BIND_HOST` controls only the Apple `container` HTTP binding.
- Port 80 is published on all host interfaces too. With the default `admin` password, anyone who can reach it can run scripts through `/polarion/scripting` (`dev` profile; `prod` turns the servlet off).

### Graceful shutdown

On `SIGTERM`/`SIGINT`, `polarion_starter.sh` stops Polarion, Apache and PostgreSQL in that order via `pg_ctl -m fast stop`, instead of being SIGKILLed once Docker's grace period runs out. That ordered shutdown needs more than Docker's 10s default, so whatever stops the container needs to grant it:

- `scripts/polarionctl.sh stop` (and `start`, which stops any existing container before recreating it) already does this for you.
- `docker compose down` / `docker compose stop` — both compose files set `stop_grace_period: 120s`.
- A bare `docker run`/`podman run` — pass `--stop-timeout 120` at run time (see the examples above), or `docker stop -t 120 polarion` / `podman stop -t 120 polarion` when stopping it later.
- Apple `container` — `container stop --time 120 polarion`.

A container stopped without enough grace time SIGKILLs Postgres mid-write, which is what the stale-lock self-heal in `entrypoint.d/02-start-postgres.sh` cleans up on the next start — harmless, but avoidable.

### Container Shell Aliases

A few convenience aliases/functions are pre-installed for the `root` user and are available in any interactive shell session inside the container (e.g. `docker exec -it polarion bash`):

| Alias        | Effect                                                                                                                                                                                                                                                                                |
| :----------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `plnrestart` | Stops the Polarion service (waiting up to 2 minutes for a clean shutdown via `polstop`), clears workspace `.config` / `.metadata`, restarts the service, and tails `/var/log/polarion/polarion.log`. Useful after updating plugins in the `/opt/polarion/polarion/extensions` folder. |
| `polstop`    | Stops the Polarion service and waits (up to a 2 minute timeout) for the server PID file to disappear, printing progress and failing with a non-zero exit code on timeout. Used internally by `plnrestart`, but can also be called directly for a clean stop.                          |
| `plnmainlog` | Tails the current `log4j-20*.log` file under `/opt/polarion/data/logs/main/`.                                                                                                                                                                                                         |

### Plugin Development

For developing custom plugins with live reloading, refer to [PLUGIN-DEVELOPMENT.md](./PLUGIN-DEVELOPMENT.md).

### Apple `container` Workflow

If you are developing on Apple silicon with macOS 26 or later, see [docs/apple-container.md](./docs/apple-container.md) for the Apple `container` quickstart and the VS Code task reference.

Open [`polarion-docker.code-workspace`](./polarion-docker.code-workspace) in VS Code to get all tasks available in the task picker:

| Group     | Tasks                                                                             |
| :-------- | :-------------------------------------------------------------------------------- |
| Container | `Build Image` · `Start` · `Stop` · `System Start` · `Builder Start/Stop`          |
| Polarion  | `Logs` · `Error Logs` · `Redeploy Single` · `Redeploy All` · `Redeploy Preflight` |

#### Selecting which Polarion version to start

When you maintain several Polarion versions as separate local images (e.g. `polarion:2410`, `polarion:2512`), **Container: Start** prompts for the image to launch and starts the selected one. With a single Polarion image present it starts directly without prompting. The picker uses the recommended `augustocdias.tasks-shell-input` extension.

The same selection is available on the CLI via `POLARION_IMAGE`:

```bash
bash scripts/polarionctl.sh list-images          # show locally available Polarion images
POLARION_IMAGE=polarion:2512 bash scripts/polarionctl.sh start
```

### Automated Tests (CI)

Every PR runs [`.github/workflows/pr-checks.yml`](./.github/workflows/pr-checks.yml): hadolint/shellcheck/yamllint, `docker compose config` validation, and a dedicated **Timezone Auto-Detection** job that builds a small standalone test image (no licensed Polarion ZIP needed) and exercises `entrypoint.d/00-configure-timezone.sh` / `entrypoint.d/01-configure-postgres.sh` end-to-end — auto-detect, explicit override, malformed/hostile `TZ` input, PostgreSQL's `timezone`/`log_timezone` GUCs staying in sync (including on reverting to a previously-used zone), and `scripts/polarion-runtime-lib.sh`'s host-side detection fallback chain (symlink → `timedatectl` → `/etc/timezone`) — checking both glibc (`date`) and the JVM, since the two resolve timezone differently and have silently disagreed with each other before. A **Copilot & SALT Configuration** job sources the real `04-configure-properties.sh` and `06-configure-copilot.sh` against a throwaway SVN repository and license fixtures: SALT on/off, the Copilot switch, concurrent/named seats, rejected user IDs, and idempotent seeding of runtime properties that never overwrites existing keys — including the `scripting.httpClient.allowedHosts` seeding (default, `SCRIPTING_ALLOWED_HOSTS` override, explicit runtime property wins, rejected injection attempts, warning when a stored value overrides the variable). A **Polarion Scripting configuration** job runs the real `03-configure-script-monitor-db.sh` twice against a real PostgreSQL cluster (role/database creation, TCP password login, wrong password rejected, non-superuser) and asserts every scripting property is written exactly once on first and repeat starts. A **Configuration profiles** job exercises the real `00-load-profile.sh`, `polarion_starter.sh`, `01`/`02-configure-postgres.sh`, `04-configure-properties.sh`, `06-configure-java.sh`, `08-reset-admin-password.sh` and `polarionctl.sh` (against a mocked docker CLI): dev defaults identical with and without `POLARION_PROFILE`, every prod hardening value, the typo'd profile stopping the starter before any later script while other failures stay non-fatal, PostgreSQL localhost-only with restart idempotency and working internal connections, and `--profile` forwarding/rejection. A **Version Branch Drift Check** job runs `scripts/check-version-branch-drift.sh` against a fixture repository.

Every push to `main`/a version branch additionally runs [`.github/workflows/build-and-push.yml`](./.github/workflows/build-and-push.yml) against the real built image: JVM startup, PostgreSQL/Apache/JDWP reachability, the Polarion startup sequence, built-in Mailpit end-to-end, a Playwright UI smoke test, SMTP mail configuration, and the same timezone auto-detection/override checks re-run against the actual bundled JDK and the real PostgreSQL cluster — before anything is pushed to GHCR.

## 🖥️ Platform Support

- **macOS (Apple Silicon)**: Supported via Docker `--platform linux/amd64` and via Apple `container` on macOS 26+ using `--platform linux/amd64 --rosetta`.
- **macOS (Intel)**: Supported natively.
- **Windows (WSL2)**: Recommended for best performance.
- **Linux**: Native support.

## Troubleshooting

- **Common questions:** see the [FAQ](./docs/FAQ.md) (build and pull, start and access, data and shutdown, timezone).
- **Port Conflicts:** Ensure ports 80, 5005, and 5433 are free. The built-in Mailpit web UI is published on host port **8025** (loopback); SMTP is handled inside the container, so port 25 is not published unless you explicitly add `-p 25:25`.
- **Host port other than 80:** nothing to configure. An Apache filter (`config/baseurl.lua`) rewrites `http://localhost/` in JSON/HTML answers to the host and port of the request, so `-p 8080:80` just works (REST paging links, Polarion Apps, core plugins). IPv6 literal hosts (`[::1]`) are not supported by Polarion itself. Set `BASE_URL_REWRITE=false` to switch it off.
- **Memory:** This repo defaults Polarion to `4g` container RAM and a `3g` JVM heap so the process still has native headroom. Increase only if a specific workload requires it.
- **Apple `container` builder:** `bash scripts/polarionctl.sh build-image` starts the builder on demand with an `8g` cap and stops it again after the image build finishes.
- **Apple `container` first start:** A cold `linux/amd64` start on Apple silicon can spend multiple minutes in image unpacking before the container becomes visible or HTTP responds.
- **Access Denied:** If pulling `ghcr.io/...` fails, ensure you have requested and been granted access by the owner, or build locally (Option A).

## Polarion 2612: MCP server and Applications

The image enables the new 2612 features by default. `com.siemens.polarion.mcp.enabled` is set on every branch by `entrypoint.d/04-configure-properties.sh` at each start (older Polarion versions ignore it); `polarionapp.enabled` is seeded once on 2612+ only if it is not yet defined in `context.properties`, so a value changed later persists:

| Property | Purpose |
| :--- | :--- |
| `com.siemens.polarion.mcp.enabled=true` | Official MCP server at `http://localhost/polarion/mcp/` (authenticate as a Polarion user with a token) |
| `polarionapp.enabled=true` (global configuration property, seeded into `context.properties`; `POLARION_APPS_ENABLED=false` skips it) | Polarion Applications (navigation topic, sidebar, Work Item form panel); upload ZIPs in Global Administration → Applications |
| `com.siemens.polarion.rest.enabled=true` + `...restApiToken.enabled=true` | Already default; both features require REST with token authentication |

Polarion 2612 generates a random admin password at install time. `entrypoint.d/08-reset-admin-password.sh` resets it to the documented default `admin` at first start, only while the stored password still equals the generated one; a password changed in Polarion is never touched.

2612 is an Early Access build for testing only, not for production use.

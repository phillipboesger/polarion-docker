<div align="center">

# 🐳 Polarion Docker

**Siemens Polarion ALM in a container, configured and ready for development.**

Bring your installer ZIP, build once, and start a fully wired Polarion on macOS, Windows or Linux.

[![Build](https://github.com/phillipboesger/polarion-docker/actions/workflows/build-and-push.yml/badge.svg)](https://github.com/phillipboesger/polarion-docker/actions/workflows/build-and-push.yml)
[![PR Checks](https://github.com/phillipboesger/polarion-docker/actions/workflows/pr-checks.yml/badge.svg)](https://github.com/phillipboesger/polarion-docker/actions/workflows/pr-checks.yml)
[![Release](https://img.shields.io/github/v/release/phillipboesger/polarion-docker)](https://github.com/phillipboesger/polarion-docker/releases)
[![Polarion](https://img.shields.io/badge/Polarion-2410%20to%202612-009999)](#image-tags-and-versions)
[![License: MIT](https://img.shields.io/github/license/phillipboesger/polarion-docker)](./LICENSE)

[**Quick start**](#quick-start) ·
[**Features**](#features) ·
[**Configuration**](#configuration) ·
[**Documentation**](#documentation) ·
[**Website**](https://polarion-docker.boesger.com)

</div>

---

Installing Polarion by hand means setting up PostgreSQL, Apache, Subversion, mail and the JVM before you write your first line of plugin code. This repository does all of that for you and turns the official Linux installer into a self-configuring container image.

> [!IMPORTANT]
> This project contains **no Siemens software**. You need your own Polarion for Linux installer ZIP and, beyond the trial, your own license. It is an independent open-source project, not affiliated with or endorsed by Siemens. Polarion is a trademark of Siemens.

## Quick start

**You need:** Docker (or Apple `container` on macOS 26+), about 4 GB of memory for the container, and a Polarion for Linux ZIP such as `PolarionALM_2512.zip`.

```bash
git clone https://github.com/phillipboesger/polarion-docker.git
cd polarion-docker

# 1. Put your installer into data/
cp ~/Downloads/PolarionALM_2512.zip data/

# 2. Optional: add your license (without it, Polarion uses its trial/activation flow)
cp ~/Downloads/polarion.lic files/

# 3. Build and start
bash scripts/polarionctl.sh build-image
bash scripts/polarionctl.sh start
```

Then open **http://localhost/polarion/** (Apple `container`: port `8080`) and log in with `admin` / `admin`. The first start takes several minutes.

| Command | What it does |
| :--- | :--- |
| `bash scripts/polarionctl.sh logs` | Follow the Polarion log |
| `bash scripts/polarionctl.sh errors` | Follow errors and exceptions only |
| `bash scripts/polarionctl.sh stop` | Shut down cleanly and remove the container (volumes stay) |
| `bash scripts/polarionctl.sh backup` | Save repository and extensions to a file, also while Polarion runs |
| `bash scripts/polarionctl.sh upgrade polarion:2612` | Back up, then start your data with another version |

**No build, no clone:** the public base image contains everything except Polarion and installs your ZIP at the first start.

```bash
docker run -d --name polarion --platform linux/amd64 --memory 4g --stop-timeout 120 -p 80:80 \
  -v "$PWD/data:/installer:ro" -v polarion_repo:/data/svn -v polarion_extensions:/data/extensions \
  ghcr.io/phillipboesger/polarion-docker-base:21
```

Use the tag `17` for Polarion 2410 and 2506. Docker Compose, Podman and all options are in the [installation guide](./docs/installation.md).

## Features

| Feature | What you get |
| :--- | :--- |
| **APIs enabled** | REST API with Swagger UI and token auth, MCP server (2612+), permissive CORS for local development |
| **Scripting ready** | Scripting engine, scheduled scripts, `/polarion/scripting` servlet and Script Monitor, preconfigured |
| **Debuggable** | Remote JVM debugging on port 5005, stack traces in the UI, VS Code tasks and launch config |
| **Mail captured** | Built-in [Mailpit](https://github.com/axllent/mailpit) shows every notification on port 8025 |
| **SVN access** | Authenticated `/repo-local` endpoint for your SVN clients on every supported version |
| **Copilot and SALT** | Opt-in SALT licensing and Polarion Copilot through environment variables |
| **No setup chores** | Timezone detection, any host port, current Temurin JDK, clean workspace on every start |
| **Two profiles** | `dev` for your machine, `prod` for hardened defaults |

## What's inside

```mermaid
flowchart LR
    you(["You: browser, IDE, SVN client"])
    subgraph container["One container"]
        apache["Apache :80"] --> polarion["Polarion (Tomcat, JVM)"]
        polarion --> pg[("PostgreSQL :5433")]
        apache --> svn[("Subversion repository")]
        polarion --> svn
        polarion -- SMTP --> mail["Mailpit :8025"]
    end
    you -- HTTP --> apache
    you -- "JDWP :5005" --> polarion
```

The startup logic lives in small scripts under [`entrypoint.d/`](./entrypoint.d). Drop your own script in to [extend it](./docs/configuration.md#modular-customization) without rebuilding the image.

## Configuration

Set these as environment variables when the container is created:

| Variable | Purpose | Default |
| :--- | :--- | :--- |
| `JAVA_OPTS` | JVM heap and extra flags | `-Xmx3g -Xms3g` |
| `POLARION_PROFILE` | `dev` or `prod` | `dev` |
| `ALLOWED_HOSTS` | Allowed host headers | `localhost,127.0.0.1,0.0.0.0` |
| `BASE_URL` | Public URL behind a domain or reverse proxy | unset |
| `SMTP_HOST` | Use a real mail server instead of Mailpit | unset |
| `TZ` | Container timezone | auto-detected |

The [configuration reference](./docs/configuration.md) lists every variable, the preset `polarion.properties` values, Copilot and SALT setup, and sizing for large documents.

### Configuration profiles

`dev` is the default and is built for local work: debugger, Swagger UI, stack traces and Mailpit are on. `POLARION_PROFILE=prod` turns those off and keeps PostgreSQL on localhost. See [what each profile changes](./docs/configuration.md#configuration-profiles).

> [!WARNING]
> The defaults are for local development. Even `prod` is hardened, not production-ready: the container runs as root. Do not expose a `dev` container to an untrusted network, especially with the default `admin` password.

### Data volumes

Only the SVN repository (`/opt/polarion/data/svn`) and the extensions (`/opt/polarion/polarion/extensions`) survive removing the container. All versions share the volumes `polarion_repo` and `polarion_extensions` unless you [name them per version](./docs/installation.md#data-volumes).

## Image tags and versions

All versions are built from `main`. The image tag selects the Polarion version, `latest` is the newest one.

| Polarion | Image tag |
| :--- | :--- |
| 2612 | `v2612`, `latest` |
| 2606 | `v2606` |
| 2512 | `v2512` |
| 2506 | `v2506` |
| 2410 | `v2410` |

Pre-built images live at `ghcr.io/phillipboesger/polarion-docker`; they contain licensed Siemens software and are private to the maintainer, so build your own from your installer ZIP or use the [base image](./docs/installation.md#option-b-base-image-no-build). Patch tags, labels and the end-of-life policy are described in [versions](./docs/versions.md).

## Documentation

| Guide | Contents |
| :--- | :--- |
| [Installation](./docs/installation.md) | Docker, Podman, Apple `container`, Compose, base image, backup and upgrade |
| [Configuration](./docs/configuration.md) | Variables, profiles, properties, scripting, Copilot, SVN, sizing |
| [Development](./docs/development.md) | Debugging, mail, shell aliases, shutdown, CI tests |
| [Plugin development](./PLUGIN-DEVELOPMENT.md) | Redeploy and hot code replace from VS Code |
| [Apple `container`](./docs/apple-container.md) | Quickstart for Apple silicon |
| [Versions](./docs/versions.md) | Image tags, supported releases, how images are built |
| [FAQ](./docs/FAQ.md) | Common problems and their fixes |
| [Changelog](./CHANGELOG.md) | What changed, release by release |

## Contributing

Bug reports and pull requests are welcome. Open an [issue](https://github.com/phillipboesger/polarion-docker/issues) first for larger changes. Name branches `feat/…` or `fix/…`; names starting with `v` are reserved for Polarion versions and trigger image builds. New behaviour comes with a CI test and updated docs.

## License

The code in this repository is [MIT licensed](./LICENSE). Polarion itself is proprietary software under Siemens' license terms.

<div align="center">

Maintained by [Phillip Bösger](https://boesger.com) · Polarion articles at [polarion.boesger.com](https://polarion.boesger.com)

</div>

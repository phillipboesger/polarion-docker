[← README](../README.md)

# Installation

Every way to build and run the image: Docker, Podman, Apple `container`, Compose, the base image and the pre-built images.

- [Runtime Support](#runtime-support)
- [Option A: Local Build (Recommended)](#option-a-local-build-recommended)
- [Option B: Base image, no build](#option-b-base-image-no-build)
- [Option C: Pre-built Images](#option-c-pre-built-images)
- [Via Docker Compose](#via-docker-compose)
- [Data volumes](#data-volumes)
- [Backup, restore and upgrade](#backup-restore-and-upgrade)
- [Platform Support](#platform-support)

## Runtime Support

| Runtime           | Status                       | Notes                                                                                                                               |
| :---------------- | :--------------------------- | :---------------------------------------------------------------------------------------------------------------------------------- |
| Docker            | Primary                      | Supported for local development, Docker Compose, and CI publishing workflows.                                                       |
| Podman            | Secondary                    | Supported for local builds.                                                                                                         |
| Apple `container` | Local Apple silicon workflow | Supported for local macOS 26+ development through CLI commands and VS Code tasks. Docker Compose is not available for this runtime. |

There are three ways to use this project: build the image from your own installer ZIP (recommended for most users), let the public base image install your ZIP at its first start, or run the pre-built images, which are private to the maintainer.

## Option A: Local Build (Recommended)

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

    **Selecting a version when multiple ZIPs are present.** Pass `--build-arg POLARION_ZIP=<filename>` to install a specific archive and tag the image per version. The version in the file name also selects the JDK (17 for 2410 and 2506, 21 for newer versions):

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

    Polarion, Apache and PostgreSQL now shut down in order on SIGTERM (see [Graceful shutdown](development.md#graceful-shutdown) below); `--stop-timeout 120` above gives that room to finish instead of a `docker stop`/`podman stop` SIGKILLing after Docker's default 10s. `scripts/polarionctl.sh stop` and `start` already do this for you. For Apple `container`, pass the same grace period explicitly when stopping: `container stop --time 120 polarion`.

## Option B: Base image, no build

`ghcr.io/phillipboesger/polarion-docker-base` contains everything except Polarion: Ubuntu, Java, PostgreSQL, Apache, Subversion, Mailpit and the start scripts. The container installs Polarion from your ZIP at its first start.

| Tag | For |
| :--- | :--- |
| `21`, `latest` | Polarion 2512, 2606, 2612 |
| `17` | Polarion 2410, 2506 |

Put the installer ZIP, and optionally your license as `polarion.lic`, into a folder such as `data/` and start:

```bash
docker run -d \
  --name polarion \
  --platform linux/amd64 \
  --memory 4g \
  --stop-timeout 120 \
  -p 80:80 \
  -p 127.0.0.1:5433:5433 \
  -p 127.0.0.1:5005:5005 \
  -e TZ="$(readlink /etc/localtime | sed 's#.*zoneinfo/##')" \
  -v "$PWD/data:/installer:ro" \
  -v polarion_repo:/data/svn \
  -v polarion_extensions:/data/extensions \
  ghcr.io/phillipboesger/polarion-docker-base:21
```

- **The volumes go to `/data/svn` and `/data/extensions`**, not to the paths below `/opt/polarion` that the other options use. The volumes themselves are the same, so you can switch between the options.
- With several ZIPs in the folder, choose one with `-e POLARION_ZIP=PolarionALM_2612.zip`.
- The installation adds a few minutes and happens once per container. A restart keeps it; a new container installs again and finds your data in the volumes.
- If the installation itself is interrupted, remove the container and start a new one. Your data is not touched before the installation has finished.
- If the container ends right away, `docker logs polarion` says what is missing.

If you create containers often, bake Polarion into your own image instead. It needs no clone of this repository, only a folder with this `Dockerfile` and your ZIP in `data/`:

```dockerfile
FROM ghcr.io/phillipboesger/polarion-docker-base:21
RUN --mount=type=bind,source=./data/,target=/installer/ bash image/install-polarion.sh /installer
```

The result behaves like an image from Option A, including its volume paths. Do not publish it: it contains Polarion.

## Option C: Pre-built Images

Pre-built images are hosted on the GitHub Container Registry (`ghcr.io/phillipboesger/polarion-docker`). They contain licensed Siemens software and are **private to the maintainer**; build your own from your installer ZIP ([Option A](#option-a-local-build-recommended)).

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

## Via Docker Compose

A `docker-compose.yml` is included for convenience.

Note: Docker Compose files in this repository are Docker-only. Apple `container` support is provided through direct CLI commands and the VS Code tasks documented in [docs/apple-container.md](./apple-container.md).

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

## Data volumes

Only the SVN repository (`/opt/polarion/data/svn`) and the extensions (`/opt/polarion/polarion/extensions`) live in named volumes and survive `docker rm`. By default `scripts/polarionctl.sh`, the VS Code tasks and the examples above use `polarion_repo` and `polarion_extensions` for every Polarion version. The Compose files use the same two named volumes, and `POLARION_DATA_VOLUME` / `POLARION_EXTENSIONS_VOLUME` select other names for them (`docker compose down -v` deletes them). To keep versions apart, pick your own names, e.g. `POLARION_DATA_VOLUME=polarion_repo_v2506 POLARION_EXTENSIONS_VOLUME=polarion_extensions_v2506 bash scripts/polarionctl.sh start`, or different `-v` names with `docker run`.

Compose files from before this change had no volumes, so their data lives only inside the container. `docker compose up` with the new files recreates the container and **that data is gone**. Move it into the volumes first (the archives keep the file owners, and stay as a backup):

```bash
docker compose stop
docker cp polarion:/opt/polarion/data/svn - > svn.tar
docker cp polarion:/opt/polarion/polarion/extensions - > extensions.tar
docker run --rm -v polarion_repo:/svn -v "$PWD:/backup" ubuntu:24.04 tar -x --numeric-owner -C / -f /backup/svn.tar
docker run --rm -v polarion_extensions:/extensions -v "$PWD:/backup" ubuntu:24.04 tar -x --numeric-owner -C / -f /backup/extensions.tar
docker compose up -d
```

If `polarion_repo` already exists because you also use `scripts/polarionctl.sh`, choose other volume names here and set `POLARION_DATA_VOLUME` / `POLARION_EXTENSIONS_VOLUME` to them, otherwise the two repositories get mixed.

When versions share the volumes, keep in mind that extensions are built for one Polarion version (2606 needs Jakarta builds), so the shared extensions volume must hold builds that fit the version you start. The container records its Polarion version in the SVN volume and logs a note when the volume was last used by a different version.

## Backup, restore and upgrade

```bash
bash scripts/polarionctl.sh backup                     # writes backups/<volume>-<date>.tar.gz
bash scripts/polarionctl.sh stop
bash scripts/polarionctl.sh restore backups/<file>     # --replace overwrites volumes with data
bash scripts/polarionctl.sh start
bash scripts/polarionctl.sh upgrade polarion:2612      # stop, back up, start with the new image
bash scripts/polarionctl.sh reindex                    # rebuild the index of the running container
```

- A backup holds the SVN repository and the extensions, the same data that survives `docker rm`. Polarion can keep running: `svnadmin hotcopy` copies a consistent state.
- **Not in the backup:** the PostgreSQL data. The index is rebuilt at the next start. On 2512 and newer it also holds the user passwords, which are back to their initial values in every new container, with or without a backup.
- The archive contains password hashes and all project data. It is only readable by you; keep it that way.
- `restore` refuses to run while the container exists, and leaves volumes with data alone unless you pass `--replace`.
- `upgrade` stops Polarion, backs up and starts the new image. If the backup fails, the old container is only stopped and can be started again. Polarion opens the repository of an older version, but extensions have to fit the new one. To go back, `stop`, `restore <file> --replace` and `start` with the old image.
- Both need free space for one more copy of the repository in Docker's own storage.
- `POLARION_IMAGE`, `POLARION_DATA_VOLUME` and `POLARION_EXTENSIONS_VOLUME` apply here as well. The image only provides the tools, so any local Polarion image works.

## Platform Support

- **macOS (Apple Silicon)**: Supported via Docker `--platform linux/amd64` and via Apple `container` on macOS 26+ using `--platform linux/amd64 --rosetta`.
- **macOS (Intel)**: Supported natively.
- **Windows (WSL2)**: Recommended for best performance.
- **Linux**: Native support.

[← README](../README.md)

# Upgrading to 2.0

2.0 builds every Polarion version from one branch and adds a base image that needs no build. Image tags, ports, volumes of `scripts/polarionctl.sh` and environment variables keep their names. Check the rows that apply to you:

| If you | then |
| :--- | :--- |
| run a pre-built image with `docker run` or `polarionctl.sh` | nothing to do, `v2410` to `v2612` and `latest` stay |
| **use Docker Compose** | **[save your data first](#docker-compose-save-your-data-first)** |
| build from a branch `v<NNNN>` | [switch to `main`](#builds-from-a-version-branch) |
| set `POLARION_PROFILE=prod` | [read the start log once](#prod-profile) |
| maintain a fork that builds images | [adapt the workflow](#forks) |

## Docker Compose: save your data first

The old Compose files had no volumes for the SVN repository and the extensions. The data is only in the container, and the first `docker compose up` with the new files deletes it.

Do this **before** you run `up`, `down` or `pull` with 2.0: follow [Data volumes](installation.md#data-volumes). It takes six commands and leaves two archives as a backup.

From then on `docker compose down` keeps your data. `docker compose down -v` still deletes it.

## Builds from a version branch

Use `main` for every version. The name of the ZIP selects the JDK:

```bash
git switch main && git pull
docker build --platform linux/amd64 \
  --build-arg POLARION_ZIP=PolarionALM_2506.2611_linux.zip -t polarion:2506 .
```

Your changes on a version branch need to move to `main`. See [versions](versions.md#coming-from-the-version-branches).

## prod profile

With `POLARION_PROFILE=prod` a failed startup step now stops the container with exit code 1. Before, it logged a warning and Polarion started half configured. If your container stops after the update, `docker logs` names the step, for example because of an invalid `POSTGRES_SHARED_BUFFERS`.

Script Monitor and Copilot seats are optional and still only warn. The `dev` profile has not changed.

## Forks

- The build workflow reads `polarion-versions.conf` instead of the branch name. A push to a branch `v<NNNN>` no longer builds an image.
- Dispatch `build-and-push.yml` with `versions` (`all`, `latest` or `2606,2512`). Only runs on `main` publish.
- Installers are found by the names Siemens uses, such as `PolarionALM_2606.2611_linux.zip`, and by the short form `PolarionALM_2606.zip`.

## Try the base image

If you only built the image because there was no other way: [`polarion-docker-base`](installation.md#option-b-base-image-no-build) installs Polarion from your ZIP at the first start.

## Going back

Back up with `bash scripts/polarionctl.sh backup` before you update. 2.0 does not change the format of the data in the volumes, so an image built before 2.0 with the same Polarion version starts with the same volumes.

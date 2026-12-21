[← README](../README.md)

# Versions and image tags

Every supported Polarion version is built from the `main` branch. You choose the version with the image tag, or with the installer ZIP when you build yourself.

- [Image tags](#image-tags)
- [Supported versions](#supported-versions)
- [Building a specific version](#building-a-specific-version)
- [How images are built](#how-images-are-built)
- [Coming from the version branches](#coming-from-the-version-branches)

## Image tags

| Tag | What you get |
| :--- | :--- |
| `v2606` | Polarion 2606 with the newest Siemens patch available. Also published as `polarion-v2606`. |
| `v2606.2611` | Polarion 2606 with exactly the Siemens patch 2611 (November 2026), if that patch was built. |
| `latest`, `main` | The newest Polarion version. |

All tags float: a new build moves them to the newest image. Pull to update:

```bash
docker run --pull=always ghcr.io/phillipboesger/polarion-docker:v2512
```

A running container stays on the image it was started from. Its labels say which build that is:

```bash
docker ps --format '{{.Names}}\t{{.Image}}\t{{.Label "polarion.build"}}'
docker inspect --format '{{json .Config.Labels}}' ghcr.io/phillipboesger/polarion-docker:v2512
```

| Label | Example | Meaning |
| :--- | :--- | :--- |
| `polarion.version` | `v2512` | Polarion version |
| `polarion.patch` | `2611` | Siemens patch, empty for the initial release |
| `polarion.build` | `v2512-260728-d0450b0` | Version, build date (UTC) and commit |
| `polarion.zip` | `PolarionALM_2512.2611_linux.zip` | Siemens archive the image was built from |
| `polarion.zip.sha256` | | Checksum of that archive |
| `polarion.jdk` | `21` | JDK major version |

Images you build locally are tagged `polarion:<NNNN>` (no `v`) plus `polarion:local`.

## Supported versions

Siemens supports a Polarion version for about two years, and this repository follows that. [`polarion-versions.conf`](../polarion-versions.conf) is the list the builds use:

| Polarion | JDK | Status |
| :--- | :--- | :--- |
| 2612 | 21 | supported, published as `latest` |
| 2606 | 21 | supported |
| 2512 | 21 | supported |
| 2506 | 17 | supported |
| 2410 | 17 | supported |
| 2404 | 17 | archived, see the tag `eol/v2404` |

An archived version keeps its last published image tag. It is no longer rebuilt, so it gets no new Ubuntu, Java or Polarion patches.

## Building a specific version

Put the Siemens ZIP into `data/` and name it. The version in the file name also selects the JDK:

```bash
docker build --platform linux/amd64 \
  --build-arg POLARION_ZIP=PolarionALM_2506.2611_linux.zip \
  -t polarion:2506 .
```

With Compose: `POLARION_ZIP=PolarionALM_2506.2611_linux.zip docker compose -f docker-compose.dev.yml build`.

`--build-arg JDK_MAJOR_VERSION=17` overrides the JDK. If you leave out `POLARION_ZIP` and the only ZIP in `data/` needs another JDK than the newest version, the build stops and tells you which argument to add.

## How images are built

[`build-and-push.yml`](../.github/workflows/build-and-push.yml) builds each version in its own job, runs the tests on the finished image and pushes exactly that image. It runs when something that ends up in the image changes on `main`, and by hand: **Actions → Build and Push Docker Image → Run workflow**, with `versions` set to `all`, `latest` or a list like `2606,2512`. Runs from another branch, or with `publish` switched off, test the images without publishing them.

For every version the newest installer in the maintainer's private storage is used: the highest Siemens patch wins.

The base image without Polarion comes from [`base-image.yml`](../.github/workflows/base-image.yml), one image per JDK (`17`, `21`). That workflow has no access to the installers and checks every layer for Polarion files. `build-and-push.yml` calls it to publish, after it has tested the installation at the first start with the same commit.

To add a Polarion version, add its line at the top of `polarion-versions.conf` and update the table above. To retire one, change `supported` to `archived`.

## Coming from the version branches

Before 2.0 every Polarion version had its own branch (`v2410`, `v2506`, and so on). Those branches are no longer needed (everything else that changed is in [Upgrading to 2.0](migration-2.0.md)):

- **Images:** nothing changes, the tags `v2410` to `v2612` stay.
- **Local builds:** use `main` for every version and pass `POLARION_ZIP`. The JDK follows from it, so 2410 and 2506 need no separate branch.
- **Own changes on a version branch:** move them to `main`. Version differences belong in `polarion-versions.conf` or in a check inside the script that needs it.

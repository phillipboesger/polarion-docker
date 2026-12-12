[← README](../README.md)

# Versions and image tags

One branch per Polarion version, and what each image tag means.

- [Image tags and versions](#image-tags-and-versions)
- [Supported versions](#supported-versions)

## Image tags and versions

Each Polarion version lives on its own branch, and that branch name drives everything else (a manual **Run workflow** can override it with the `version` input):

| Branch  | Installer archive          | Published image tags      |
| :------ | :------------------------- | :------------------------ |
| `v2612` | `PolarionALM_2612.zip`     | `v2612`, `polarion-v2612` |
| `v2606` | `PolarionALM_2606.zip`     | `v2606`, `polarion-v2606` |
| `v2512` | `PolarionALM_2512.zip`     | `v2512`, `polarion-v2512` |
| `v2506` | `PolarionALM_2506.zip`     | `v2506`, `polarion-v2506` |
| `v2410` | `PolarionALM_2410.zip`     | `v2410`, `polarion-v2410` |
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

## Supported versions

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

**Keeping the version branches in sync.** Every version branch is `main` plus a short, explicit list of version-specific differences (JDK major version, startup fixes a particular Polarion release needs), kept in that branch's `.github/version-branch-overrides`. Everything else, features and docs included, must match `main`. To sync, merge `main` into a `sync/vNNNN-<date>` branch, keep only what the overrides file allows, and open a PR into `vNNNN`; a permanent new difference goes into the overrides file in the same PR. The [Version Branch Drift](../.github/workflows/version-branch-drift.yml) workflow compares every version branch's content with `main` on each push to `main` and weekly: unsynced changes younger than 14 days are warnings, older ones fail the run. It compares content rather than git history because PRs are squash-merged, so ancestry can't show what a branch already has.

`v2404` predated the `POLARION_ZIP` refactor, had no multi-arch (Apple silicon) support and no Mailpit catcher, and had not been touched since 2026-03-04 — declared EOL and archived per [#77](https://github.com/phillipboesger/polarion-docker/issues/77).

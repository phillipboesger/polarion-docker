---
paths:
  - ".github/**"
  - "polarion-versions.conf"
  - "scripts/ci/**"
  - "scripts/download_polarion_zip.py"
  - "scripts/tests/**"
  - "Dockerfile"
  - "CHANGELOG.md"
---
# Versions, image tags, CI

- **One branch.** `main` builds every Polarion version. `polarion-versions.conf` (version, JDK major, `supported`/`archived`, newest first) is the only place that lists them; user-facing copy in `docs/versions.md` and `README.md`.
- **Version differences** go into `polarion-versions.conf` or into a runtime check in the script that needs it (as `08-reset-admin-password.sh` does for 2612+), never into a branch.
- **`build-and-push.yml`**: a push to `main` that touches image content builds all supported versions; `workflow_dispatch` takes `versions` (`all`, `latest`, `2606,2512`) and `publish`. External automation (weekly rebuild, new installer in the Drive folder) dispatches it with `versions`, so keep that input. Only runs on `main` publish. Verify a branch with `gh workflow run build-and-push.yml --ref <branch> -f versions=all -f publish=false`, also after a change of `scripts/tests/image/**` (no push trigger). Never re-run an old run, start a new one.
- **`base-image.yml`** builds and publishes `polarion-docker-base:<jdk>`, without any access to the installers. Its real installation test runs in `build-and-push.yml` (job `base-image-first-start`), the only workflow with the Drive secret, and it runs once per base image JDK, with the newest supported Polarion version of that JDK; that workflow calls it to publish after the test (`publish-base-image`), a dispatch of `base-image.yml` only tests.
- **Tags**: `v<NNNN>` and `polarion-v<NNNN>` float, `v<NNNN>.<patch>` names the Siemens patch, `latest`/`main` is the first line of the versions file. Provenance is in the `polarion.*` labels. Local builds are `polarion:<NNNN>` plus `polarion:local`.
- **No second build**: the workflow pushes the image it tested, and there is no layer cache between runs (stale JDK/apt packages).
- **Tests are scripts** under `scripts/tests/`, called by the workflows, runnable from the repository root. `scripts/tests/image/` needs a built `polarion:test`. No inline test code in YAML.
- Git tags for releases have no `v` prefix (`2.0.0`), `v<NNNN>` means a Polarion version everywhere.

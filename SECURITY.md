# Security

## Reporting a vulnerability

Please do not open a public issue. Use [**Report a vulnerability**](https://github.com/phillipboesger/polarion-docker/security/advisories/new) on the Security tab. Include the image tag or commit and the steps to reproduce.

This is a one-person project. I answer as soon as I can, without a guaranteed response time.

## What belongs here

The Dockerfile, the startup scripts, the helper scripts and the workflows of this repository. Vulnerabilities in Polarion itself go to [Siemens ProductCERT](https://www.siemens.com/cert).

## Supported versions

Fixes land on `main` and in the images of all [supported Polarion versions](docs/versions.md#supported-versions). Images of archived versions are not rebuilt.

## Known by design

- The default profile `dev` is for local work: the debugger port, default database passwords and Swagger UI are on. Do not expose it to a network. `POLARION_PROFILE=prod` turns these down, but is [not a complete hardening](docs/configuration.md#configuration-profiles).
- The container runs as root.

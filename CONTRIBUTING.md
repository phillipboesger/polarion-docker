# Contributing

Bug reports, fixes and documentation improvements are welcome. For a larger change, open an issue first so we can agree on the approach.

## Rules

- **Never commit anything from Siemens**: no installer, no extracted files, no license. `data/` is ignored by Git for that reason.
- Branch off `main` and open a pull request against it. `main` builds all Polarion versions, there are no version branches. Names starting with `v` are reserved for image tags.
- New behaviour needs a test in `scripts/tests/` and an entry under the topmost version in [`CHANGELOG.md`](CHANGELOG.md).
- `base.url` stays `http://localhost` by default, and the image runs as root on purpose.

## Checking a change

You need Docker with BuildKit. The tests build small images and need no Polarion installer:

```bash
shellcheck --shell=bash --exclude=SC1091,SC2039 -S error entrypoint.d/*.sh $(git ls-files 'scripts/*.sh') polarion_starter.sh
bash scripts/tests/<job>/<nn>-<name>.sh
```

Your pull request runs the same checks. The tests in `scripts/tests/image/` and the installation test of the base image only run in this repository, because they need the maintainer's installer. If you have your own ZIP, build the image and say in the pull request which version you tried.

How the image works is described in [development](docs/development.md) and [configuration](docs/configuration.md).

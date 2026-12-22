# Changelog

Notable changes to this repository, in [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
style.

**Releases** describe the state of this repository: Dockerfile, scripts, workflows. Since 2.0.0 they
follow [Semantic Versioning](https://semver.org), older ones are named after their date. The Git tag
is the version without `v` (`2.0.0`), because `v<NNNN>` always means a Polarion version. Image tags
are independent of releases, see [versions](docs/versions.md).

To cut a release: replace "Unreleased" in the topmost heading with the date, merge that to `main`, then

```bash
git tag 2.0.0 && git push origin 2.0.0
gh release create 2.0.0 --title 2.0.0 --notes-file <(awk -v v='## [2.0.0]' 'index($0,v)==1{f=1;next} f&&/^## \[/{exit} f' CHANGELOG.md)
```

## [Unreleased]

### Changed

- The plugin development guide moved from `PLUGIN-DEVELOPMENT.md` to `docs/plugin-development.md`.
- The base image installation test runs for every JDK of the base image (today 2612 on JDK 21 and 2506 on JDK 17), not only for the newest Polarion version. Before, the `:17` base image was published without a real installation test.
- The restart check of that test waits up to two more minutes for SVN, which can answer 503 right after Polarion's web UI is back.

### Fixed

- Publishing retries a push up to five times, because GHCR can reject parallel pushes of shared layers with `unknown blob`.

## [2.0.0] - 2026-12-21

Coming from an older state? Read [Upgrading to 2.0](docs/migration-2.0.md) first, above all if you use Docker Compose.

### Added

- All Polarion versions are built from `main`. `polarion-versions.conf` lists them with their JDK, and
  one workflow builds, tests and publishes them. The image tags stay (`v2410` to `v2612`, `latest`);
  the version branches are no longer needed. See "Coming from the version branches" in
  `docs/versions.md`.
- A public base image, `ghcr.io/phillipboesger/polarion-docker-base`, with everything except Polarion.
  It installs Polarion from your own ZIP at the first start, no build needed. See "Option B" in
  `docs/installation.md`.
- `polarionctl.sh backup`, `restore`, `upgrade` and `reindex`.
- Tags for the Siemens patch level, e.g. `v2606.2611`, and the labels `polarion.patch`,
  `polarion.zip.sha256` and `polarion.jdk`.
- A local build picks the JDK from the name of the installer ZIP (17 for 2410 and 2506, 21 for newer
  versions). `JDK_MAJOR_VERSION` still overrides it. Siemens' own file names, such as
  `PolarionALM_2606.2611_linux.zip`, work everywhere.

### Fixed

- Every version, not only 2410, recovers from a stale Apache PID file and keeps the rest of a
  `config.sh` line when the biased-locking flags are removed.
- Compose keeps the Polarion data: both Compose files now mount the named volumes `polarion_repo` and
  `polarion_extensions`, the same ones `scripts/polarionctl.sh` uses. Before, `docker compose down`
  or a recreate deleted the SVN repository and the extensions. `POLARION_DATA_VOLUME` and
  `POLARION_EXTENSIONS_VOLUME` select other names. **If you run Compose today, copy your data out
  before you recreate the container** (see "Data volumes" in `docs/installation.md`).
- Published images contain current packages: the CI layer cache could keep Ubuntu, Java and Mailpit
  layers for weeks, so it is gone.
- Polarion 2612 is no longer documented as an Early Access build.

### Security

- The image build checks the SHA-256 of the downloaded JDK and Mailpit archives and stops on a
  mismatch.
- Dependabot watches the GitHub Actions and the base image; all actions are on their current major
  versions.

### Changed

- With `POLARION_PROFILE=prod` a failed startup step stops the container instead of leaving a
  half-configured server running. `dev` still only warns.
  Script Monitor and Copilot seats are optional and only warn.
- The published Polarion image is the one that was tested, not a second build of the same commit.
- CI tests are scripts under `scripts/tests/` and can be run locally.
- Project site: the hero stack floats with light pulses, steps and sections animate on scroll, and the four closing blocks are one compact band with a one-row footer.
- The website (`docs/index.html`) has a new design: an isometric layer view, a Docker / OrbStack /
  Apple Container switch and the header and footer shared with the sister sites. Commands and claims
  on the page were corrected against the repository: Ubuntu 24.04 base image,
  `bash scripts/polarionctl.sh`, the real VS Code task and launch configuration names, and plugin
  redeploy restarting the Polarion service.
- The README is now a short landing page (quick start, features, architecture diagram, essential
  settings). The reference material moved to `docs/installation.md`, `docs/configuration.md`,
  `docs/development.md` and `docs/versions.md`. Stale statements were corrected along the way
  (URL rewriting, hostname and port handling, image tag table).

## [2026-12-11]

### Added

- `POSTGRES_SHARED_BUFFERS` (e.g. `512MB`) sets the bundled PostgreSQL's `shared_buffers`
  explicitly, for containers whose memory limit is smaller than the Docker VM's RAM: Polarion
  otherwise writes about 15% of the build machine's RAM at image build (2398 MB on a 16 GB VM),
  regardless of the container limit, which can crowd a small container into an OOM kill. The
  value is written as one marked line at the end of `postgres-data/postgresql.conf` on every
  start (the same rebuild-on-start pattern as the `JAVA_OPTS` line in `config.sh`), so
  PostgreSQL uses the last occurrence: unsetting or emptying the variable removes the line
  again on the next start, and `shared_buffers` lines without the marker (your own edits) are
  never touched. The format is a number without leading zero plus `kB`/`MB`/`GB` (at least `128kB`); anything else is reported as a failed
  start step and leaves `shared_buffers` as it is (an override from an earlier valid start stays in
  place). Wired into `docker-compose.yml` and `docker-compose.dev.yml` as bare pass-through,
  like `TZ`, and forwarded by `polarionctl.sh` when set. Documented in the README's new "Small instances and large documents" section,
  with measurements (one run each, MacBook/OrbStack): the 4 GB default with `POSTGRES_SHARED_BUFFERS=512MB`
  and `-Xmx2g -Xms1g` handles a 500-item LiveDoc (peak 3772 MB of the 4096 limit, all items
  returned, no errors), while a 5000-item LiveDoc open failed at a 4096 MB limit (memory peaked at
  the limit, 3 kernel OOM kills, HTTP 503s) and passed only at 6144 MB (peak 4488 MB), so the
  README now recommends 4 GB for about 500 items and 6144 MB only as the 5000-item load-test
  size. Covered by the new `postgres-shared-buffers-tests` CI job.

## [2026-12-06]

### Security

- `scripts/polarionctl.sh start` on Docker no longer publishes the PostgreSQL (5433), JDWP
  debugger (5005) and Mailpit web UI (8025) ports on all host interfaces. They are bound to
  `127.0.0.1` by default, so the unauthenticated debugger and the documented dev database
  credentials are no longer reachable from the LAN. The new `POLARION_DEBUG_BIND_HOST` variable
  (default `127.0.0.1`) sets the address for those three ports on Docker and Apple `container`;
  set `0.0.0.0` to opt back in to network exposure. The HTTP port is unchanged (still all
  interfaces on Docker; `POLARION_BIND_HOST` on Apple `container`). The README, Apple
  `container` guide and examples in `docs/index.html` publish these ports on `127.0.0.1` too.
  Covered by a new `debug-port-bind-tests` CI job.
  - Existing containers keep their old bindings across restarts: recreate them
    (`polarionctl.sh start`) to apply the new default.
  - Apple `container`: `POLARION_BIND_HOST=0.0.0.0` (set by the repository's VS Code tasks) used
    to expose these three ports too; it now needs `POLARION_DEBUG_BIND_HOST`.
  - Docker Engine on Linux before 28.0.0 may still let hosts on the same network segment reach
    loopback-published ports; update the engine on shared networks.

### Added

- `JAVA_OPTS` passes further JVM flags to Polarion: `-XX:`, `-Xss`, `-Xlog:` and `-D` entries are appended in one marked line at the end of `config.sh`, rebuilt on every start. They win over shipped flags (the JVM uses the last occurrence), a flag removed from `JAVA_OPTS` is gone on the next start, and manual `config.sh` edits are not touched. Other entries (quotes, `$`, `;`, `|`, `*`, `-agentlib`, `-javaagent`, `-XX:Flags`, `-XX:VMOptionsFile`, `-XX:OnError`, `-XX:OnOutOfMemoryError`, ...) are skipped with a warning. The raw `JAVA_OPTS` value is no longer logged and `-D` values are hidden (Polarion's own start script still prints the process list, so keep secrets out of `JAVA_OPTS`). Covered by the new `jvm-flag-tests` CI job.

## [2026-12-04]

### Added

- Configuration profiles `dev` (default) and `prod`, selected with `POLARION_PROFILE`
  (`docker run -e POLARION_PROFILE=prod`, bare Compose pass-through, or
  `scripts/polarionctl.sh start --profile prod`): `prod` hardens the dev-friendly defaults
  in one switch. JDWP remote debugging off, Swagger UI and UI stack traces off, the ad hoc
  `/polarion/scripting` servlet off, script execution limits 10 s / 10 s (was 60 s / 120 s),
  Script Monitor history 168 h (was 720 h), the wildcard REST/Tomcat CORS lines not written
  at all, PostgreSQL listening on localhost only (no `host all all 0.0.0.0/0 md5` rule;
  Polarion and the Script Monitor keep working via localhost:5433), the built-in Mailpit
  catcher off (an explicit `SMTP_HOST` is still configured), and on Polarion 2612+ the
  generated admin password kept instead of reset to `admin`
  (`POLARION_RESET_ADMIN_PASSWORD=false|true` overrides). Unset or empty means `dev`, which
  behaves exactly as before; any other value stops the container before anything is
  configured (`entrypoint.d/00-load-profile.sh` names the valid values,
  `polarion_starter.sh` exits before any later entrypoint script runs, and `polarionctl.sh`
  rejects it before docker is called). An explicitly passed setting
  (`JDWP_ENABLED`, `MAILPIT_EMBEDDED`, `SMTP_HOST`, `POLARION_RESET_ADMIN_PASSWORD`) always
  beats the profile. REST API, token auth, MCP, scripting engine, scheduled scripts and the
  monitor database are unchanged in both profiles. Note: `prod` is hardened, not
  production-ready (root user, default database passwords, PostgreSQL data lost on
  `docker rm`); settings already stored on a reused repository volume (Configuration
  Properties) are not changed by a profile. Compose files now pass `SMTP_HOST`, `SMTP_PORT` and `MAILPIT_EMBEDDED` through from the host
  shell or `.env`: values set there, ignored before, now take effect (mail may reach a real
  server). Covered by a new `profile-tests` CI job; README
  has a new "Configuration profiles" section.
- Polarion Scripting is fully usable out of the box: the entrypoint idempotently creates the
  PostgreSQL role and database `scripting` (`scripting` / `scripting`) for the Script Monitor
  (Administration → Scripting; new `entrypoint.d/03-configure-script-monitor-db.sh`), and
  `polarion.properties` enables the scripting engine, scheduled scripts and the ad hoc
  `/polarion/scripting` servlet with developer execution limits (60 s per script, 120 s total,
  720 h history retention). Outbound HTTP for scripts defaults to `http://localhost`,
  extendable via `SCRIPTING_ALLOWED_HOSTS` — a repository Configuration Property
  (`scripting.httpClient.allowedHosts`), seeded without ever overwriting an existing value,
  with line break/`;` injection attempts rejected; because it is seeded only once, a later
  differing value just logs a warning. Known limits: no step debugger, monitor
  history is lost with the container, and the database password is the documented dev default:
  compose publishes port 5433 on loopback, but `docker run -p 5433:5433` and `polarionctl.sh`
  on Docker expose it on all host interfaces. Covered by a new `scripting-tests` CI job and extended
  Copilot/seeding tests; README has a new "Polarion Scripting (out of the box)" section.

### Changed

- Polarion 2612 is released: the README no longer calls `v2612` early access. The released Linux ZIP is byte-identical to the EA build already used (3.26.12), so no image rebuild is needed.

## [2026-11-27]

### Fixed

- Per-request base URL did not rewrite proxied Polarion answers (REST `links`): `polarion.conf`'s DEFLATE
  `<Location>` replaced the filter, and Polarion gzips REST JSON. The filter now loads as
  `zz-polarion-baseurl.conf`, chains in front of DEFLATE and stops the backend from gzipping.
- Polarion Apps (GWT-RPC clients) on a host port other than 80 lost the port: their answers also carry
  the bare string value `"http://localhost"` (no trailing slash), which the base URL filter only
  rewrote with a trailing slash. The filter now replaces the exact quoted bare value too, chunk-boundary safe.

## [2026-11-21]

### Added

- Per-request base URL: an Apache `mod_lua` output filter (`config/baseurl.lua`) rewrites Polarion's fixed
  `http://localhost/` in JSON/HTML answers to the host:port of the request, so any published host port
  works without extra parameters (REST links, Polarion Apps, core plugins). `base.url` stays
  `http://localhost`; `BASE_URL_REWRITE=false` disables it.
- Opt-in `BASE_URL=https://polarion.example.com` for production: sets `base.url` (also for emails and background jobs) and replaces the Host-based filter.
- Polarion 2612 EA support: new `v2612` version branch (`PolarionALM_2612.zip`) and default-on
  `com.siemens.polarion.mcp.enabled` (MCP server) and `polarionapp.enabled` (Polarion Applications).
  Polarion 2612 generates a random admin password into its Secrets Manager; `entrypoint.d/08-reset-admin-password.sh`
  resets it to the documented `admin` while it is still the generated one (keeps `/repo-local` and `admin/admin` working).
  Note: `main` builds the newest installer ZIP, so it now builds 2612 EA.
- `docs/FAQ.md` with answers to recurring questions (build and pull, start and access,
  data and shutdown, timezone), linked from the README's Troubleshooting section.

### Fixed

- A container started without `-v /etc/localtime:/etc/host-localtime:ro` or `-e TZ=...` now
  logs a warning that it runs on `Etc/UTC` instead of claiming a "detected" timezone. A plain
  `docker run` cannot see the host's zone by itself.
- Timezone auto-detection on Docker Desktop (macOS/Windows): the `/etc/localtime` bind mount is
  served from Docker's Linux VM there (UTC), so the container silently stayed on UTC. The
  `docker run` and Compose instructions now pass the host's zone by name
  (`TZ="$(readlink /etc/localtime | sed 's#.*zoneinfo/##')"`), keeping the mount as a fallback;
  an empty `TZ` is treated as unset, and a UTC mount logs a NOTE pointing at `-e TZ`.

## [2026-10-13]

### Changed

- Container shell alias `plnrestart` now waits up to 120s for Polarion to actually stop (new
  `polstop` helper) before clearing the workspace cache and restarting (#107).
- `build-and-push.yml` failure diagnostics now include the process list, `java -version`, the
  `config.sh` JVM options, the Polarion log tail, disk/memory and `dmesg` (previously only on
  `v2410`), so the branches share one workflow.

### Fixed

- SVN access with Polarion user credentials ("no more credentials"): `/repo` and `/repo-local` both
  checked logins against `passwd`, which only holds Polarion's system user. Real user passwords live in
  `passwd_credentials` (2410/2506) or the `polarion_internal.userauthn` table (2512+). The entrypoint
  also wrote `admin` / `admin` into `passwd` at every start, so access worked or failed depending on
  when Polarion last rewrote the file. `/repo-local` now authenticates against Polarion's real user
  store on every version (every Polarion user with their current password, paths still restricted by
  the access file), the entrypoint no longer edits `passwd`, and `/repo` is documented as
  Polarion-internal.
- `scripts/polarionctl.sh start` prints the SVN and extensions volumes it mounts.

### Added

- The container records its Polarion version in the SVN volume (`.polarion-docker-version`) and
  logs a note when the volume was last used by a different Polarion version.
- Default `polarion.properties` now also enable the REST API token header
  (`com.siemens.polarion.rest.security.restApiToken.enabled`), collaboration notifications and UI
  stack traces (#108, thanks @avaKSC). The defaults are now listed in the README.
- `SALT_LICENSE_SERVER` switches the container to SALT licensing against a Siemens License
  Server (default stays legacy trial / `polarion.lic` activation), and `POLARION_COPILOT_ENABLED=true|false`
  switches Polarion Copilot.
- `POLARION_COPILOT_USERS` / `POLARION_COPILOT_LICENSE` assign Polarion Copilot seats in the license
  `users` file, and `POLARION_RUNTIME_PROPERTIES` seeds global Configuration Properties (e.g. the
  `copilot.model.*` LLM configuration) into `/.polarion/context.properties` without overwriting keys
  that already exist. New `entrypoint.d/06-configure-copilot.sh`, covered by a new CI job. README:
  new "Polarion Copilot & SALT Licensing" section.
- Version Branch Drift workflow (`scripts/check-version-branch-drift.sh`): compares each version
  branch's content with `main` on every push to `main` and weekly, and fails when a branch misses
  `main` changes older than 14 days. Allowed per-branch differences are listed in each branch's
  `.github/version-branch-overrides`. Version branches had silently missed everything since
  2026-07-28, including the timezone auto-detection (#102), because each branch's CI only tests
  its own copy of the files.

## [2026-09-02]

### Security

- Build no longer disables TLS certificate verification on the JDK/Mailpit downloads;
  `ca-certificates` is installed so `wget` can verify the peer (#85).

### Fixed

- `docker stop`, `scripts/polarionctl.sh stop`/`start`, and Apple `container stop` now all give
  Polarion/Apache/PostgreSQL a real grace period to shut down in order instead of SIGKILLing
  them: compose's `stop_grace_period` raised to 120s, `polarionctl.sh`'s stop path does a real
  `docker stop -t 120`/`container stop --time 120` before its force-remove fallback, and the
  `docker run`/`podman run` examples in the README gained `--stop-timeout 120` (#80).
- `postgresql.conf`'s `listen_addresses` line no longer grows without bound across container
  restarts (#83), covered by a new CI regression test.
- The PostgreSQL `current` symlink (and, for consistency, the JVM `current` symlink) now
  resolve deterministically to the highest installed version instead of an unbounded glob (#89).

### Changed

- Entrypoint scripts now report per-script success/failure instead of failing silently — the
  final startup message reflects any failures instead of unconditionally claiming "ready" —
  and the two `sed`-based scripts guard against a missing target file (#87).
- Dockerfile: the frequently-edited `entrypoint.d/`/`polarion_starter.sh` layer moved below the
  JDK/Mailpit/Polarion install layers so editing a script no longer busts that cache (#79).
- Dockerfile: added a `HEALTHCHECK` so a plain `docker run` (without compose) also reports
  container health; removed a dead post-install `apt-get clean`; `install.expect`'s
  `|| true` made explicit (#89).
- `v2404` declared EOL; tagged `eol/v2404` and removed as an active branch; the README's two
  conflicting "Supported versions" sections consolidated into one (#77).
- New README "Graceful shutdown" section documenting the grace-period requirement across every
  supported runtime (Docker, Podman, Apple `container`, Compose, `polarionctl.sh`).
- CI: added `pr-checks.yml` coverage for the `listen_addresses` idempotency guard (#83) and for
  the SIGTERM shutdown ordering / failure-reporting behavior (#80, #87), both licensed-ZIP-free
  so they run on every PR.

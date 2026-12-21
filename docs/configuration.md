[← README](../README.md)

# Configuration

Everything you can change without rebuilding the image.

- [Handled for you](#handled-for-you)
- [Environment Variables](#environment-variables)
- [Configuration profiles](#configuration-profiles)
- [Default Polarion Properties](#default-polarion-properties)
- [Modular Customization](#modular-customization)
- [Small instances and large documents](#small-instances-and-large-documents)
- [Polarion Scripting (out of the box)](#polarion-scripting-out-of-the-box)
- [Polarion Copilot & SALT Licensing](#polarion-copilot--salt-licensing)
- [External SVN Endpoints](#external-svn-endpoints)
- [Polarion 2612: MCP server and Applications](#polarion-2612-mcp-server-and-applications)

## Handled for you

- **WebSocket Support**: Automatically configures Apache `ProxyPassMatch` to enable Polarion LiveDoc collaboration and other real-time features.
- **PostgreSQL Auto-Config**: Sets up `listen_addresses` and `pg_hba.conf` to allow external connections (essential for container networking).
- **Always-Current JDK**: The build fetches the latest Eclipse Temurin GA release for the configured major version (21, or 17 for Polarion 2410 and 2506; `--build-arg JDK_MAJOR_VERSION=<n>` overrides it) from the Adoptium API on every build, so images always ship the newest patch/security updates instead of a pinned build. The archive's SHA-256 checksum is verified against the Adoptium API before installation, and the Mailpit release archive's digest is verified against the GitHub release before installation. The Mailpit lookup uses the GitHub API, which allows 60 anonymous requests per hour and IP address; if a build behind a shared address hits that limit, pass a token with `--secret id=github_token,src=<file>`. Pinned Mailpit releases older than mid-2025 have no digest and cannot be installed.
- **Automatic Workspace Cleanup**: On every container start, stale Eclipse workspace metadata (`.config` and `.metadata`) is removed from `/opt/polarion/data/workspace/` before Polarion launches, preventing stale data caused by changed plugins in the `/opt/polarion/polarion/extensions/` directory.

**Data volumes.** The Compose files mount all data that must survive a recreate as the two named volumes `polarion_repo` (`/opt/polarion/data/svn`) and `polarion_extensions` (`/opt/polarion/polarion/extensions`), the same volumes `scripts/polarionctl.sh` uses. `POLARION_DATA_VOLUME` and `POLARION_EXTENSIONS_VOLUME` select other names (e.g. one pair per Polarion version); `docker compose down -v` deletes the volumes with all their data. See [Data volumes](./installation.md#data-volumes).

## Environment Variables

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

## Configuration profiles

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
| A failed startup step | logged as a warning, the container stays up | stops the container with exit code 1. Script Monitor and Copilot seats are optional and stay warnings |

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

Unset or empty `POLARION_PROFILE` means `dev`, which behaves exactly as this image always did. Anything else (a typo) stops the container before any service is configured: `entrypoint.d/00-load-profile.sh` prints the valid values, `polarion_starter.sh` exits before any later entrypoint script runs, and `polarionctl.sh` rejects an invalid profile before docker is ever called. With `--restart unless-stopped` (Compose, `polarionctl.sh`) a typo, or a failed step in `prod`, shows up as a restart loop.

**Explicit values beat the profile.** A setting you pass yourself always wins, whichever profile is active: `JDWP_ENABLED=true` with `POLARION_PROFILE=prod` re-enables debugging, `MAILPIT_EMBEDDED=false` with `dev` disables the catcher, `SMTP_HOST`, and `POLARION_RESET_ADMIN_PASSWORD=true|false` work the same way. Compose forwards `POLARION_PROFILE`, `POLARION_RESET_ADMIN_PASSWORD`, `JDWP_ENABLED`, `MAILPIT_EMBEDDED` and `SMTP_HOST`/`SMTP_PORT` as bare pass-through, so setting them on the host shell is enough.

**Changing the profile means recreating the container** (`docker rm` plus a new `docker run`, or `polarionctl.sh start`): the environment is fixed when a container is created, so `docker start` always keeps the old profile. Settings already stored on a reused repository volume (Configuration Properties such as `scripting.httpClient.allowedHosts`) are **not** changed by a profile.

**Check that `prod` is really active.** An image or version tag built without profile support ignores `POLARION_PROFILE` and runs with developer settings. The startup log (`docker logs polarion`) must contain `Polarion configuration profile: prod`.

**Honest limits: `prod` is hardened, not production-ready.** The container still runs as root (the Apache/SVN permission model depends on it, see issue #89), the bundled PostgreSQL keeps its documented default credentials internally, and PostgreSQL index data is lost on `docker rm` (only the SVN and extensions volumes survive). On 2606 and older the `admin`/`admin` login stays in `prod` too: change it yourself. Treat `prod` as "less exposed by default", not as a supported internet-facing deployment.

**The generated admin password on 2612+ in prod.** Polarion 2612 generates a random admin password into its Secrets Manager; the dev profile resets it to the documented `admin`, the prod profile keeps the generated secret. Read it inside the container:

```bash
docker exec -it polarion bash -c 'cd /opt/polarion/polarion/secrets-cli && java -jar secrets-cli.jar get --key polarion.admin.user.password.key --non-interactive'
```

## Default Polarion Properties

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

## Modular Customization

The entrypoint system allows you to inject custom startup logic without modifying the base image. The container looks for scripts in `/opt/polarion/entrypoint.d/` and executes them in alphanumeric order.

To add your own configuration:

1.  Create a shell script (e.g., `90-custom-setup.sh`).
2.  Mount it into the container:
    ```yaml
    volumes:
      - ./my-script.sh:/opt/polarion/entrypoint.d/90-custom-setup.sh
    ```

## Small instances and large documents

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

## Polarion Scripting (out of the box)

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

## Polarion Copilot & SALT Licensing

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

- **LLM providers.** Azure is Polarion's only built-in provider. Other providers (OpenAI, Anthropic, local models) need a custom `ILlmProvider` OSGi bundle (see `com.siemens.polarion.example.llmprovider` in the Polarion SDK); mount it into `/opt/polarion/polarion/extensions/<name>/eclipse/plugins/` like any other [plugin](development.md#plugin-development).
- **SALT ports.** Both the license manager port (default `29000`) and the `saltd` vendor-daemon port (default `29001`) must be reachable from the container. If the vendor port is not fixed with `VENDOR saltd saltd PORT=29001` in the server's license file, it changes on every server restart.
- **License version.** The SALT license must cover the Polarion version you run (e.g. feature version `2026.06` for 2606); otherwise every module is reported as "not present" and Polarion starts unactivated.
- **Shared license servers.** The image's default `license/users` file also assigns `admin` to named seats. On a SALT server shared with other Polarion installations, remove those lines (or prefer concurrent seats) so the container does not occupy named licenses other users depend on.
- **Check the result** in `/opt/polarion/data/logs/main/log4j-*.log` (`STATS:concurrentCopilotUser … limit:N`, `Reconfigured LLM registry with available models: [...]`). Every LLM request and response, with token counts, is logged to `log4j-ai-*.log`.

## External SVN Endpoints

After startup, Apache serves the bundled Subversion repository through two authenticated endpoints:

- `http://<host>/repo-local`: for SVN clients, scripts and plugins that log in with a Polarion user and that user's current Polarion password (`admin` / `admin` as long as the Polarion default is unchanged); which paths a user may read or write is still governed by the repository's access file. On 2512+ it answers once Polarion is up, because the user table is Polarion's.
- `http://<host>/repo`: Polarion's own internal endpoint. Don't point external clients at it.

`/repo` only knows Polarion's system user on every version: on 2410/2506 it checks the `passwd` file, which [since 21 R1](https://blogs.sw.siemens.com/polarion/polarion-alm-21-r1-whats-new-and-noteworthy/) only holds system secrets, on 2512+ the `polarion_internal.svnauthn` table. A user login there is rejected (Apache answers 500, `svn` reports errors such as `E175002`, or `E215004` *"no more credentials"*). `/repo-local` instead authenticates against the store Polarion's own login uses for user passwords:

| Polarion | `/repo-local` checks against |
| :------- | :--------------------------- |
| 2410, 2506 | `passwd_credentials` file in the SVN volume |
| 2512+ | `polarion_internal.userauthn` table (same database connection as `/repo`) |

## Polarion 2612: MCP server and Applications

The image enables the new 2612 features by default. `com.siemens.polarion.mcp.enabled` is set on every branch by `entrypoint.d/04-configure-properties.sh` at each start (older Polarion versions ignore it); `polarionapp.enabled` is seeded once on 2612+ only if it is not yet defined in `context.properties`, so a value changed later persists:

| Property | Purpose |
| :--- | :--- |
| `com.siemens.polarion.mcp.enabled=true` | Official MCP server at `http://localhost/polarion/mcp/` (authenticate as a Polarion user with a token) |
| `polarionapp.enabled=true` (global configuration property, seeded into `context.properties`; `POLARION_APPS_ENABLED=false` skips it) | Polarion Applications (navigation topic, sidebar, Work Item form panel); upload ZIPs in Global Administration → Applications |
| `com.siemens.polarion.rest.enabled=true` + `...restApiToken.enabled=true` | Already default; both features require REST with token authentication |

Polarion 2612 generates a random admin password at install time. `entrypoint.d/08-reset-admin-password.sh` resets it to the documented default `admin` at first start, only while the stored password still equals the generated one; a password changed in Polarion is never touched.

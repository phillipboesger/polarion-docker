[← README](../README.md)

# Development and debugging

Daily work against a running container, and how the image itself is tested.

- [Remote Debugging (JDWP)](#remote-debugging-jdwp)
- [Mail Notifications (built-in Mailpit)](#mail-notifications-built-in-mailpit)
- [Container Shell Aliases](#container-shell-aliases)
- [Plugin Development](#plugin-development)
- [Apple `container` Workflow](#apple-container-workflow)
- [Graceful shutdown](#graceful-shutdown)
- [Automated Tests (CI)](#automated-tests-ci)

## Remote Debugging (JDWP)

The container exposes port **5005** for Java remote debugging.

1.  Ensure `JDWP_ENABLED` is `true` (it is by default in the `dev` profile; the `prod` profile turns it off unless you pass it explicitly, see [Configuration profiles](configuration.md#configuration-profiles)).
2.  Connect your IDE (Eclipse, IntelliJ, VS Code) to `localhost:5005`.

Included `.vscode/launch.json` configuration:

```json
{
  "name": "Debug Polarion Container",
  "type": "java",
  "request": "attach",
  "hostName": "127.0.0.1",
  "port": 5005
}
```

## Mail Notifications (built-in Mailpit)

A [Mailpit](https://github.com/axllent/mailpit) mail catcher is **built into the image and runs by default**, so every Polarion notification mail is captured for inspection — no second container, no setup, no real mailbox. Polarion is a pure SMTP client; the built-in catcher plays the SMTP server.

Just start the container and open the catcher UI:

```bash
docker run -d --name polarion -p 80:80 -p 127.0.0.1:8025:8025 polarion:local
# open http://localhost:8025 to read captured mail
```

- The catcher listens for SMTP on `127.0.0.1:25` inside the container; the entrypoint auto-sets `announcer.smtp.host=127.0.0.1` and enables notifications.
- Publish `-p 127.0.0.1:8025:8025` to reach the web UI from the host (loopback only; use `0.0.0.0:8025:8025` only on a trusted network). `docker compose up -d` and `scripts/polarionctl.sh start` publish it on loopback for you.
- Trigger a notification in Polarion (e.g. assign a Work Item to a user that has an e-mail address; notification rules must be configured in the project), then read it at **http://localhost:8025**.

> Notifications are delivered on Polarion's notification cron, so a captured mail can take a short moment to appear.

**Want real mail instead?** Point Polarion at a real SMTP server with `SMTP_HOST` / `SMTP_PORT` (e.g. `host.docker.internal`) — the built-in catcher then steps aside automatically. To turn the catcher off entirely, set `MAILPIT_EMBEDDED=false`.

## Container Shell Aliases

A few convenience aliases/functions are pre-installed for the `root` user and are available in any interactive shell session inside the container (e.g. `docker exec -it polarion bash`):

| Alias        | Effect                                                                                                                                                                                                                                                                                |
| :----------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `plnrestart` | Stops the Polarion service (waiting up to 2 minutes for a clean shutdown via `polstop`), clears workspace `.config` / `.metadata`, restarts the service, and tails `/var/log/polarion/polarion.log`. Useful after updating plugins in the `/opt/polarion/polarion/extensions` folder. |
| `polstop`    | Stops the Polarion service and waits (up to a 2 minute timeout) for the server PID file to disappear, printing progress and failing with a non-zero exit code on timeout. Used internally by `plnrestart`, but can also be called directly for a clean stop.                          |
| `plnmainlog` | Tails the current `log4j-20*.log` file under `/opt/polarion/data/logs/main/`.                                                                                                                                                                                                         |

## Plugin Development

For developing custom plugins with live reloading, refer to [PLUGIN-DEVELOPMENT.md](../PLUGIN-DEVELOPMENT.md).

## Apple `container` Workflow

If you are developing on Apple silicon with macOS 26 or later, see [docs/apple-container.md](./apple-container.md) for the Apple `container` quickstart and the VS Code task reference.

Open [`polarion-docker.code-workspace`](../polarion-docker.code-workspace) in VS Code to get all tasks available in the task picker:

| Group     | Tasks                                                                             |
| :-------- | :-------------------------------------------------------------------------------- |
| Container | `Build Image` · `Start` · `Stop` · `System Start` · `Builder Start/Stop`          |
| Polarion  | `Logs` · `Error Logs` · `Redeploy Single` · `Redeploy All` · `Redeploy Preflight` |

### Selecting which Polarion version to start

When you maintain several Polarion versions as separate local images (e.g. `polarion:2410`, `polarion:2512`), **Container: Start** prompts for the image to launch and starts the selected one. With a single Polarion image present it starts directly without prompting. The picker uses the recommended `augustocdias.tasks-shell-input` extension.

The same selection is available on the CLI via `POLARION_IMAGE`:

```bash
bash scripts/polarionctl.sh list-images          # show locally available Polarion images
POLARION_IMAGE=polarion:2512 bash scripts/polarionctl.sh start
```

## Graceful shutdown

On `SIGTERM`/`SIGINT`, `polarion_starter.sh` stops Polarion, Apache and PostgreSQL in that order via `pg_ctl -m fast stop`, instead of being SIGKILLed once Docker's grace period runs out. That ordered shutdown needs more than Docker's 10s default, so whatever stops the container needs to grant it:

- `scripts/polarionctl.sh stop` (and `start`, which stops any existing container before recreating it) already does this for you.
- `docker compose down` / `docker compose stop` — both compose files set `stop_grace_period: 120s`.
- A bare `docker run`/`podman run` — pass `--stop-timeout 120` at run time (see the examples above), or `docker stop -t 120 polarion` / `podman stop -t 120 polarion` when stopping it later.
- Apple `container` — `container stop --time 120 polarion`.

A container stopped without enough grace time SIGKILLs Postgres mid-write, which is what the stale-lock self-heal in `entrypoint.d/02-start-postgres.sh` cleans up on the next start — harmless, but avoidable.

## Automated Tests (CI)

Every PR runs [`.github/workflows/pr-checks.yml`](../.github/workflows/pr-checks.yml): hadolint/shellcheck/yamllint, `docker compose config` validation, and a dedicated **Timezone Auto-Detection** job that builds a small standalone test image (no licensed Polarion ZIP needed) and exercises `entrypoint.d/00-configure-timezone.sh` / `entrypoint.d/01-configure-postgres.sh` end-to-end — auto-detect, explicit override, malformed/hostile `TZ` input, PostgreSQL's `timezone`/`log_timezone` GUCs staying in sync (including on reverting to a previously-used zone), and `scripts/polarion-runtime-lib.sh`'s host-side detection fallback chain (symlink → `timedatectl` → `/etc/timezone`) — checking both glibc (`date`) and the JVM, since the two resolve timezone differently and have silently disagreed with each other before. A **Copilot & SALT Configuration** job sources the real `04-configure-properties.sh` and `06-configure-copilot.sh` against a throwaway SVN repository and license fixtures: SALT on/off, the Copilot switch, concurrent/named seats, rejected user IDs, and idempotent seeding of runtime properties that never overwrites existing keys — including the `scripting.httpClient.allowedHosts` seeding (default, `SCRIPTING_ALLOWED_HOSTS` override, explicit runtime property wins, rejected injection attempts, warning when a stored value overrides the variable). A **Polarion Scripting configuration** job runs the real `03-configure-script-monitor-db.sh` twice against a real PostgreSQL cluster (role/database creation, TCP password login, wrong password rejected, non-superuser) and asserts every scripting property is written exactly once on first and repeat starts. A **Configuration profiles** job exercises the real `00-load-profile.sh`, `polarion_starter.sh`, `01`/`02-configure-postgres.sh`, `04-configure-properties.sh`, `06-configure-java.sh`, `08-reset-admin-password.sh` and `polarionctl.sh` (against a mocked docker CLI): dev defaults identical with and without `POLARION_PROFILE`, every prod hardening value, the typo'd profile stopping the starter before any later script while other failures are fatal only in `prod` and optional steps never are, PostgreSQL localhost-only with restart idempotency and working internal connections, and `--profile` forwarding/rejection. The static checks also cover checksum handling of build downloads, the version list, and installer and JDK selection.

The volume job also runs `polarionctl.sh backup` and `restore` on real volumes and checks the order of `upgrade`. [`.github/workflows/base-image.yml`](../.github/workflows/base-image.yml) builds the base image, looks for Polarion files in every layer and checks the error messages of a first start without installer.

The tests are scripts under `scripts/tests/<job>/`, numbered in the order CI runs them. Run one locally from the repository root, e.g. `bash scripts/tests/jvm-flag/01-jvm-flags.sh`.

Every change of the image on `main` additionally runs [`.github/workflows/build-and-push.yml`](../.github/workflows/build-and-push.yml) against the real built image of every supported Polarion version: JVM startup, PostgreSQL/Apache/JDWP reachability, the Polarion startup sequence, built-in Mailpit end-to-end, a Playwright UI smoke test, SMTP mail configuration, and the same timezone auto-detection/override checks re-run against the actual bundled JDK and the real PostgreSQL cluster — before anything is pushed to GHCR. A separate job starts the base image with the newest installer and checks that Polarion installs itself, that a second container keeps the data and that a restart does not install again.

Published images are built without a cross-run layer cache, so every published image contains current apt, JDK and Mailpit packages, and the image that is pushed is the one that was tested. [`.github/dependabot.yml`](../.github/dependabot.yml) keeps the CI actions and the base image current with weekly grouped updates.

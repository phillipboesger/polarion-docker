# FAQ

Short answers to questions that come up repeatedly. For setup and options see
the [README](../README.md).

- [Build and pull](#build-and-pull)
- [Start and access](#start-and-access)
- [Data and shutdown](#data-and-shutdown)
- [Timezone](#timezone)

## Build and pull

### Where do I get the Polarion installer, and where does it go?

Download the Linux ZIP (e.g. `PolarionALM_2512.zip`) from Siemens and put it in
`data/`. With one `polarion*.zip` present the build picks it up. With several,
select one:

```bash
docker build --platform linux/amd64 \
  --build-arg POLARION_ZIP=PolarionALM_2512.zip -t polarion:local .
# or: POLARION_ZIP=PolarionALM_2512.zip bash scripts/polarionctl.sh build-image
```

`bash scripts/polarionctl.sh list-zips` shows the selectable archives. The ZIP
and the licenses are not part of the repository.

### Why must I pass `--platform linux/amd64`?

Polarion only ships for amd64. On arm64 hosts (Apple silicon) pass the flag to
both `docker build` and `docker run`.

### Why does pulling the GHCR image say "denied"?

The pre-built images contain licensed Siemens software and are private to the
maintainer, so the registry denies public pulls. Build your own from your installer
ZIP ([Option A](./installation.md#option-a-local-build-recommended)), or use the public
base image, which installs your ZIP at its first start
([Option B](./installation.md#option-b-base-image-no-build)).

### Which tag do I use?

`v<NNNN>` for a Polarion version, for example `v2606`, or `latest` for the newest.
Both move with every build. See [versions](./versions.md). To see which build a container really runs, read its labels:

```bash
docker ps --format '{{.Names}}\t{{.Label "polarion.build"}}'
```

### Anything special about Apple `container`?

- **Apple `container` builder:** `bash scripts/polarionctl.sh build-image` starts the builder on demand with an `8g` cap and stops it again after the image build finishes.
- **Apple `container` first start:** A cold `linux/amd64` start on Apple silicon can spend multiple minutes in image unpacking before the container becomes visible or HTTP responds.

## Start and access

### Which ports must be free?

80, 5005 and 5433, plus 8025 for the Mailpit web UI (published on loopback).
SMTP stays inside the container; port 25 is only published if you add `-p 25:25`.

### When is Polarion ready?

The first start takes minutes (longer for a cold `linux/amd64` start on Apple
silicon). The image's health check allows 10 minutes before it counts failures,
so `starting` is normal at first. Follow progress with
`docker logs -f <container>`. Ready means `http://localhost/polarion/` answers
and `docker ps` shows `healthy`.

### What are the login and the license?

The Polarion default user is `admin` / `admin`. Without a `polarion.lic` in
`files/` Polarion uses its own trial or activation flow. With a license file it
is synced into the container on start ([Option A](./installation.md#option-a-local-build-recommended), step 3). A SALT
license server is switched on with `SALT_LICENSE_SERVER`.

### Can I reach Polarion under another hostname or port?

Any published host port works: `base.url` stays `http://localhost`, and an
Apache filter rewrites it in JSON/HTML answers to the host and port you used
(`BASE_URL_REWRITE=false` turns that off). For a domain or reverse proxy, set
`BASE_URL`, so that mails and exports carry it too. Another hostname must also
be listed in `ALLOWED_HOSTS`
(default `localhost,127.0.0.1,0.0.0.0`), which feeds Tomcat's host safe-list:

```bash
-e ALLOWED_HOSTS=localhost,127.0.0.1,0.0.0.0,my-host
```

### How much memory does it need?

The defaults are a `4g` container limit and a `3g` JVM heap
(`JAVA_OPTS="-Xmx3g -Xms3g"`). Keep the container limit about 1 GB above the
heap, so the process has native headroom. If you raise `-Xmx`, raise
`--memory` with it.

### Where do outgoing mails go?

An embedded Mailpit catches them by default (web UI on port 8025). Set
`SMTP_HOST` to use a real server, or `MAILPIT_EMBEDDED=false` to disable it.

### Why do I get "no more credentials" or a 500 with SVN?

Do not point SVN clients at `/repo`. It only knows Polarion's system user.
Use `http://<host>/repo-local` with your Polarion user and password. On 2512+
it answers once Polarion is up ([External SVN Endpoints](./configuration.md#external-svn-endpoints)).

## Data and shutdown

### What survives `docker rm`?

Only the `svn` and `extensions` volumes. The PostgreSQL index data and
`/opt/polarion/etc` do not, which is why `polarion.properties` is re-applied
on every start.

`bash scripts/polarionctl.sh backup` saves both volumes to one file, see
[Backup, restore and upgrade](./installation.md#backup-restore-and-upgrade).

### How do I stop the container without damage?

Give it time for the ordered shutdown (Polarion, Apache, PostgreSQL):

```bash
docker run ... --stop-timeout 120 ...
docker stop -t 120 polarion
```

`polarionctl.sh stop` and both compose files already do this. A shorter grace
period kills PostgreSQL mid-write. The next start cleans that up on its own,
but it is avoidable.

## Timezone

### Why does the clock show UTC instead of my timezone?

A container cannot see the host's timezone unless it is passed in. Without
`-e TZ=...` and without `-v /etc/localtime:/etc/host-localtime:ro` the image
falls back to `Etc/UTC` and logs
`WARNING: no host timezone available ... using Etc/UTC`.

Fix (either is enough, no rebuild, recreate the container):

```bash
-e TZ=Europe/Berlin \
# or detect it from the host:
-e TZ="$(readlink /etc/localtime | sed 's#.*zoneinfo/##')" \
-v /etc/localtime:/etc/host-localtime:ro \
```

Why a bare `docker run` cannot detect it:

- Nothing from the host is visible inside a container unless passed in.
- Docker Desktop (macOS/Windows) serves `/etc/localtime` from its Linux VM,
  which is on UTC, so the mount alone is not enough there. `TZ` by name works
  on every runtime.
- `scripts/polarionctl.sh start` and the README examples pass `TZ` for you.

Check with `docker logs <container> | grep -i timezone` and
`docker exec <container> date`.

The demo work items can still show an old "Updated" date after a fresh build.
They are created by the installer during the image build, so the date comes
from the cached layer. It is unrelated to the timezone, and a build without
cache refreshes it.

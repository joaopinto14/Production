# Production 2.1.1

> **Release status:** 2.1.1 is being prepared and is not yet published. Examples
> below describe the target release; use a published version until its release
> workflow succeeds. See the [release procedure](docs/RELEASING.md) and
> [security policy](SECURITY.md).

**Production** is a small, production-focused Docker image for running **PHP applications** with **Nginx + PHP-FPM** already configured.

Production now simplifies Laravel services with `scheduler`, `queue` and `artisan` commands, a stable `production` entrypoint and automatic web/CLI health checks. Releases scan and test the exact staged digests on both architectures before signing and promotion.

It is designed to keep deployment simple: your application is prepared during the build/deployment stage, mounted or copied into the container, and Production provides the web runtime.

Production is available in two variants:

- **Generic** — for general PHP applications;
- **Laravel** — for Laravel applications, with Laravel-oriented PHP extensions and Nginx configuration.

Production 2.1 supports:

- PHP **8.3**, **8.4**, and **8.5**;
- `linux/amd64` and `linux/arm64`;
- a **non-root** runtime user;
- Docker health checks;
- stdout/stderr logging;
- graceful shutdown;
- read-only root filesystem deployments;
- web workloads, queues, schedulers, migrations, and other CLI commands.

Official Docker Hub repository:

```text
joaopinto14/production
```

Images are published by the release workflow after the complete stable release validation succeeds.

Every release includes a package-change report with previous/new versions for each image variant and architecture, plus JSON inventories identifying the compared images. Package changes alone are not proof that a particular CVE is fixed.

---

## Table of contents

- [Upgrade from 2.1.0](MIGRATION.md#moving-to-211)
- [Upgrade from 2.0.4](MIGRATION.md#moving-to-210-simpler-laravel-services)
- [Extra packages at startup](#extra-packages-at-startup)
- [Quick start](#quick-start)
- [Which image should I use?](#which-image-should-i-use)
- [Stable tags](#stable-tags)
- [How it works](#how-it-works)
- [Using the Generic image](#using-the-generic-image)
- [Using the Laravel image](#using-the-laravel-image)
- [Queues, Scheduler, and Artisan](#queues-scheduler-and-artisan)
- [Configuration](#configuration)
- [Health check](#health-check)
- [Logs](#logs)
- [Security and permissions](#security-and-permissions)
- [PHP extensions](#php-extensions)
- [What is not included](#what-is-not-included)
- [Docker Compose](#docker-compose)
- [Multi-architecture support](#multi-architecture-support)
- [Testing](#testing)
- [Support and maintenance](#support-and-maintenance)
- [Migrating from 1.1.3 to 2.0.0](#migrating-from-113-to-200)

---

# Quick start

## Generic PHP

If your application has an `index.php` file in its root directory:

```bash
docker run --rm \
  -p 8080:8080 \
  -v "$PWD:/var/www/html:ro" \
  joaopinto14/production:2.1.1-php8.5
```

Open:

```text
http://localhost:8080
```

The default document root is:

```text
/var/www/html
```

---

## Laravel

For a Laravel project with `vendor/` already installed:

Prepare Laravel's writable directories on the host once:

```bash
sudo chown -R 10001:10001 storage bootstrap/cache
```

```bash
docker run --rm \
  -p 8080:8080 \
  -v "$PWD:/var/www/html:ro" \
  -v "$PWD/storage:/var/www/html/storage" \
  -v "$PWD/bootstrap/cache:/var/www/html/bootstrap/cache" \
  joaopinto14/production:2.1.1-laravel-php8.5
```

Open:

```text
http://localhost:8080
```

The Laravel variant automatically uses:

```text
/var/www/html/public
```

as its document root.

---

# Which image should I use?

## Generic

Use the Generic variant for PHP applications that do not need Laravel-specific configuration or extensions.

```text
joaopinto14/production:2.1.1-php8.3
joaopinto14/production:2.1.1-php8.4
joaopinto14/production:2.1.1-php8.5
```

Recommended example for PHP 8.5:

```text
joaopinto14/production:2.1.1-php8.5
```

## Laravel

Use the Laravel variant for Laravel applications.

```text
joaopinto14/production:2.1.1-laravel-php8.3
joaopinto14/production:2.1.1-laravel-php8.4
joaopinto14/production:2.1.1-laravel-php8.5
```

Recommended example for PHP 8.5:

```text
joaopinto14/production:2.1.1-laravel-php8.5
```

The Laravel variant adds commonly required extensions for MySQL/MariaDB, PostgreSQL, SQLite, Redis, `intl`, `bcmath`, `pcntl`, and `zip`.

---


# Stable tags

The 2.1.1 release will use the following immutable version tags and stable aliases.

| Purpose | Tag |
|---|---|
| Generic PHP 8.3 | `joaopinto14/production:2.1.1-php8.3` |
| Generic PHP 8.4 | `joaopinto14/production:2.1.1-php8.4` |
| Generic PHP 8.5 | `joaopinto14/production:2.1.1-php8.5` |
| Laravel PHP 8.3 | `joaopinto14/production:2.1.1-laravel-php8.3` |
| Laravel PHP 8.4 | `joaopinto14/production:2.1.1-laravel-php8.4` |
| Laravel PHP 8.5 | `joaopinto14/production:2.1.1-laravel-php8.5` |

Stable aliases:

```text
joaopinto14/production:php8.3
joaopinto14/production:php8.4
joaopinto14/production:php8.5
joaopinto14/production:latest
joaopinto14/production:laravel-php8.3
joaopinto14/production:laravel-php8.4
joaopinto14/production:laravel-php8.5
joaopinto14/production:laravel
```

`latest` points to Generic PHP 8.5. `laravel` points to Laravel PHP 8.5.

---

# How it works

Production uses a simple runtime architecture:

```text
HTTP request :8080
       │
       ▼
     Nginx
       │
       ▼
    PHP-FPM
       │
       ▼
 PHP application
```

Tini runs as PID 1 and reaps adopted orphan processes. The lightweight web manager runs beneath it:

```text
tini (PID 1)
└── production-runtime
    ├── Nginx
    └── PHP-FPM
```

The runtime manager:

- starts Nginx and PHP-FPM;
- forwards signals correctly;
- performs graceful shutdown;
- stops the container if Nginx or PHP-FPM exits unexpectedly.

Production 2.1 does **not** use Supervisor, systemd, or Python.

## Web mode

When the container starts with its default command:

```bash
production-runtime
```

it starts:

```text
Nginx + PHP-FPM
```

## CLI mode

If you provide another command, Production runs it beneath Tini without starting Nginx or PHP-FPM. CLI workers and schedulers therefore keep orphan reaping too; PHP itself is no longer PID 1.

Example:

```bash
docker run --rm \
  -v "$PWD:/var/www/html" \
  joaopinto14/production:2.1.1-laravel-php8.5 \
  php artisan about
```

This lets you use the same Laravel image for the web application, queue workers, scheduler, migrations, and other CLI tasks.

---

# Using the Generic image

The Generic variant uses this document root by default:

```text
DOCUMENT_ROOT=/var/www/html
```

A simple project may look like this:

```text
my-project/
├── index.php
├── assets/
└── ...
```

Run it with:

```bash
docker run --rm \
  -p 8080:8080 \
  -v "$PWD:/var/www/html:ro" \
  joaopinto14/production:2.1.1-php8.5
```

## Custom document root

If your application uses a `public/` or `web/` directory:

```bash
docker run --rm \
  -p 8080:8080 \
  -e DOCUMENT_ROOT=/var/www/html/public \
  -v "$PWD:/var/www/html:ro" \
  joaopinto14/production:2.1.1-php8.5
```

---

# Using the Laravel image

The Laravel variant is configured for the standard Laravel project layout.

Default document root:

```text
/var/www/html/public
```

Before starting the runtime image, the application should already be prepared.

A typical production dependency installation is:

```bash
composer install --no-dev --optimize-autoloader
```

Frontend assets should also be built before deployment when your application requires them.

Production intentionally **does not include Composer or Node.js in the runtime image**.

## Expected project structure

```text
app/
bootstrap/
config/
public/
resources/
routes/
storage/
vendor/
artisan
composer.json
```

The following directories must be writable by the application runtime user:

```text
storage/
bootstrap/cache/
```

## Basic Laravel example

```bash
docker run --rm \
  -p 8080:8080 \
  -e TIMEZONE=Europe/Lisbon \
  -e PHP_MEMORY_LIMIT=256M \
  -e UPLOAD_MAX_SIZE=32M \
  -v "$PWD:/var/www/html:ro" \
  -v "$PWD/storage:/var/www/html/storage" \
  -v "$PWD/bootstrap/cache:/var/www/html/bootstrap/cache" \
  joaopinto14/production:2.1.1-laravel-php8.5
```

## Direct PHP file protection

In the Laravel variant, Nginx only forwards the Laravel front controller:

```text
/public/index.php
```

to PHP-FPM.

A file such as:

```text
/public/test.php
```

is not executed directly.

This reduces the application's exposed PHP surface and keeps requests routed through Laravel's front controller.

---

# Queues, Scheduler, and Artisan

The same Laravel image can be used for different application services.

| Command | Runs | Example with arguments |
|---|---|---|
| `scheduler` | `php artisan schedule:work` | `scheduler --verbose` |
| `queue` | `php artisan queue:work` | `queue --queue=critical,default --tries=3` |
| `artisan` | `php artisan` | `artisan migrate --force` |

These shortcuts require the Laravel image and a prepared application, including
`artisan` and `vendor/`, mounted in `/var/www/html` or the configured working
directory. Arguments after the shortcut are passed to Artisan unchanged.

Each example below includes a Docker command and a standalone Compose setup.
For Compose, save the YAML as `compose.yaml` in the application directory, then
run the command shown below it. Migrations and other one-off commands use the
`tools` profile so a normal `docker compose up` does not start them.

## Queue worker

**Docker command**

```bash
docker run --rm \
  -v "$PWD:/var/www/html" \
  joaopinto14/production:2.1.1-laravel-php8.5 \
  queue --tries=3
```

**Docker Compose**

```yaml
services:
  queue:
    image: joaopinto14/production:2.1.1-laravel-php8.5
    command: ["queue", "--tries=3"]
    restart: unless-stopped
    volumes:
      - ./:/var/www/html
```

```bash
docker compose up -d queue
```

## Scheduler

**Docker command**

```bash
docker run --rm \
  -v "$PWD:/var/www/html" \
  joaopinto14/production:2.1.1-laravel-php8.5 \
  scheduler
```

**Docker Compose**

```yaml
services:
  scheduler:
    image: joaopinto14/production:2.1.1-laravel-php8.5
    command: ["scheduler"]
    restart: unless-stopped
    volumes:
      - ./:/var/www/html
```

```bash
docker compose up -d scheduler
```

## Migrations

**Docker command**

```bash
docker run --rm \
  -v "$PWD:/var/www/html" \
  joaopinto14/production:2.1.1-laravel-php8.5 \
  artisan migrate --force
```

**Docker Compose**

```yaml
services:
  migrate:
    image: joaopinto14/production:2.1.1-laravel-php8.5
    command: ["artisan", "migrate", "--force"]
    profiles: ["tools"]
    volumes:
      - ./:/var/www/html
```

```bash
docker compose --profile tools run --rm migrate
```

## Other Artisan commands

**Docker command**

```bash
docker run --rm \
  -v "$PWD:/var/www/html" \
  joaopinto14/production:2.1.1-laravel-php8.5 \
  artisan about
```

**Docker Compose**

```yaml
services:
  artisan:
    image: joaopinto14/production:2.1.1-laravel-php8.5
    command: ["artisan", "about"]
    profiles: ["tools"]
    volumes:
      - ./:/var/www/html
```

```bash
docker compose --profile tools run --rm artisan
```

The shortcuts are available in Laravel images and preserve arguments. Full
commands such as `php artisan schedule:work` remain supported. A missing Artisan
application or a shortcut used on a Generic image fails with a clear error.

The stable `production` entrypoint starts Tini, which collects adopted descendants
after their parents exit. Keep this entrypoint when overriding `command`.
For an existing Swarm/Portainer service with a saved `php artisan` entrypoint,
replace that override explicitly:

```yaml
entrypoint: ["production"]
command: ["scheduler"]
```

New services can omit `entrypoint`. A replacement entrypoint bypasses the image's
initialization unless it invokes `production` or retains the original Tini chain.
A wrapper script should `exec` its main command so signals reach it.

An init can reap adopted orphans, but cannot call `wait` for children still owned by a living application process. Such a parent must use `proc_close`/`waitpid` (or its process library's equivalent). Use PPID to identify that case; zombies are already dead, so sending them SIGKILL does not remove them.

For older images, Docker's `--init` or Compose `init: true` adds an init without waiting for this release. Recreate the affected container to apply it; restarting an unchanged container does not add init. For example, add `init: true` to the existing affected service, then run `docker compose up -d --force-recreate <service>` during an appropriate restart window. Keep its existing volumes/environment and use its normal shutdown grace period. See [Docker's init documentation](https://docs.docker.com/reference/compose-file/services/#init). Run `python3 scripts/zombie-report.py` on the affected Docker host to map zombies to containers and parent PIDs without collecting process arguments or environment values.

In CLI mode, **Nginx and PHP-FPM are not started**. The built-in health check
automatically checks foreground process liveness, so workers and schedulers do
not need to disable an HTTP probe. This does not monitor task progress or queue
throughput. An application-specific health check can still replace it, and
`--no-healthcheck` remains available.

---

# Configuration

Production is intentionally configured through a small set of environment variables.

| Variable | Default | Purpose |
|---|---|---|
| `TIMEZONE` | `UTC` | Runtime and PHP timezone |
| `DOCUMENT_ROOT` | Generic: `/var/www/html` / Laravel: `/var/www/html/public` | Directory served by Nginx |
| `PHP_MEMORY_LIMIT` | `128M` | PHP memory limit |
| `UPLOAD_MAX_SIZE` | `8M` | PHP upload limits and Nginx request body limit |
| `SHUTDOWN_TIMEOUT` | `30` | Total web shutdown deadline in seconds, integer 1–300; set the orchestrator stop timeout higher |

Use positive decimal bytes for `PHP_MEMORY_LIMIT` and `UPLOAD_MAX_SIZE`, optionally
followed by K, M or G (case insensitive). Zero and leading zeros are rejected.
Only `PHP_MEMORY_LIMIT` accepts `-1` for unlimited memory. Web and CLI startup
check that PHP applied the requested memory, file upload and total POST limits.
Allow room for multipart headers within the total request limit.

## Example

```bash
docker run --rm \
  -p 8080:8080 \
  -e TIMEZONE=Europe/Lisbon \
  -e PHP_MEMORY_LIMIT=512M \
  -e UPLOAD_MAX_SIZE=64M \
  -v "$PWD:/var/www/html:ro" \
  joaopinto14/production:2.1.1-php8.5
```

Values are validated before configuration files are written. Memory accepts bytes, K/M/G suffixes, or `-1`; upload size accepts bytes or K/M/G suffixes (case-insensitive). Web document roots must be absolute paths containing letters, digits, `/`, `.`, `_`, or `-`. Line breaks and configuration directives are rejected.

## Invalid timezone

If an invalid timezone is provided, the container exits instead of silently starting with an incorrect configuration.

---

# Health check

Production exposes:

```text
GET /healthz
```

on port:

```text
8080
```

Manual test:

```bash
curl http://localhost:8080/healthz
```

Expected response:

```text
ok
```

`/healthz` is Nginx liveness and retains its `ok` response. `/readyz` also sends a FastCGI ping to PHP-FPM and returns `ready`; a missing/unresponsive FPM socket makes readiness fail. Docker's default HEALTHCHECK uses `production-healthcheck`: it probes `/readyz` with a two-second timeout in web mode and checks foreground process liveness in CLI mode. Both HTTP paths are reserved runtime endpoints and disclose no FPM status or application details. Application database/cache readiness belongs in the application's own endpoint.

On TERM/INT/QUIT the runtime first drains Nginx, then stops PHP-FPM. `SHUTDOWN_TIMEOUT` is an integer from 1 to 300 seconds (default 30) for the complete shutdown. At the deadline the runtime kills remaining masters and exits with error. Set Docker `--stop-timeout` or Compose `stop_grace_period` above this value (for example 40 seconds for the default); otherwise the orchestrator can kill the container before it drains. Requests exceeding this deadline may be interrupted. CLI workers/schedulers receive forwarded signals and use process liveness checks; use an application-specific check when task progress must be monitored.

---

# Logs

Runtime logs are written to stdout/stderr.

Use:

```bash
docker logs -f <container-name>
```

This integrates naturally with Docker, Docker Swarm, Kubernetes, and external logging platforms. Nginx access logs omit query strings and the Referer field. Paths, error logs and application logs can still contain sensitive data. Avoid secrets in URLs and apply retention and access controls. Forwarded headers are logged as untrusted input; configure trusted proxy handling in the application for your actual proxy network.

Nginx access logs are emitted in JSON format.

You do not need to mount `/var/log` to collect Production runtime logs.

---

# Security and permissions

Production runs as a **non-root** user.

The internal HTTP port is:

```text
8080
```

The image is designed to work with hardening options such as:

```text
--read-only
--cap-drop ALL
--security-opt no-new-privileges:true
```

## Hardened example

```bash
docker run --rm \
  --read-only \
  --cap-drop ALL \
  --security-opt no-new-privileges:true \
  --stop-timeout 40 \
  --tmpfs /run/production:rw,nosuid,nodev,noexec,size=128m,mode=0755,uid=10001,gid=10001 \
  --tmpfs /tmp:rw,nosuid,nodev,noexec,size=128m,mode=1777 \
  -p 8080:8080 \
  -v "$PWD:/var/www/html:ro" \
  joaopinto14/production:2.1.1-php8.5
```

`/run/production` needs the runtime UID/GID even for CLI commands: the entrypoint writes PHP configuration there. If you build with custom `WWW_UID`/`WWW_GID`, use those values in every writable mount. `/tmp` needs mode `1777` for PHP upload/session temporary files.

The 128 MiB mounts are a starting point for the default 8 MiB request limit, not a capacity guarantee. Nginx buffers request/response bodies under `/run/production`; PHP stores uploaded files and sessions under `/tmp`. Allow capacity for concurrent requests, multipart overhead, responses and application temporary data. For example, five simultaneous 32 MiB uploads already require over 160 MiB in each affected temporary area; use at least 256 MiB plus measured headroom, or disk-backed volumes. tmpfs consumption also counts against the container's memory budget. `UPLOAD_MAX_SIZE` sets both PHP `post_max_size` and the Nginx total-body limit: the maximum individual uploaded file must be smaller to leave room for multipart headers.

For Laravel, `storage/` and `bootstrap/cache/` need separate writable volumes owned by the runtime UID/GID. Size persistent storage/session/cache volumes for the application; do not discard persistent data in tmpfs. With Kubernetes, set numeric `runAsUser: 10001`, `runAsGroup: 10001` and `runAsNonRoot: true`, and provision writable volumes with the same ownership.

## File permissions

Production 2.1.1 **does not run `chown -R` or `chmod -R` on your application at startup**. By default, the container starts directly as the non-root `www` user and never needs a privileged permission-fixing phase.

The official images use a stable runtime identity:

```text
www UID = 10001
www GID = 10001
```

This makes bind-mount permissions predictable across Production releases. When a Laravel project is mounted from the host, the host remains responsible for the mounted files and directories.

Laravel normally needs write access only to:

```text
storage/
bootstrap/cache/
```

Prepare those directories on the host before starting the container:

```bash
sudo chown -R 10001:10001 storage bootstrap/cache
```

The rest of the application can remain read-only to the runtime user.

You can verify the runtime identity directly from the image:

```bash
UID_RUNTIME=$(docker run --rm --entrypoint id joaopinto14/production:2.1.1-php8.5 -u)
GID_RUNTIME=$(docker run --rm --entrypoint id joaopinto14/production:2.1.1-php8.5 -g)

echo "$UID_RUNTIME:$GID_RUNTIME"
```

Expected output:

```text
10001:10001
```

---

# PHP extensions

## Generic

The Generic variant includes the common PHP runtime extensions used by many applications:

```text
ctype
curl
fileinfo
mbstring
openssl
pdo
Phar
session
tokenizer
xml
opcache
```

Phar archives can be read and executed in both variants. PHP's default
`phar.readonly=On` is retained; archive creation requires an explicit override
for the command that creates it.

## Laravel

The Laravel variant includes everything in Generic and adds:

```text
bcmath
dom
intl
pcntl
pdo_mysql
pdo_pgsql
pdo_sqlite
redis
igbinary
msgpack
zip
```

Alpine 3.25 ships release candidates of Redis and igbinary. The image
builds stable PECL releases of Redis, igbinary and MessagePack from pinned
archives. See the [extension policy](SUPPORT.md#stable-php-extensions).

This makes the Laravel variant ready to work with:

- MySQL/MariaDB;
- PostgreSQL;
- SQLite;
- Redis through PhpRedis.

---

# What is not included

To keep the runtime small and production-focused, Production does not include:

```text
Composer
Node.js
npm
Git
Supervisor
Python
GCC
make
Laravel framework
application vendor/
```

Production is a **runtime image**, not a development or build image.

The recommended workflow is:

```text
Source code
    ↓
Build / Composer / Node.js
    ↓
Prepared application
    ↓
Production runtime
```

---

# Docker Compose

## Generic PHP

```yaml
services:
  web:
    stop_grace_period: 40s
    image: joaopinto14/production:2.1.1-php8.5
    ports:
      - "8080:8080"
    environment:
      TIMEZONE: Europe/Lisbon
      PHP_MEMORY_LIMIT: 256M
      UPLOAD_MAX_SIZE: 32M
    volumes:
      - ./:/var/www/html:ro
```

## Laravel with web + queue + scheduler

```yaml
services:
  web:
    stop_grace_period: 40s
    image: joaopinto14/production:2.1.1-laravel-php8.5
    ports:
      - "8080:8080"
    environment:
      TIMEZONE: Europe/Lisbon
      PHP_MEMORY_LIMIT: 256M
      UPLOAD_MAX_SIZE: 32M
    volumes:
      - ./:/var/www/html:ro
      - ./storage:/var/www/html/storage
      - ./bootstrap/cache:/var/www/html/bootstrap/cache

  queue:
    image: joaopinto14/production:2.1.1-laravel-php8.5
    command: ["queue"]
    restart: unless-stopped
    volumes:
      - ./:/var/www/html

  scheduler:
    image: joaopinto14/production:2.1.1-laravel-php8.5
    command: ["scheduler"]
    restart: unless-stopped
    volumes:
      - ./:/var/www/html
```

In production, secrets and application configuration should be supplied using the mechanism appropriate for your deployment platform.

## Docker Swarm / Portainer scheduler

This complete stack example uses the Laravel scheduler shortcut. Replace
`/srv/my-laravel-app` with the prepared application directory on the node where
the task runs. Keep the application's own database/network configuration, and
add Swarm placement constraints if the bind mount is available on only one node.

```yaml
services:
  scheduler:
    image: joaopinto14/production:2.1.1-laravel-php8.5
    entrypoint: ["production"]
    command: ["scheduler"]
    environment:
      TIMEZONE: Europe/Lisbon
      PHP_MEMORY_LIMIT: 256M
    volumes:
      - /srv/my-laravel-app:/var/www/html
    healthcheck:
      test: ["CMD", "production-healthcheck"]
    deploy:
      replicas: 1
      restart_policy:
        condition: any
        delay: 10s
```

The explicit `entrypoint` replaces a previously saved `php artisan` override;
the explicit health check replaces a previously disabled HTTP check. New services
can inherit both settings from the image. After updating the stack, confirm
that the new task runs with Tini as PID 1 and reports a healthy CLI process:

```bash
docker exec <new-container-id> cat /proc/1/comm
docker exec <new-container-id> production-healthcheck
```

The first command should print `tini`; the second should exit successfully.
To run a queue worker instead, use `command: ["queue", "--tries=3"]`.

---

# Multi-architecture support

Production 2.1.1 is built and validated for:

```text
linux/amd64
linux/arm64
```

When the images are published as multi-platform Docker manifests, Docker automatically selects the correct architecture for the host.

## Supply-chain metadata

The stable release targets are configured to publish BuildKit attestations together with the Docker Hub images:

```text
SBOM        SPDX software bill of materials
Provenance  SLSA provenance (mode=max)
```

These attestations are registry metadata attached to the published image index. They do not add packages or tools to the Production runtime filesystem. Docker Scout can use this metadata alongside its own image analysis for package, vulnerability, and supply-chain visibility.

The CI workflow warns when Trivy's database is more than 48 hours old and rejects updates older than 72 hours. Downloads must still be within 48 hours. Release scans and promotion retain the 48-hour limit for both timestamps.

The release workflow builds staging tags once and records their immutable index digests. Native amd64/arm64 jobs pull, inventory, scan and test those exact artifacts, including real applications. Reports must contain the complete APK package/version set and a vulnerability database updated/downloaded within 48 hours; fixable HIGH/CRITICAL vulnerabilities block promotion. Package comparisons and a draft GitHub Release are saved before version tags or aliases move. Keyless Cosign signatures are verified before promotion; copying the original index preserves its SBOM/provenance.

To verify a tag-triggered release after publication, use `cosign verify --certificate-identity https://github.com/joaopinto14/Production/.github/workflows/release.yml@refs/tags/v2.1.1 --certificate-oidc-issuer https://token.actions.githubusercontent.com joaopinto14/production@sha256:<digest>`. A manually dispatched run uses the workflow's dispatch branch in the certificate identity (normally `refs/heads/main`); check its recorded run/ref. Always verify an immutable digest and the expected workflow identity.

Attestations are intentionally enabled only for registry release targets. Local and test builds remain compatible with Docker engines using image stores that do not support attestations.

---

# Testing

Production 2.1 includes an extensive automated test suite.

Host prerequisites are Docker with Buildx, a POSIX shell and Python 3. Python is used only for release tooling/tests and is not installed in the runtime images.

If the Linux host can reach registries/GitHub but the Docker bridge cannot, create a separate test builder with `MULTIARCH_BUILDER=production-local-host MULTIARCH_BUILDER_NETWORK=host ./tests/multiarch-build.sh` and use `COMPOSER_NETWORK=host` for real Laravel tests. These optional overrides affect host-side build/test containers. The preflight retains actual network/build errors instead of assuming every failure is missing QEMU.

To compare existing local amd64 images during release preparation:

```bash
python3 scripts/package-report.py --previous-version 2.1.0 --version 2.1.1 \
  --repository production --platforms linux/amd64 --local --output reports/package-changes
```

Without `--local`, the tool pulls registry images and compares both supported architectures by default. It reads package inventories without starting the images. The release workflow uses staging metadata to select the exact image digests before public tag promotion. See [the release procedure](SUPPORT.md#publishing-a-maintenance-correction).

## Fast tests

```bash
./tests/test-fast.sh
```

Useful during normal development.

## Full test suite

```bash
./tests/test-all.sh
```

The full suite validates, among other things:

- all six image variants;
- image contracts;
- health checks;
- Nginx;
- PHP-FPM;
- runtime configuration;
- concurrent PHP requests;
- logging;
- crash handling;
- signal handling;
- hardened runtime operation;
- image-size regression budgets.

## Release validation

```bash
./tests/test-release.sh
```

Release validation additionally includes:

- clean no-cache builds;
- a real Generic PHP application;
- a real Laravel application;
- PHP 8.3, 8.4, and 8.5;
- restart stability;
- zombie-process detection;
- `linux/amd64` builds;
- `linux/arm64` builds.

---

# Support and maintenance

See [SUPPORT.md](SUPPORT.md) for the maintained PHP/Alpine matrix, upstream support
limits, reviewed base-digest updates and manual maintenance updates.

CI only builds, tests and scans changes on `dev`, `main` and pull requests.
Successful main CI starts Release, which prepares the version and runs the
publication gates in the same workflow. A pending version is recovered using its
original tag and tested candidate digests, even if main has advanced; newer source
changes require a new version. Maintainers prepare version changes in a reviewed pull
request. There are no scheduled package updates. See the
[release procedure](docs/RELEASING.md#manual-package-updates).

The Alpine base is pinned by multi-architecture index digest; APK package versions
are still refreshed at build time and recorded in inventories. Maintenance fixes
receive a new stable version. The release workflow refuses conflicting version digests; recovery only reuses
the same validated artifacts.

---

# Migrating from 1.1.3 to 2.0.0

Production 2.0.0 is a major evolution from **1.1.3** and contains breaking changes that should be reviewed before upgrading.

## Quick migration summary

| Area | 1.1.3 | 2.0.0 |
|---|---|---|
| PHP | PHP 8.3 | PHP 8.3, 8.4, and 8.5 |
| Variants | One image | Generic + Laravel |
| Internal port | `80` | `8080` |
| Process manager | Supervisor | Production's lightweight runtime manager |
| Runtime user | Privileged startup | `www` non-root |
| Document root variable | `INDEX_PATH` | `DOCUMENT_ROOT` |
| PHP memory variable | `MEMORY_LIMIT` | `PHP_MEMORY_LIMIT` |
| Runtime extension installation | `PHP_EXTENSIONS` | Removed; extensions are installed at image build time |
| Extra processes | `SUPERVISOR_CONF` | Separate containers / explicit CLI commands |
| Permissions | `chown -R` at startup | Permissions prepared during build/deployment |
| Logs | Files under `/var/log` | stdout/stderr |
| Health check | `/` on port 80 | `/healthz` on port 8080 |
| Architectures | No validated release matrix | `linux/amd64` + `linux/arm64` |

---

## 1. Internal port changed from 80 to 8080

### 1.1.3

```bash
docker run -p 80:80 joaopinto14/production:1.1.3
```

### 2.0.0

```bash
docker run -p 8080:8080 joaopinto14/production:2.0.0-php8.5
```

If you use a reverse proxy, update the backend/service port to:

```text
8080
```

---

## 2. `INDEX_PATH` was replaced by `DOCUMENT_ROOT`

### Before

```yaml
environment:
  INDEX_PATH: /var/www/html/public
```

### Now

```yaml
environment:
  DOCUMENT_ROOT: /var/www/html/public
```

For the Laravel variant, you usually do not need to set this variable because the default is already:

```text
/var/www/html/public
```

---

## 3. `MEMORY_LIMIT` was replaced by `PHP_MEMORY_LIMIT`

### Before

```yaml
environment:
  MEMORY_LIMIT: 256M
```

### Now

```yaml
environment:
  PHP_MEMORY_LIMIT: 256M
```

`UPLOAD_MAX_SIZE` and `TIMEZONE` remain available.

---

## 4. `PHP_EXTENSIONS` was removed

In 1.1.3, additional PHP extensions could be installed at container startup:

```yaml
environment:
  PHP_EXTENSIONS: pdo_mysql
```

This behavior has been removed in 2.0.0.

PHP extensions are now installed when the image is built, making startup:

- faster;
- deterministic;
- reproducible;
- compatible with non-root and read-only runtime operation.

The Laravel variant already includes MySQL, PostgreSQL, SQLite, and Redis support.

---

## 5. Supervisor was removed

Production 1.1.3 used Supervisor to manage processes.

Production 2.0.0 replaces Supervisor with a very small POSIX runtime manager that only manages:

```text
Nginx
PHP-FPM
```

As a result, this configuration was removed:

```text
SUPERVISOR_CONF
```

Queue workers and schedulers should run as separate containers or services.

### Before

A single container could use Supervisor to manage additional application processes.

### Now

```yaml
services:
  web:
    image: joaopinto14/production:2.0.0-laravel-php8.5

  queue:
    image: joaopinto14/production:2.0.0-laravel-php8.5
    command: php artisan queue:work
    healthcheck:
      disable: true

  scheduler:
    image: joaopinto14/production:2.0.0-laravel-php8.5
    command: php artisan schedule:work
    healthcheck:
      disable: true
```

---

## 6. The container now runs as non-root

Production 2.0.0 runs as:

```text
www
```

Applications should no longer depend on root privileges during startup.

This improves runtime security but means mounted volume permissions must be correct before the container starts.

Starting with Production 2.0.3, the official images use a stable runtime identity:

```text
www = 10001:10001
```

For Laravel bind mounts, prepare `storage/` and `bootstrap/cache/` for that UID/GID on the host.

---

## 7. Automatic `chown -R` was removed

Production 1.1.3 could recursively change ownership under `/var/www/html` during startup.

Production 2.0.0 no longer does this.

Application permissions must be prepared before startup.

For Laravel, make sure these directories are writable:

```text
storage/
bootstrap/cache/
```

---

## 8. Logs now use stdout/stderr

Instead of relying on log files inside the container, use:

```bash
docker logs -f <container-name>
```

This is now the standard way to consume Production runtime logs.

---

## 9. The health check endpoint changed

### 1.1.3

```text
http://container/
```

on port 80.

### 2.0.0

```text
http://container:8080/healthz
```

Expected response:

```text
ok
```

---

## 10. Generic and Laravel are now separate variants

Production 1.1.3 used a single image approach.

Production 2.0.0 lets you choose the runtime that matches your application.

### General PHP application

```text
joaopinto14/production:2.0.0-php8.5
```

### Laravel application

```text
joaopinto14/production:2.0.0-laravel-php8.5
```

This keeps the Generic image smaller and avoids installing Laravel-specific extensions in applications that do not need them.

---

## 11. PHP 8.3, 8.4, and 8.5 are available

### Generic

```text
joaopinto14/production:2.0.0-php8.3
joaopinto14/production:2.0.0-php8.4
joaopinto14/production:2.0.0-php8.5
```

### Laravel

```text
joaopinto14/production:2.0.0-laravel-php8.3
joaopinto14/production:2.0.0-laravel-php8.4
joaopinto14/production:2.0.0-laravel-php8.5
```

---

# Complete migration example

## Production 1.1.3

```yaml
services:
  web:
    image: joaopinto14/production:1.1.3
    ports:
      - "80:80"
    volumes:
      - ./:/var/www/html
    environment:
      INDEX_PATH: /var/www/html/public
      MEMORY_LIMIT: 256M
      UPLOAD_MAX_SIZE: 32M
      PHP_EXTENSIONS: pdo_mysql
      TIMEZONE: Europe/Lisbon
```

## Production 2.0.0 — Laravel

```yaml
services:
  web:
    image: joaopinto14/production:2.0.0-laravel-php8.5
    ports:
      - "8080:8080"
    volumes:
      - ./:/var/www/html:ro
      - ./storage:/var/www/html/storage
      - ./bootstrap/cache:/var/www/html/bootstrap/cache
    environment:
      PHP_MEMORY_LIMIT: 256M
      UPLOAD_MAX_SIZE: 32M
      TIMEZONE: Europe/Lisbon
```

The following 1.1.3 settings are no longer used:

```text
INDEX_PATH
MEMORY_LIMIT
PHP_EXTENSIONS
SUPERVISOR_CONF
```

They are replaced, when applicable, by:

```text
DOCUMENT_ROOT
PHP_MEMORY_LIMIT
```

---

# Production 2.1 philosophy

Production 2.1 follows one simple rule:

> **The build prepares the application. Production runs the application.**

Tools that are only needed to build or develop the project stay outside the final runtime image.

This keeps the image smaller, more deterministic, and better suited for production deployments.

---

## Memory limit validation

Startup checks the effective PHP memory limit before running web or CLI commands.
Use a positive size that PHP can apply or `-1` for unlimited memory. Values such
as `0` or `1` fail startup. The limit applies per PHP execution.

## Extra packages at startup

For permanent dependencies, install packages in a derived image and return to
`USER www` before deployment. For example, build this once in your pipeline
and scan the resulting image.

```dockerfile
FROM joaopinto14/production:2.1.1-laravel-php8.5
USER root
RUN apk add --no-cache curl git
USER www
```

Even without extra packages, a UID 0 override now drops to www for both web
and CLI commands. Check writable mount ownership before upgrading. Other
nonzero UIDs are preserved. The startup package option depends on APK network
access on each start and runs before Tini. Allow time for setup in startup probes.


Set `EXTRA_PACKAGES` to whitespace-separated Alpine package names to install
packages before starting a web or CLI service. This works in Generic and Laravel
images. Opt in to root startup explicitly; after installation, Production drops
to `www` before starting Tini and the application.

Starting with 2.1.1, web services that start as root transfer ownership of
Docker's anonymous stdout and stderr pipes to `www` so Nginx and PHP-FPM can
reopen them. Remove any temporary entrypoint used to change log permissions
when upgrading from 2.1.0.

```yaml
services:
  app:
    stop_grace_period: 40s
    image: joaopinto14/production:2.1.1-laravel-php8.5
    user: "0:0"
    environment:
      EXTRA_PACKAGES: "curl git"
    volumes:
      - ./app:/var/www/html
    ports:
      - "8080:8080"
```

The root filesystem must be writable and the configured Alpine repositories must
be reachable. Installation failure stops startup. Only package names are accepted;
options, version constraints, URLs and shell commands are rejected. PHP extension
package names must match the image's PHP version (for example `php85-soap`).
Startup installation may require Docker's default capabilities; hardened settings
such as `cap_drop: [ALL]` can prevent installation or switching to `www`.

Packages live in the container's writable layer, not in the original image. The
installation command runs on every start; recreating the container installs them
again. Startup packages are outside the published image's SBOM and scan results.
For reproducible deployments, install packages in a derived image at build time.
Without `EXTRA_PACKAGES`, the default non-root, read-only-compatible startup is
unchanged. Overriding the entrypoint bypasses this setup; use `production`.

# License

See [`LICENSE.md`](LICENSE.md) for license information.

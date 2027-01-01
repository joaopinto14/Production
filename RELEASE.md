# Production 2.1.0 — Simpler Laravel services

Run Generic and Laravel on PHP 8.3, 8.4 and 8.5, on amd64 and ARM64.

## Runtime updates

The base moves to Alpine 3.25.1. PHP 8.5 remains the default. Laravel uses
Redis 6.4.0, igbinary 3.2.16 and MessagePack 3.0.2 built from verified PECL
archives to avoid distribution release candidates. Review shared cache and
session compatibility before rolling out across mixed application versions.

## Laravel commands

Laravel images now accept `scheduler`, `queue` and `artisan` directly. For
example, `command: ["scheduler"]` runs `php artisan schedule:work`, and
`command: ["queue", "--tries=3"]` runs `php artisan queue:work --tries=3`.
Full commands such as `php artisan schedule:work` remain supported.

The image entrypoint is now the stable executable `production`, which starts
Tini with subreaper support before configuring and executing the requested
command. Existing Swarm/Portainer services with a saved `php artisan` entrypoint
override must replace it with `entrypoint: ["production"]`; otherwise Docker
continues to bypass the image entrypoint. New services can omit this override.

## Optional startup packages

Generic and Laravel images accept `EXTRA_PACKAGES`, a whitespace-separated list
of Alpine package names (for example `curl git`). Set `user: "0:0"` explicitly
and provide a writable root filesystem and repository access. Installation runs
before service startup; errors stop the container. Production then switches to
`www` before starting Tini and the requested command. The default user remains
`www`. Installed packages affect the container layer and are outside the
published image's SBOM and scans; build a derived image for reproducible packages.

## Upgrade checks

- Explicit UID 0 overrides drop to `www` even without extra packages. Check
  volume ownership and maintenance commands before upgrading.
- Keep permanent dependencies in a derived image for offline starts.
- Use positive decimal limits without leading zeros. Only `PHP_MEMORY_LIMIT`
  accepts `-1`. Startup verifies `memory_limit`, `upload_max_filesize` and
  `post_max_size` before executing web or CLI commands.
- Set `stop_grace_period: 40s` for the default 30-second web shutdown.
- Nginx access logs retain the original request path and omit the query and
  Referer field. Update log consumers that expect `http_referer`.

## Automatic health checks

Web containers retain the PHP-FPM-backed `/readyz` readiness probe. CLI containers
check that their foreground process remains alive; they no longer require the
HTTP health check to be disabled. This is process liveness, not confirmation of
scheduler progress, queue throughput, or database availability. Application-level
health checks can still replace or disable it.

## Validation and release integrity

Service tests exercise all three PHP versions, argument preservation, explicit
Swarm-style entrypoints, application exit codes, signal forwarding, read-only
filesystems and adopted orphan collection while the service stays alive. The
existing web, security and release gates remain required.

Version 2.0.4 tags and digests remain immutable. Publication of 2.1.0 requires the
normal native amd64/ARM64 scans and runtime tests, package/source comparisons,
SBOM/provenance verification and signing of the exact promoted indexes. This
file describes the target release; it is not evidence of publication.

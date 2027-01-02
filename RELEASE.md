# Production 2.1.1 — Docker logging after root startup

This patch fixes web startup for Generic and Laravel containers launched with
`user: "0:0"`, including services that install `EXTRA_PACKAGES`.

## What changed

Docker can create stdout and stderr pipes that only root can reopen. In 2.1.0,
Nginx and PHP-FPM could fail with `Permission denied` on `/dev/stderr` or
`/proc/self/fd/2` after switching to `www`. PHP-FPM then exited with status 78.

The web entrypoint now transfers ownership of those anonymous pipes to `www`
before dropping privileges. It leaves files, devices and application mounts
untouched. Default non-root startup and CLI commands are unchanged.

## Upgrading from 2.1.0

- Recreate web containers with the matching 2.1.1 image. Keep `user: "0:0"`
  if you install packages at startup.
- Remove any temporary entrypoint that changes log pipe ownership. Use the
  image default or `entrypoint: ["production"]` for a saved Swarm override.
- Check `/readyz` and confirm that Nginx access logs and PHP errors reach Docker.
  Scheduler and queue services need no configuration changes.

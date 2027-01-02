#!/bin/sh
set -eu

# Keep one stable entrypoint name for Docker, Compose and Swarm overrides.
if [ "$#" -eq 0 ]; then
    set -- /usr/local/bin/production-runtime
fi

# Package installation is opt-in and requires an explicitly privileged startup.
# Split only on whitespace; never expand globs or evaluate shell expressions.
if [ -n "${EXTRA_PACKAGES:-}" ]; then
    [ "$(id -u)" = 0 ] || {
        echo '[Production] ERROR: EXTRA_PACKAGES requires user: "0:0" and a writable root filesystem.' >&2
        exit 1
    }
    (
        set -f
        set -- ${EXTRA_PACKAGES}
        [ "$#" -gt 0 ] || {
            echo '[Production] ERROR: EXTRA_PACKAGES must contain package names.' >&2
            exit 1
        }
        for package do
            case "$package" in
                [a-zA-Z0-9]*) ;;
                *) echo '[Production] ERROR: Invalid EXTRA_PACKAGES package name.' >&2; exit 1 ;;
            esac
            case "$package" in
                *[!a-zA-Z0-9._+-]*)
                    echo '[Production] ERROR: EXTRA_PACKAGES accepts whitespace-separated package names only.' >&2
                    exit 1
                    ;;
            esac
        done
        apk add --no-cache -- "$@"
    ) || exit 1
fi

# Root is used only for setup; application commands always run as www.
if [ "$(id -u)" = 0 ]; then
    case "$1" in
        /usr/local/bin/production-runtime|production-runtime)
            # Nginx and FPM reopen Docker's root-owned log pipes as www.
            # Inspect the parent shell's descriptors (stdout inside $() is
            # a different pipe). Never change redirected files or devices.
            for fd in 1 2; do
                case "$(readlink "/proc/$$/fd/$fd")" in
                    pipe:*) chown www:www "/proc/self/fd/$fd" ;;
                esac
            done
            ;;
    esac
    exec /sbin/su-exec www:www /sbin/tini -s -- /usr/local/bin/entrypoint.sh "$@"
fi

exec /sbin/tini -s -- /usr/local/bin/entrypoint.sh "$@"

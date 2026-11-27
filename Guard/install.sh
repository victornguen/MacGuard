#!/bin/bash
set -euo pipefail

SOURCE_DIR="$(cd "$(dirname "$0")" && pwd -P)"
PREFIX="${DESTDIR:-}"
GUARD_LAUNCHCTL="${GUARD_LAUNCHCTL:-/bin/launchctl}"

if [[ -z "$PREFIX" && "$(/usr/bin/id -u)" -ne 0 ]]; then
    printf 'run the live installer with sudo\n' >&2
    exit 1
fi

/usr/bin/install -d -m 0755 "$PREFIX/usr/local/libexec/macos-guard"
/usr/bin/install -m 0755 "$SOURCE_DIR/macos-guard.sh" "$PREFIX/usr/local/libexec/macos-guard/macos-guard.sh"
/usr/bin/install -d -m 0755 "$PREFIX/Library/LaunchDaemons"
/usr/bin/install -m 0644 "$SOURCE_DIR/local.macos-guard.plist" "$PREFIX/Library/LaunchDaemons/local.macos-guard.plist"
/usr/bin/install -d -m 0700 "$PREFIX/var/db/macos-guard"
/usr/bin/touch "$PREFIX/var/db/macos-guard/stdout.log" "$PREFIX/var/db/macos-guard/stderr.log"
/bin/chmod 0600 "$PREFIX/var/db/macos-guard/stdout.log" "$PREFIX/var/db/macos-guard/stderr.log"

if [[ -z "$PREFIX" ]]; then
    "$GUARD_LAUNCHCTL" bootout system/local.macos-guard >/dev/null 2>&1 || true
    "$GUARD_LAUNCHCTL" bootstrap system /Library/LaunchDaemons/local.macos-guard.plist
    /usr/local/libexec/macos-guard/macos-guard.sh contain
fi

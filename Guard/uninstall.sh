#!/bin/bash
set -euo pipefail

PREFIX="${DESTDIR:-}"
GUARD_LAUNCHCTL="${GUARD_LAUNCHCTL:-/bin/launchctl}"

if [[ -z "$PREFIX" && "$(/usr/bin/id -u)" -ne 0 ]]; then
    printf 'run the live uninstaller with sudo\n' >&2
    exit 1
fi

if [[ -z "$PREFIX" ]]; then
    "$GUARD_LAUNCHCTL" bootout system/local.macos-guard >/dev/null 2>&1 || true
fi

/bin/rm -rf "$PREFIX/usr/local/libexec/macos-guard"
/bin/rm -f "$PREFIX/Library/LaunchDaemons/local.macos-guard.plist"
/bin/rm -rf "$PREFIX/var/db/macos-guard"

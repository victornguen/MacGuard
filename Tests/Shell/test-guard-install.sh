#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../.."
TMP="$(mktemp -d /tmp/macguard-install.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
STAGE="$TMP/stage"
mkdir -p "$STAGE"

cat > "$TMP/launchctl-stub" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "$TMP/launchctl-calls"
exit 99
EOF
chmod 0755 "$TMP/launchctl-stub"

DESTDIR="$STAGE" GUARD_LAUNCHCTL="$TMP/launchctl-stub" Guard/install.sh
SCRIPT="$STAGE/usr/local/libexec/macos-guard/macos-guard.sh"
PLIST="$STAGE/Library/LaunchDaemons/local.macos-guard.plist"
STATE="$STAGE/var/db/macos-guard"

[[ -x "$SCRIPT" ]]
[[ -f "$PLIST" ]]
[[ -d "$STATE" ]]
[[ "$(stat -f '%Lp' "$SCRIPT")" == 755 ]]
[[ "$(stat -f '%Lp' "$PLIST")" == 644 ]]
[[ "$(stat -f '%Lp' "$STATE")" == 700 ]]
[[ "$(plutil -extract Label raw "$PLIST")" == local.macos-guard ]]
[[ "$(plutil -extract RunAtLoad raw "$PLIST")" == true ]]
[[ "$(plutil -extract StartInterval raw "$PLIST")" == 300 ]]
[[ "$(plutil -extract ProgramArguments.0 raw "$PLIST")" == /usr/local/libexec/macos-guard/macos-guard.sh ]]
[[ "$(plutil -extract ProgramArguments.1 raw "$PLIST")" == contain ]]
[[ ! -e "$TMP/launchctl-calls" ]]

mkdir -p "$STAGE/Library/LaunchAgents" "$STAGE/Users/test/Library/Application Support/MacGuard"
printf 'vendor\n' > "$STAGE/Library/LaunchAgents/vendor.plist"
printf 'history\n' > "$STAGE/Users/test/Library/Application Support/MacGuard/connections.jsonl"
printf 'state\n' > "$STATE/services.tsv"

DESTDIR="$STAGE" GUARD_LAUNCHCTL="$TMP/launchctl-stub" Guard/uninstall.sh
[[ ! -e "$STAGE/usr/local/libexec/macos-guard" ]]
[[ ! -e "$PLIST" ]]
[[ ! -e "$STATE" ]]
[[ -f "$STAGE/Library/LaunchAgents/vendor.plist" ]]
[[ -f "$STAGE/Users/test/Library/Application Support/MacGuard/connections.jsonl" ]]
[[ ! -e "$TMP/launchctl-calls" ]]

printf 'guard install tests passed\n'

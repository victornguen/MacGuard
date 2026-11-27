#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../.."
source Guard/macos-guard.sh

TMP="$(mktemp -d /tmp/macguard-contain.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/system" "$TMP/agents" "$TMP/home/Library/LaunchAgents" "$TMP/state"

cat > "$TMP/system/assistd.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>Label</key><string>com.aetherpal.assist.xpc.plist</string>
  <key>ProgramArguments</key><array><string>/Library/Application Support/Assist/assistd</string></array>
</dict></plist>
PLIST

cat > "$TMP/agents/assistcore.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>Label</key><string>com.aetherpal.assist.core.plist</string>
  <key>ProgramArguments</key><array><string>/Applications/Assist.app/Contents/Resources/Core/AssistCore</string></array>
</dict></plist>
PLIST

GUARD_SYSTEM_DIR="$TMP/system"
GUARD_AGENTS_DIR="$TMP/agents"
GUARD_STATE_DIR="$TMP/state"
ASSIST_STATE=enabled
CORE_STATE=disabled
EUID_TO_RETURN=0
FAIL_DISABLE=''
RUNNING_ASSISTD=1

guard_euid() { printf '%s\n' "$EUID_TO_RETURN"; }
guard_console_uid() { printf '503\n'; }
guard_console_home() { printf '%s\n' "$TMP/home"; }
guard_audit_services() {
    printf 'SERVICE\tsystem\tcom.aetherpal.assist.xpc.plist\t%s\t61660\t%s\t/Library/Application Support/Assist/assistd\n' "$ASSIST_STATE" "$TMP/system/assistd.plist"
    printf 'SERVICE\tgui/503\tcom.aetherpal.assist.core.plist\t%s\t0\t%s\t/Applications/Assist.app/Contents/Resources/Core/AssistCore\n' "$CORE_STATE" "$TMP/agents/assistcore.plist"
}
guard_ps() {
    if [[ "$RUNNING_ASSISTD" -eq 1 ]]; then
        printf '61660 root /Library/Application Support/Assist/assistd\n'
    fi
    printf '1264 negun.victor /usr/libexec/assistantd\n'
}
guard_lsof_pid() { return 0; }
guard_kill_pid() { printf 'kill %s\n' "$1" >> "$TMP/launchctl.log"; }
guard_launchctl() {
    printf '%s\n' "$*" >> "$TMP/launchctl.log"
    case "$1" in
        disable)
            [[ -n "$FAIL_DISABLE" && "$2" == "$FAIL_DISABLE"* ]] && return 1
            return 0
            ;;
        bootout|enable|bootstrap) return 0 ;;
        print) return 1 ;;
        print-disabled) return 0 ;;
        *) return 1 ;;
    esac
}

reset_logs() { : > "$TMP/launchctl.log"; }

EUID_TO_RETURN=501
reset_logs
if guard_contain; then
    printf 'unprivileged containment unexpectedly succeeded\n' >&2
    exit 1
fi
[[ ! -s "$TMP/launchctl.log" ]]
EUID_TO_RETURN=0

reset_logs
guard_contain
[[ -f "$GUARD_STATE_DIR/services.tsv" ]]
[[ "$(wc -l < "$GUARD_STATE_DIR/services.tsv" | tr -d ' ')" == 1 ]]
expected_state=$'system\tcom.aetherpal.assist.xpc.plist\t'"$TMP/system/assistd.plist"
[[ "$(cat "$GUARD_STATE_DIR/services.tsv")" == "$expected_state" ]]
while IFS= read -r command; do
    [[ "$command" != *gui/503* ]] && continue
    printf 'disabled preexisting service was changed: %s\n' "$command" >&2
    exit 1
done < "$TMP/launchctl.log"

guard_contain
[[ "$(wc -l < "$GUARD_STATE_DIR/services.tsv" | tr -d ' ')" == 1 ]]

reset_logs
CORE_STATE=enabled
FAIL_DISABLE=system
if guard_contain; then
    printf 'partial failure unexpectedly returned success\n' >&2
    exit 1
fi
while IFS= read -r command; do
    case "$command" in
        "disable gui/503/com.aetherpal.assist.core.plist") found=1 ;;
    esac
done < "$TMP/launchctl.log"
[[ "${found:-0}" -eq 1 ]]
[[ "$(wc -l < "$GUARD_STATE_DIR/services.tsv" | tr -d ' ')" == 2 ]]
FAIL_DISABLE=''
CORE_STATE=disabled

ASSIST_STATE=enabled
RUNNING_ASSISTD=1
if guard_verify; then
    printf 'verify ignored a remaining service\n' >&2
    exit 1
fi
ASSIST_STATE=disabled
RUNNING_ASSISTD=0
guard_verify

printf '%s\n' "$expected_state" > "$GUARD_STATE_DIR/services.tsv"
reset_logs
guard_restore
while IFS= read -r command; do
    case "$command" in
        *gui/503*) printf 'restore enabled an unrecorded service: %s\n' "$command" >&2; exit 1 ;;
    esac
done < "$TMP/launchctl.log"
for expected in \
    'enable system/com.aetherpal.assist.xpc.plist' \
    "bootstrap system $TMP/system/assistd.plist"; do
    found=0
    while IFS= read -r command; do
        [[ "$command" == "$expected" ]] && found=1
    done < "$TMP/launchctl.log"
    [[ "$found" -eq 1 ]] || { printf 'missing restore command: %s\n' "$expected" >&2; exit 1; }
done

cp "$GUARD_STATE_DIR/services.tsv" "$TMP/valid-state"
cat > "$GUARD_STATE_DIR/services.tsv" <<EOF
system	com.aetherpal.assist.xpc.plist	$TMP/system/assistd.plist	extra
bogus	com.aetherpal.assist.xpc.plist	$TMP/system/assistd.plist
system	com.apple.assistant_service	$TMP/system/assistd.plist
system	com.aetherpal.assist.xpc.plist	/tmp/evil.plist
EOF
reset_logs
if guard_restore; then
    printf 'malformed restoration state unexpectedly succeeded\n' >&2
    exit 1
fi
[[ ! -s "$TMP/launchctl.log" ]]
mv "$TMP/valid-state" "$GUARD_STATE_DIR/services.tsv"

printf 'guard containment tests passed\n'

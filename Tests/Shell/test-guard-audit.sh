#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../.."
source Guard/macos-guard.sh

TMP="$(mktemp -d /tmp/macguard-audit.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/system" "$TMP/agents" "$TMP/home/Library/LaunchAgents"

cat > "$TMP/system/mismatched-name.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>Label</key><string>com.ws1.hub.hubd</string>
  <key>ProgramArguments</key><array><string>/Library/Application Support/AirWatch/hubd</string></array>
</dict></plist>
PLIST

cat > "$TMP/agents/assist.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>Label</key><string>com.aetherpal.assist.core.plist</string>
  <key>ProgramArguments</key><array><string>/Applications/Assist.app/Contents/Resources/Core/AssistCore</string></array>
</dict></plist>
PLIST

cat > "$TMP/agents/assistant.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>Label</key><string>com.apple.assistant_service</string>
  <key>ProgramArguments</key><array><string>/usr/libexec/assistantd</string></array>
</dict></plist>
PLIST

cat > "$TMP/agents/malformed.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>Label</key><string>com.aetherpal.assist.xpc.plist</string>
</dict></plist>
PLIST

GUARD_SYSTEM_DIR="$TMP/system"
GUARD_AGENTS_DIR="$TMP/agents"
GUARD_STATE_DIR="$TMP/state"
guard_console_uid() { printf '503\n'; }
guard_console_home() { printf '%s\n' "$TMP/home"; }
guard_launchctl() {
    printf '%s\n' "$*" >> "$TMP/launchctl.log"
    case "$*" in
        "print-disabled system") printf '\t\t"com.ws1.hub.hubd" => disabled\n' ;;
        "print-disabled gui/503") printf '\t\t"com.aetherpal.assist.core.plist" => enabled\n' ;;
        "print system/com.ws1.hub.hubd") return 1 ;;
        "print gui/503/com.aetherpal.assist.core.plist") printf '\tpid = 61822\n' ;;
        disable\ *|bootout\ *|enable\ *|bootstrap\ *) return 99 ;;
        *) return 1 ;;
    esac
}
guard_ps() {
    printf 'call\n' >> "$TMP/ps-calls"
    printf '61822 negun.victor /Applications/Assist.app/Contents/Resources/Core/AssistCore\n'
    printf '1264 negun.victor /usr/libexec/assistantd\n'
}
guard_lsof_pid() {
    test "$1" = 61822 || return 0
    printf 'p61822\ncAssistCore\nf9\nPTCP\nn127.0.0.1:1234->193.232.108.153:443\nTST=ESTABLISHED\n'
}

OUTPUT="$(guard_audit)"

assert_line() {
    local expected="$1" line
    while IFS= read -r line; do
        [[ "$line" == "$expected" ]] && return 0
    done <<< "$OUTPUT"
    printf 'missing line: %s\noutput:\n%s\n' "$expected" "$OUTPUT" >&2
    return 1
}

assert_line $'SERVICE\tsystem\tcom.ws1.hub.hubd\tdisabled\t0\t'"$TMP"$'/system/mismatched-name.plist\t/Library/Application Support/AirWatch/hubd'
assert_line $'SERVICE\tgui/503\tcom.aetherpal.assist.core.plist\tenabled\t61822\t'"$TMP"$'/agents/assist.plist\t/Applications/Assist.app/Contents/Resources/Core/AssistCore'
assert_line $'PROCESS\t61822\tnegun.victor\t/Applications/Assist.app/Contents/Resources/Core/AssistCore'
assert_line $'SOCKET\t61822\tTCP\t127.0.0.1:1234\t193.232.108.153:443'
[[ "$OUTPUT" != *assistantd* ]]
[[ "$OUTPUT" != *malformed.plist* ]]

while IFS= read -r line; do
    IFS=$'\t' read -r -a fields <<< "$line"
    case "${fields[0]}" in
        SERVICE) expected=7 ;;
        PROCESS) expected=4 ;;
        SOCKET) expected=5 ;;
        *) printf 'unknown record: %s\n' "$line" >&2; exit 1 ;;
    esac
    [[ "${#fields[@]}" -eq "$expected" ]] || { printf 'bad field count: %s\n' "$line" >&2; exit 1; }
done <<< "$OUTPUT"

[[ -s "$TMP/launchctl.log" ]]
while IFS= read -r command; do
    case "${command%% *}" in
        disable|bootout|enable|bootstrap) printf 'mutating command: %s\n' "$command" >&2; exit 1 ;;
    esac
done < "$TMP/launchctl.log"

[[ "$(wc -l < "$TMP/ps-calls" | tr -d ' ')" == 1 ]]
! grep -F '/usr/bin/tr' Guard/macos-guard.sh >/dev/null

printf 'guard audit tests passed\n'

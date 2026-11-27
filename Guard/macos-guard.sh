#!/bin/bash

GUARD_SYSTEM_DIR="${GUARD_SYSTEM_DIR:-/Library/LaunchDaemons}"
GUARD_AGENTS_DIR="${GUARD_AGENTS_DIR:-/Library/LaunchAgents}"
GUARD_STATE_DIR="${GUARD_STATE_DIR:-/var/db/macos-guard}"

guard_euid() {
    /usr/bin/id -u
}

guard_console_uid() {
    /usr/bin/stat -f '%u' /dev/console
}

guard_console_home() {
    local uid user
    uid="$(guard_console_uid)" || return 1
    user="$(/usr/bin/id -un "$uid" 2>/dev/null)" || return 1
    /usr/bin/dscl . -read "/Users/$user" NFSHomeDirectory 2>/dev/null | /usr/bin/awk '{print $2}'
}

guard_launchctl() {
    /bin/launchctl "$@"
}

guard_ps() {
    /bin/ps -axo pid=,user=,comm=
}

guard_kill_pid() {
    /bin/kill -TERM "$1"
}

guard_lsof_pid() {
    /usr/sbin/lsof -a -p "$1" -nP -i -F pcPnT 2>/dev/null
}

guard_target_executable() {
    local name="${1##*/}"
    shopt -s nocasematch
    case "$name" in
        assist|assistcore|assistd|awremotemanagementdaemon|awremotetunnelagent|hubd) return 0 ;;
        *) return 1 ;;
    esac
}

guard_target_label() {
    case "$1" in
        com.aetherpal.assist.core.plist|com.aetherpal.assist.xpc.plist|com.ws1.hub.hubd|com.airwatch.airwatchd) return 0 ;;
        *) return 1 ;;
    esac
}

guard_service_info() {
    local domain="$1" label="$2" line output state=unknown pid=0

    while IFS= read -r line; do
        case "$line" in
            *"\"$label\" => disabled"*) state=disabled ;;
            *"\"$label\" => enabled"*) state=enabled ;;
        esac
    done < <(guard_launchctl print-disabled "$domain" 2>/dev/null)

    if output="$(guard_launchctl print "$domain/$label" 2>/dev/null)"; then
        [[ "$state" == unknown ]] && state=enabled
        pid="$(/usr/bin/awk '$1 == "pid" && $2 == "=" { print $3; exit }' <<< "$output")"
        pid="${pid:-0}"
    else
        [[ "$state" == enabled || "$state" == unknown ]] && state=not-loaded
    fi

    printf '%s %s\n' "$state" "$pid"
}

guard_scan_plist_dir() {
    local domain="$1" directory="$2" plist label program info state pid
    for plist in "$directory"/*.plist; do
        [[ -f "$plist" ]] || continue
        label="$(/usr/bin/plutil -extract Label raw "$plist" 2>/dev/null)" || continue
        program="$(/usr/bin/plutil -extract ProgramArguments.0 raw "$plist" 2>/dev/null)" || continue
        [[ -n "$label" && -n "$program" ]] || continue
        if ! guard_target_label "$label" && ! guard_target_executable "$program"; then
            continue
        fi

        info="$(guard_service_info "$domain" "$label")"
        state="${info%% *}"
        pid="${info##* }"
        printf 'SERVICE\t%s\t%s\t%s\t%s\t%s\t%s\n' "$domain" "$label" "$state" "$pid" "$plist" "$program"
    done
}

guard_audit_services() {
    local uid home
    guard_scan_plist_dir system "$GUARD_SYSTEM_DIR"

    uid="$(guard_console_uid 2>/dev/null)" || uid=0
    if [[ "$uid" =~ ^[0-9]+$ && "$uid" -gt 0 ]]; then
        guard_scan_plist_dir "gui/$uid" "$GUARD_AGENTS_DIR"
        home="$(guard_console_home 2>/dev/null)" || home=""
        if [[ -n "$home" ]]; then
            guard_scan_plist_dir "gui/$uid" "$home/Library/LaunchAgents"
        fi
    fi
}

guard_audit_processes() {
    local pid user path
    while IFS=' ' read -r pid user path; do
        [[ -n "$pid" && -n "$path" ]] || continue
        if guard_target_executable "$path"; then
            printf 'PROCESS\t%s\t%s\t%s\n' "$pid" "$user" "$path"
        fi
    done < <(guard_ps)
}

guard_print_socket() {
    local pid="$1" fd="$2" transport="$3" name="$4" local_name remote_name=""
    [[ -n "$fd" && -n "$transport" && -n "$name" ]] || return 0
    if [[ "$name" == *'->'* ]]; then
        local_name="${name%%->*}"
        remote_name="${name#*->}"
    else
        local_name="$name"
    fi
    printf 'SOCKET\t%s\t%s\t%s\t%s\n' "$pid" "$transport" "$local_name" "$remote_name"
}

guard_audit_pid_sockets() {
    local pid="$1" field value fd='' transport='' name=''
    while IFS= read -r line; do
        field="${line:0:1}"
        value="${line:1}"
        case "$field" in
            f)
                guard_print_socket "$pid" "$fd" "$transport" "$name"
                fd="$value"
                transport=''
                name=''
                ;;
            P) transport="$value" ;;
            n) name="$value" ;;
        esac
    done < <(guard_lsof_pid "$pid")
    guard_print_socket "$pid" "$fd" "$transport" "$name"
}

guard_audit_sockets() {
    local pid user path
    while IFS=' ' read -r pid user path; do
        [[ -n "$pid" && -n "$path" ]] || continue
        if guard_target_executable "$path"; then
            guard_audit_pid_sockets "$pid"
        fi
    done < <(guard_ps)
}

guard_audit_processes_and_sockets() {
    local pid user path
    while IFS=' ' read -r pid user path; do
        [[ -n "$pid" && -n "$path" ]] || continue
        if guard_target_executable "$path"; then
            printf 'PROCESS\t%s\t%s\t%s\n' "$pid" "$user" "$path"
            guard_audit_pid_sockets "$pid"
        fi
    done < <(guard_ps)
}

guard_audit() {
    guard_audit_services
    guard_audit_processes_and_sockets
}

guard_require_root() {
    if [[ "$(guard_euid)" -ne 0 ]]; then
        printf 'root privileges are required for this operation\n' >&2
        return 1
    fi
}

guard_valid_service() {
    local domain="$1" label="$2" plist="$3" home='' actual_label program
    [[ "$label" =~ ^[A-Za-z0-9_.-]+$ ]] || return 1
    [[ "$plist" == /* && "$plist" != *'..'* && "$plist" != *$'\t'* && "$plist" != *$'\n'* ]] || return 1

    case "$domain" in
        system)
            [[ "$plist" == "$GUARD_SYSTEM_DIR"/* ]] || return 1
            ;;
        gui/*)
            [[ "$domain" =~ ^gui/[0-9]+$ ]] || return 1
            home="$(guard_console_home 2>/dev/null)" || home=''
            if [[ "$plist" != "$GUARD_AGENTS_DIR"/* && ( -z "$home" || "$plist" != "$home/Library/LaunchAgents"/* ) ]]; then
                return 1
            fi
            ;;
        *) return 1 ;;
    esac

    [[ -f "$plist" ]] || return 1
    actual_label="$(/usr/bin/plutil -extract Label raw "$plist" 2>/dev/null)" || return 1
    [[ "$actual_label" == "$label" ]] || return 1
    program="$(/usr/bin/plutil -extract ProgramArguments.0 raw "$plist" 2>/dev/null)" || return 1
    guard_target_label "$actual_label" || guard_target_executable "$program"
}

guard_prepare_state() {
    /bin/mkdir -p "$GUARD_STATE_DIR" || return 1
    /bin/chmod 0700 "$GUARD_STATE_DIR" || return 1
    /usr/bin/touch "$GUARD_STATE_DIR/services.tsv" || return 1
    /bin/chmod 0600 "$GUARD_STATE_DIR/services.tsv"
}

guard_state_contains() {
    local expected="$1" line
    [[ -f "$GUARD_STATE_DIR/services.tsv" ]] || return 1
    while IFS= read -r line; do
        [[ "$line" == "$expected" ]] && return 0
    done < "$GUARD_STATE_DIR/services.tsv"
    return 1
}

guard_record_state() {
    local entry="$1"
    guard_prepare_state || return 1
    if ! guard_state_contains "$entry"; then
        printf '%s\n' "$entry" >> "$GUARD_STATE_DIR/services.tsv" || return 1
    fi
    /bin/chmod 0600 "$GUARD_STATE_DIR/services.tsv"
}

guard_bootout() {
    local output
    if output="$(guard_launchctl bootout "$1" 2>&1)"; then
        return 0
    fi
    case "$output" in
        *'Could not find service'*|*'No such process'*) return 0 ;;
        *) printf '%s\n' "$output" >&2; return 1 ;;
    esac
}

guard_contain() {
    guard_require_root || return 1
    local kind domain label state pid plist program entry output
    local failures=0
    local -a contained_paths=()

    while IFS=$'\t' read -r kind domain label state pid plist program; do
        [[ "$kind" == SERVICE ]] || continue
        [[ "$state" == disabled ]] && continue
        if ! guard_valid_service "$domain" "$label" "$plist"; then
            printf 'invalid target service: %s %s\n' "$domain" "$label" >&2
            failures=$((failures + 1))
            continue
        fi

        if [[ "$state" == enabled ]]; then
            entry="$domain"$'\t'"$label"$'\t'"$plist"
            if ! guard_record_state "$entry"; then
                failures=$((failures + 1))
                continue
            fi
        fi

        if ! guard_launchctl disable "$domain/$label"; then
            printf 'failed to disable %s/%s\n' "$domain" "$label" >&2
            failures=$((failures + 1))
        fi
        if ! guard_bootout "$domain/$label"; then
            failures=$((failures + 1))
        fi
        contained_paths+=("$program")
    done < <(guard_audit_services)

    local user path contained
    while IFS=' ' read -r pid user path; do
        [[ -n "$pid" && -n "$path" ]] || continue
        for contained in "${contained_paths[@]}"; do
            if [[ "$path" == "$contained" ]]; then
                if ! guard_kill_pid "$pid"; then
                    failures=$((failures + 1))
                fi
            fi
        done
    done < <(guard_ps)

    [[ "$failures" -eq 0 ]]
}

guard_verify() {
    local kind domain label state pid plist program user path transport local remote failures=0
    while IFS=$'\t' read -r kind domain label state pid plist program; do
        [[ "$kind" == SERVICE ]] || continue
        if [[ "$state" == enabled ]]; then
            printf 'REMAINING\tSERVICE\t%s\t%s\n' "$domain" "$label"
            failures=$((failures + 1))
        fi
    done < <(guard_audit_services)

    while IFS=$'\t' read -r kind pid first second third; do
        case "$kind" in
            PROCESS)
                printf 'REMAINING\tPROCESS\t%s\t%s\n' "$pid" "$second"
                failures=$((failures + 1))
                ;;
            SOCKET)
                printf 'TARGET_SOCKET\t%s\t%s\t%s\t%s\n' "$pid" "$first" "$second" "$third"
                failures=$((failures + 1))
                ;;
        esac
    done < <(guard_audit_processes_and_sockets)

    [[ "$failures" -eq 0 ]]
}

guard_restore() {
    guard_require_root || return 1
    [[ -f "$GUARD_STATE_DIR/services.tsv" ]] || return 0
    local domain label plist extra failures=0

    while IFS=$'\t' read -r domain label plist extra; do
        [[ -n "$domain" ]] || continue
        if [[ -n "$extra" ]] || ! guard_valid_service "$domain" "$label" "$plist"; then
            printf 'ignoring invalid restoration entry\n' >&2
            failures=$((failures + 1))
            continue
        fi
        if ! guard_launchctl enable "$domain/$label"; then
            failures=$((failures + 1))
            continue
        fi
        if guard_launchctl print "$domain/$label" >/dev/null 2>&1; then
            continue
        fi
        if ! guard_launchctl bootstrap "$domain" "$plist"; then
            failures=$((failures + 1))
        fi
    done < "$GUARD_STATE_DIR/services.tsv"

    [[ "$failures" -eq 0 ]]
}

main() {
    case "${1:-audit}" in
        audit) guard_audit ;;
        contain) guard_contain ;;
        verify) guard_verify ;;
        restore) guard_restore ;;
        *) printf 'usage: %s audit|contain|verify|restore\n' "$0" >&2; return 64 ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi

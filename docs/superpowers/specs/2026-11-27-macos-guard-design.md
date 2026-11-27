# MacGuard design

Date: 2026-11-27
Status: Selected approach B, approved 2026-11-27

## Outcome

MacGuard will give the user a local macOS dashboard for seeing process network activity, retaining connection metadata, inspecting executable signatures, and containing a fixed set of unwanted remote-management services. LuLu will provide per-application outgoing network blocking. The custom app will not decrypt traffic or implement its own network extension.

The initial targets are:

- `Assist`, `AssistCore`, and `assistd`
- `awremotemanagementdaemon`
- `awremotetunnelagent`
- `hubd`

All other applications will be visible in the connection dashboard and manageable through LuLu. A matching name or an invalid signature will be shown as a signal, never presented as proof of malware.

## Current facts and constraints

- The Mac is enrolled in user-approved Workspace ONE MDM at `awds.x5.ru`; MDM can reinstall or re-enable components.
- `hubd` and user-level `AssistCore` are already disabled. Root-level `assistd` still requires an interactive sudo authentication.
- The installed Assist binaries are signed by AetherPal, and Workspace ONE binaries are signed by Wandering WiFi. Valid signatures establish publisher integrity, not authorization for a particular action.
- `awremotemanagementdaemon` and `awremotetunnelagent` were not found during the initial inspection but remain detection targets.
- Swift and SwiftUI are available. There are no Apple codesigning identities for a custom Network Extension.
- LuLu 4.6.0 is available through the installed Homebrew and is not currently installed.
- Administrator password prompts and LuLu's system-extension/network-filter approvals cannot be bypassed or automated.

## Scope

### Included

1. A native SwiftUI app packaged as `MacGuard.app`.
2. Live TCP and UDP connection inventory with process attribution.
3. Executable paths, launchd state, code-signing status, remote addresses, ports, protocols, and first/last-seen timestamps.
4. Exact target-name filtering and searches across all observed applications.
5. Local metadata history with retention limits and restrictive permissions.
6. A root-owned guard script and LaunchDaemon for explicit target launchd services.
7. LuLu installation and a setup checklist for explicit per-app block rules.
8. Read-only audit and post-containment verification commands.

### Excluded

- TLS decryption, installation of a trusted interception CA, or collection of message contents and credentials.
- A custom Network Extension, kernel extension, privileged XPC helper, or custom per-app firewall.
- Automatic malware classification based only on a name, signature, or network destination.
- Removal of the MDM profile, deletion of vendor application files, or changes to unrelated services.
- Packet capture in the first version. Numeric connection metadata is sufficient for the initial containment and monitoring goal.

## Architecture

```text
macOS processes and sockets
          |
          +--> unprivileged MacGuard.app --> local metadata history
          |       |
          |       +--> open LuLu for allow/block decisions
          |
          +--> LuLu Network Extension --> per-app outgoing firewall
          |
          +--> root-owned macos-guard script --> explicit launchd targets only
                      |
                      +--> LaunchDaemon every five minutes and at boot
```

The project will be created under `/Users/nguen.victor/projects/macos-guard` with no third-party Swift packages or Python dependencies.

### Project components

- `Package.swift`: Swift Package Manager build for the app and core module.
- `Sources/MacGuardCore`: models, exact target matching, parsers, non-UI process/signature services, polling support, and local history.
- `Sources/MacGuard`: SwiftUI views and the main-actor view model.
- `Tests/MacGuardCoreTests`: XCTest parser, model, and non-UI service tests using fixed command-output fixtures.
- `Guard/macos-guard.sh`: `audit`, `contain`, `verify`, and `restore` operations.
- `Guard/local.macos-guard.plist`: boot and five-minute enforcement schedule.
- `Guard/install.sh` and `Guard/uninstall.sh`: explicit administrator installation and removal of guard-owned files only.
- `Scripts/package-app.sh`: build and ad-hoc sign a local `MacGuard.app` bundle.

## MacGuard app

### Connection collection

- Poll `/usr/sbin/lsof -nP -i` and `/bin/ps` every three seconds after the previous poll completes.
- Use machine-readable field output where supported and parse records rather than whitespace-formatted display columns.
- Resolve executable paths with macOS `proc_pidpath`, falling back to `ps` when necessary.
- Record protocol, connection state, local endpoint, remote endpoint, PID, process name, executable path, and timestamps.
- Do not perform reverse DNS lookups. Numeric addresses avoid extra network activity and misleading host attribution.
- Do not overlap polls. If a command fails or times out, retain the last good snapshot, show the error, and retry with bounded backoff up to 30 seconds.
- Permission-denied or unavailable data will be shown as `unknown`, not treated as malicious.

### Signature inspection

- Run `codesign --verify --strict` and `codesign -dv` for newly observed executable paths.
- Cache results by executable path for the lifetime of the app process.
- Display `valid`, `invalid`, `unsigned`, or `unknown`, plus the signing authority when available.
- Do not label a validly signed binary as safe or an unsigned binary as malware.

### Dashboard

The main window will contain:

1. **Connections**: process, PID, signature, protocol, remote address/port, state, and last-seen time.
2. **Targets**: exact target processes and launchd entries, including idle targets with no current socket.
3. **History**: timestamped connection-open and connection-close events.
4. **Protection**: guard audit output, setup instructions, and a button that opens LuLu.

Search will cover process names, paths, and destinations. Filters will include `Targets only` and `Signature issues`. Target matching will use exact executable basenames or exact launchd labels; substrings such as Apple `assistantd` must not match Assist.

The app will not directly run sudo, request the user's password, or silently change firewall rules. Protection setup will show the exact privileged commands and link to LuLu's interface.

### Local history

- Store JSON Lines under `~/Library/Application Support/MacGuard/`.
- Set the directory to mode `0700` and history files to mode `0600`.
- Record connection metadata only: no payloads, URLs with paths or queries, keychain data, enrollment configuration, or log secrets.
- Prune events older than seven days and cap history at 10,000 events, removing the oldest events first.
- Keep the app functional if history cannot be written; display a non-blocking storage warning.

## Guard service

### Target discovery

- Read launchd plist labels and program paths using `plutil`; never infer a label from a plist filename.
- Match exact executable basenames and the initial known labels `com.aetherpal.assist.core.plist`, `com.aetherpal.assist.xpc.plist`, `com.ws1.hub.hubd`, and `com.airwatch.airwatchd`. Do not use broad regular expressions or substring matching.
- Inspect `/Library/LaunchDaemons`, `/Library/LaunchAgents`, and the current console user's launch domain.
- Do not delete or modify vendor plists and binaries.

### Operations

- `audit`: read-only output listing matching files, launchd state, running processes, and current sockets.
- `contain`: disable and boot out matching launchd jobs, then stop remaining processes whose exact executable path matches a contained job.
- `verify`: fail if a contained launchd job is enabled or its exact target process is still running; report any target sockets separately.
- `restore`: re-enable only jobs recorded as previously enabled by this guard installation. Jobs already disabled before containment, including the current `hubd`, must not be re-enabled automatically.

Before changing a job, `contain` will record its domain, label, and plist path in a root-owned state file. Repeated runs will be idempotent and will not duplicate state entries.

### Installation and scheduling

- Install the guard script as `root:wheel`, mode `0755`, under `/usr/local/libexec/macos-guard/`.
- Install `/Library/LaunchDaemons/local.macos-guard.plist` as `root:wheel`, mode `0644`, with `RunAtLoad` and `StartInterval=300`.
- Keep guard state and logs under `/var/db/macos-guard/` with directory mode `0700` and file mode `0600`.
- Log only service transitions, command failures, and sanitized connection metadata. Do not copy vendor logs or enrollment settings.
- Installation performs initial containment immediately; the five-minute service then limits persistence, while LuLu supplies immediate outgoing blocking between audits.
- Uninstall will boot out and remove only guard-owned service files. It will not automatically restore vendor services; the user must run `restore` before uninstalling if restoration is desired.
- Uninstall will leave LuLu, vendor files, and application history untouched unless the user separately requests their removal.

A failed target command will be logged and will not prevent unrelated targets from being audited. The script will never modify general firewall configuration or run a shell command read from a state/configuration file.

## LuLu blocking

- Install LuLu through the existing Homebrew cask after written-plan approval.
- Require the user to approve LuLu's system extension and network filter in System Settings.
- Create explicit block rules for every observed target executable path, including Assist and Workspace ONE remote-management components.
- Do not rely on LuLu's initial trust of already-installed applications.
- Verify that an unrelated local test application retains network access after target rules are created.
- LuLu remains a separate product with its own update and rule-management UI; MacGuard will not modify its private rule database.

## Error handling and recovery

- The app remains read-only when process or signature inspection fails and identifies stale data visibly.
- The guard refuses to perform `contain` or `restore` unless running as root; `audit` remains available without elevation.
- Partial containment produces a nonzero verification result and an explicit list of remaining jobs/processes.
- `restore` uses only guard-recorded state and never enables arbitrary launchd jobs.
- MDM restoration will be reported as a containment change, not hidden or treated as a successful permanent uninstall.
- No recovery action involves disabling SIP, Gatekeeper, Check Point, or macOS security settings.

## Verification and acceptance criteria

1. `swift build` and `swift test` succeed for the delivered project.
2. Parser fixtures cover established, listening, IPv4, IPv6, missing-path, permission-denied, malformed-output, and duplicate-PID cases.
3. Exact-match tests prove that `assistantd`, similarly named applications, and substring launch labels are not contained.
4. A controlled local listener/client connection appears in the app with the correct PID, executable path, protocol, and `127.0.0.1` endpoint; no external test server is used.
5. Closing the test connection produces a history event, history survives an app restart, permissions are `0700`/`0600`, and retention pruning works on fixture data.
6. `guard audit` makes no changes. `guard contain` affects only explicit targets, `guard verify` detects a simulated remaining service, and `guard restore` does not enable jobs that were already disabled.
7. Shell syntax checks and dependency-free shell tests pass for guard state, idempotency, partial failure, and restoration behavior.
8. The packaged `MacGuard.app` launches on this Mac and the Protection view opens LuLu.
9. With a LuLu block rule, a controlled test process cannot make its outgoing connection; an unrelated process can.
10. Final live checks confirm the state of `AssistCore`, `assistd`, `hubd`, and any discovered `awremote*` targets without claiming that MDM has been removed.

## Assumptions

- The user wants to disable remote-management capability even though the inspected binaries are validly signed Workspace ONE enterprise components.
- Metadata and per-app blocking satisfy the request; payload interception is intentionally excluded from this version.
- The user will personally authenticate sudo and approve LuLu's macOS security prompts.
- The app is for this local Mac only, with no remote reporting, account, backend, or telemetry.

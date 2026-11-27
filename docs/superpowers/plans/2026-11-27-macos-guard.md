# MacGuard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a local SwiftUI connection monitor, a reversible guard service for explicit remote-management targets, and LuLu-based per-app outgoing blocking.

**Architecture:** `MacGuardCore` contains models, parsers, non-UI services, and history; the SwiftUI executable only renders state and starts/stops monitoring. A root-owned shell service handles exact launchd targets, while LuLu supplies the actual network-filtering extension. The app never runs sudo and never decrypts traffic.

**Tech Stack:** Swift 6 / Swift Package Manager, SwiftUI, Foundation, Darwin `proc_pidpath`, XCTest, Bash, macOS `launchd`, Homebrew LuLu 4.6.0.

**Spec:** `/Users/nguen.victor/projects/macos-guard/docs/superpowers/specs/2026-11-27-macos-guard-design.md`

## Global Constraints

- Work under `/Users/nguen.victor/projects/macos-guard`; use macOS 13 as the Swift deployment floor.
- Use no third-party Swift packages, Python packages, shell frameworks, or backend services.
- Do not install a TLS CA, capture payloads, access keychains, or copy vendor enrollment logs.
- Target only exact executable basenames and the explicit labels in the spec; never match `assistantd` by substring.
- Do not modify vendor plists/binaries, remove MDM, disable SIP/Gatekeeper/Check Point, or edit global `pf` rules.
- App history: directory `0700`, files `0600`, seven-day retention, 10,000-event maximum.
- Guard state/logs: directory `0700`, files `0600`; scripts root-owned and not writable by other users.
- Do not automate administrator passwords or LuLu security approvals. Live privileged steps wait for the user.
- Do not initialize a git repository or run git mutations unless the user separately requests them. Each task ends with a review checkpoint, not a commit.
- Keep generated `.build`, test logs, and temporary captures out of the final project after verification; retain `dist/MacGuard.app` as the requested app deliverable.

## Review Focus

- **Malformed/non-UTF8 `lsof` data and several sockets sharing one PID:** skip only bad records, retain valid sockets, and distinguish file descriptors. Pinned by Task 2 `testDuplicatePIDAndMalformedRecord` and `testNonUTF8CommandNameDoesNotCrash`.
- **PID reuse between polls:** closing a PID and reopening the same fd/endpoints with a different executable must close the old connection and open a new one. Pinned by Task 3 `testPIDReuseClosesOldIdentity`.
- **Plist filename/label mismatch and missing program arguments:** derive identity from plist contents and skip malformed entries without aborting the audit. Pinned by Task 5 `testLabelComesFromPlistAndMalformedPlistIsSkipped`.
- **Corrupt guard restoration state:** invalid domains, labels, extra fields, and paths outside launchd directories must be ignored without running `launchctl`. Pinned by Task 6 `testRestoreRejectsMalformedState`.
- **Permission/full-disk failures:** connection monitoring retains the last good snapshot and history failures become visible warnings rather than data loss or a crash. Pinned by Task 3 `testHistoryWriteFailureDoesNotEraseExistingEvents` and Task 8 `testCollectorFailureKeepsLastGoodSnapshot`.

---

### Task 1: Swift package and exact target matching

**Files:**
- Create: `Package.swift`
- Create: `Sources/MacGuardCore/TargetMatcher.swift`
- Create: `Sources/MacGuard/MacGuardApp.swift`
- Create: `Tests/MacGuardCoreTests/TargetMatcherTests.swift`

**Interfaces:**
- Produces: `enum TargetMatcher { static func isTarget(executablePath: String) -> Bool; static func isTarget(launchdLabel: String) -> Bool }`.
- Produces: library `MacGuardCore`, executable `MacGuard`, and test target `MacGuardCoreTests` used by every later task.

- [ ] **Step 1: Write failing exact-match tests**

Assert that `/Applications/Assist.app/Contents/Resources/Core/AssistCore`, `assistd`, `awremotemanagementdaemon`, `awremotetunnelagent`, and `hubd` match; `assistantd`, `/usr/libexec/assistantd`, `AssistCore.helper`, and `com.apple.assistant_service` do not. Assert the four known labels from the spec match exactly.

- [ ] **Step 2: Run the tests and verify the initial failure**

Run: `swift test --filter TargetMatcherTests`
Expected: failure because `MacGuardCore` and `TargetMatcher` do not exist.

- [ ] **Step 3: Add the package and minimal matcher**

Use Swift tools 6.0, `.macOS(.v13)`, and no dependencies. Match the last path component case-insensitively against the six executable names and labels case-sensitively against the four known labels. Add only a minimal `@main` SwiftUI app so the executable builds.

- [ ] **Step 4: Verify and review checkpoint**

Run: `swift test --filter TargetMatcherTests && swift build`
Expected: all matcher tests pass and both products build.

### Task 2: Socket, endpoint, process, and guard-audit parsers

**Files:**
- Create: `Sources/MacGuardCore/Models.swift`
- Create: `Sources/MacGuardCore/LsofParser.swift`
- Create: `Sources/MacGuardCore/ProcessListParser.swift`
- Create: `Sources/MacGuardCore/GuardAuditParser.swift`
- Create: `Tests/MacGuardCoreTests/LsofParserTests.swift`
- Create: `Tests/MacGuardCoreTests/GuardAuditParserTests.swift`

**Interfaces:**
- Produces: `Endpoint(host: String, port: Int?)`, `ObservedSocket(pid: Int32, fd: String, processName: String, transport: String, local: Endpoint, remote: Endpoint?, state: String?)`, and `ProcessInfo(pid: Int32, executablePath: String)`.
- Produces: `LsofParser.parse(_ text: String) -> [ObservedSocket]`, `ProcessListParser.parse(_ text: String) -> [Int32: ProcessInfo]`, and `GuardAuditParser.parse(_ text: String) -> GuardAudit`.
- `GuardAudit` contains `services: [GuardService]`, `processes: [GuardProcess]`, and `sockets: [GuardSocket]`; each struct mirrors its TSV fields.
- TSV contract: `SERVICE` fields are domain, label, `enabled|disabled|not-loaded|unknown`, PID or `0`, plist path, program path. `PROCESS` fields are PID, user, path. `SOCKET` fields are PID, transport, local, remote.
- `ConnectionID` contains PID, fd, executable path, transport, local endpoint, and remote endpoint.

- [ ] **Step 1: Write failing parser fixtures**

Include established TCP `127.0.0.1:63343->127.0.0.1:56461`, bracketed IPv6, `TST=LISTEN`, UDP `*:*`, multiple `f` records under one `p`, a malformed record with no `n`, and a process path containing spaces. For guard audit, use the TSV contract above and reject malformed lines.

- [ ] **Step 2: Add review-focus regression tests**

`testDuplicatePIDAndMalformedRecord` must retain two valid fds and skip only the malformed record. `testNonUTF8CommandNameDoesNotCrash` must decode replacement characters and preserve numeric socket metadata.

- [ ] **Step 3: Run parser tests and verify failure**

Run: `swift test --filter LsofParserTests && swift test --filter GuardAuditParserTests`
Expected: failure because the models and parsers are absent.

- [ ] **Step 4: Implement record-oriented parsers**

Finalize an `lsof` socket at each new `f` record and retain its parent `p`/`c`; parse `P`, `n`, and `TST=`. Split endpoints on the last colon outside IPv6 brackets and split direction on the first `->`. Skip malformed socket records, not the whole output. Parse `ps` from the first whitespace-delimited PID and preserve the remaining path verbatim.

- [ ] **Step 5: Verify and review checkpoint**

Run: `swift test --filter LsofParserTests && swift test --filter GuardAuditParserTests`
Expected: all parser fixtures pass.

### Task 3: Snapshot reconciliation and bounded local history

**Files:**
- Create: `Sources/MacGuardCore/SnapshotDiffer.swift`
- Create: `Sources/MacGuardCore/HistoryStore.swift`
- Create: `Tests/MacGuardCoreTests/SnapshotDifferTests.swift`
- Create: `Tests/MacGuardCoreTests/HistoryStoreTests.swift`

**Interfaces:**
- Consumes: Task 2 models.
- Produces: `ConnectionSnapshot`, `HistoryEvent(kind: .opened/.closed, timestamp: Date, connection: ConnectionSnapshot)`.
- Produces: `SnapshotDiffer.reconcile(previous:observed:processes:now:) -> (current: [ConnectionID: ConnectionSnapshot], events: [HistoryEvent])`.
- Produces: `actor HistoryStore` with `load() throws -> [HistoryEvent]`, `append(_ events: [HistoryEvent]) throws`, and `prune(referenceDate: Date) throws`.

- [ ] **Step 1: Write failing reconciliation tests**

Assert first-seen preservation, last-seen updates, one open event, one close event, no event for unchanged sockets, and state-only updates without a new identity. `testPIDReuseClosesOldIdentity` uses identical PID/fd/endpoints but different executable paths.

- [ ] **Step 2: Write failing history tests**

Use an injected temporary directory. Assert restart persistence, modes `0700`/`0600`, removal of events older than seven days, a 10,000-event cap, and `testHistoryWriteFailureDoesNotEraseExistingEvents` using a read-only destination.

- [ ] **Step 3: Run tests and verify failure**

Run: `swift test --filter SnapshotDifferTests && swift test --filter HistoryStoreTests`
Expected: failure because reconciliation and storage are absent.

- [ ] **Step 4: Implement reconciliation and atomic history writes**

Key snapshots by `ConnectionID`; carry forward first-seen only for identical identities. Store JSON Lines and write replacements to a same-directory temporary file before rename. After merging existing and new events, apply age/count retention before the atomic replacement; never delete the prior valid file before the replacement is complete.

- [ ] **Step 5: Verify and review checkpoint**

Run: `swift test --filter SnapshotDifferTests && swift test --filter HistoryStoreTests`
Expected: all reconciliation and history tests pass.

### Task 4: Command execution and signature inspection

**Files:**
- Create: `Sources/MacGuardCore/CommandRunner.swift`
- Create: `Sources/MacGuardCore/ProcessPathResolver.swift`
- Create: `Sources/MacGuardCore/SignatureInspector.swift`
- Create: `Tests/MacGuardCoreTests/CommandRunnerTests.swift`
- Create: `Tests/MacGuardCoreTests/SignatureInspectorTests.swift`

**Interfaces:**
- Produces: `Command(path: String, arguments: [String], timeout: TimeInterval)`, `CommandOutput(status: Int32, stdout: Data, stderr: Data)`, and `protocol CommandRunning: Sendable { func run(_ command: Command) async throws -> CommandOutput }`.
- Produces: `struct ProcessPathResolver { func path(for pid: Int32) -> String? }` using `import Darwin` and `proc_pidpath`.
- Produces: `SignatureInfo(status: SignatureStatus, authority: String?)`, where `SignatureStatus` is `valid`, `invalid`, `unsigned`, or `unknown`; `SignatureInspector.inspect(path: String) async -> SignatureInfo` caches per path.

- [ ] **Step 1: Write failing runner and signature tests**

Test `/bin/echo` output without invoking a shell, a nonzero exit, and a 0.1-second timeout around `/bin/sleep 2`. Fixture `codesign` results must distinguish valid, invalid, unsigned, and unknown and extract only `Authority=` lines. Assert repeated inspection of one path invokes the runner once.

- [ ] **Step 2: Run tests and verify failure**

Run: `swift test --filter CommandRunnerTests && swift test --filter SignatureInspectorTests`
Expected: failure because runtime services are absent.

- [ ] **Step 3: Implement process execution and inspection**

Invoke executables directly with argument arrays, cap runtime, terminate timed-out children, and decode `lsof` data losslessly enough for Task 2. Call `proc_pidpath` with a 4096-byte buffer and fall back to `ps`. Inspect signatures through `/usr/bin/codesign`; do not execute the inspected file.

- [ ] **Step 4: Verify and review checkpoint**

Run: `swift test --filter CommandRunnerTests && swift test --filter SignatureInspectorTests`
Expected: all tests pass and the timeout test leaves no `sleep` child.

### Task 5: Read-only guard discovery and TSV audit

**Files:**
- Create: `Guard/macos-guard.sh`
- Create: `Tests/Shell/test-guard-audit.sh`
- Test: `Sources/MacGuardCore/GuardAuditParser.swift`

**Interfaces:**
- Consumes: the exact names/labels in Task 1 and the TSV contract in Task 2.
- Produces: `macos-guard.sh audit` with `SERVICE`, `PROCESS`, and `SOCKET` records consumed by Task 2's `GuardAuditParser`.

- [ ] **Step 1: Write failing shell audit tests**

Create temporary launchd plists and stub `launchctl`/`ps`/`lsof` functions. `testLabelComesFromPlistAndMalformedPlistIsSkipped` uses a filename different from its label and one plist without `ProgramArguments.0`. Assert exact target matches, valid TSV field counts, no substring matches, and no calls that mutate launchd.

- [ ] **Step 2: Run tests and verify failure**

Run: `bash Tests/Shell/test-guard-audit.sh`
Expected: failure because `Guard/macos-guard.sh` is absent.

- [ ] **Step 3: Implement audit without mutation**

Define functions and invoke `main` only when the file is executed, allowing tests to source it and stub command wrappers. Inspect `/Library/LaunchDaemons`, `/Library/LaunchAgents`, and the current console user's `~/Library/LaunchAgents`. Use shell globs and `plutil -extract ... raw`; derive labels from plist contents. Query disabled state and PID separately. Emit no vendor configuration or log contents.

- [ ] **Step 4: Verify and review checkpoint**

Run: `bash -n Guard/macos-guard.sh && bash Tests/Shell/test-guard-audit.sh && Guard/macos-guard.sh audit`
Expected: shell tests pass; real audit exits zero, reports current targets, and performs no enable/disable/bootout operation.

### Task 6: Reversible containment, verification, and restoration

**Files:**
- Modify: `Guard/macos-guard.sh`
- Create: `Tests/Shell/test-guard-containment.sh`

**Interfaces:**
- Consumes: Task 5 discovery and audit records.
- Produces: `contain`, `verify`, and `restore` subcommands plus a state file containing `domain<TAB>label<TAB>plist` for only previously enabled jobs changed by the guard.

- [ ] **Step 1: Write failing containment tests**

Stub launchd and process wrappers. Test root refusal, successful disable/bootout, idempotent repeated containment, partial-failure aggregation, verification failure on a remaining service, and restoration of only recorded jobs. `testRestoreRejectsMalformedState` must prove invalid domains, labels, field counts, and non-launchd paths cause no launchd call.

- [ ] **Step 2: Run tests and verify failure**

Run: `bash Tests/Shell/test-guard-containment.sh`
Expected: failure because the three subcommands are absent.

- [ ] **Step 3: Implement guarded state transitions**

Require root for mutations, except in tests that override the `guard_euid` function after sourcing. Validate domain/label/plist structure and allow plist paths only inside the three launchd directories from Task 5. Pass arguments directly without `eval`, record state before the first successful change, and tolerate only an already-absent job during bootout. `verify` returns nonzero with every remaining target.

- [ ] **Step 4: Verify and review checkpoint**

Run: `bash -n Guard/macos-guard.sh && bash Tests/Shell/test-guard-containment.sh`
Expected: all state, idempotency, partial-failure, and restoration tests pass; no real service is changed.

### Task 7: Guard installation, scheduling, and uninstall

**Files:**
- Create: `Guard/local.macos-guard.plist`
- Create: `Guard/install.sh`
- Create: `Guard/uninstall.sh`
- Create: `Tests/Shell/test-guard-install.sh`

**Interfaces:**
- Consumes: Task 6 script.
- Produces: launchd label `local.macos-guard`, `RunAtLoad=true`, `StartInterval=300`, and staged installation through optional `DESTDIR` for tests.

- [ ] **Step 1: Write failing staged-install tests**

Set `DESTDIR` to a temporary directory and assert root-equivalent layout, plist values, script/plist permissions, and that staging performs no launchd calls. Test that uninstall removes only guard-owned paths and never calls `restore` implicitly.

- [ ] **Step 2: Run tests and verify failure**

Run: `bash Tests/Shell/test-guard-install.sh`
Expected: failure because installer files are absent.

- [ ] **Step 3: Implement installer and plist**

Without `DESTDIR`, require root, install under `/usr/local/libexec/macos-guard` and `/Library/LaunchDaemons`, create `/var/db/macos-guard` with mode `0700`, bootstrap the service, and perform initial containment. Uninstall boots out only the guard service and does not restore vendor jobs.

- [ ] **Step 4: Verify and review checkpoint**

Run: `bash -n Guard/install.sh Guard/uninstall.sh && plutil -lint Guard/local.macos-guard.plist && bash Tests/Shell/test-guard-install.sh`
Expected: syntax/lint/staging tests pass without root or live launchd changes.

### Task 8: Live collector, view model, and failure recovery

**Files:**
- Create: `Sources/MacGuardCore/ConnectionCollector.swift`
- Create: `Sources/MacGuard/MonitorViewModel.swift`
- Create: `Tests/MacGuardCoreTests/ConnectionCollectorTests.swift`

**Interfaces:**
- Consumes: Tasks 2–5 services and parsers.
- Produces: `CollectionBatch(current: [ConnectionID: ConnectionSnapshot], events: [HistoryEvent])` and `actor ConnectionCollector.collect() async throws -> CollectionBatch` using `/usr/sbin/lsof -nP -i -F fcpPnT`, `/bin/ps -axo pid=,comm=`, `ProcessPathResolver`, and Task 3's differ.
- Produces: `@MainActor final class MonitorViewModel: ObservableObject` exposing connections, targets, history, signature/status text, and a visible stale-data warning.

- [ ] **Step 1: Write failing collector tests**

Stub `CommandRunning` with real fixture output and verify PID/path attribution and multiple-fd snapshots. `testCollectorFailureKeepsLastGoodSnapshot` must retain prior data and surface an error after a successful poll followed by permission failure. Test signature refresh only for newly observed paths.

- [ ] **Step 2: Run tests and verify failure**

Run: `swift test --filter ConnectionCollectorTests`
Expected: failure because the collector is absent.

- [ ] **Step 3: Implement sequential polling and app state**

Do not overlap `lsof` runs. The collector retains its previous snapshot, calls `SnapshotDiffer.reconcile`, and returns `CollectionBatch`; the view model retains the last good batch when collection throws. Poll again three seconds after success and use bounded exponential backoff to 30 seconds after failure. Append batch events to `HistoryStore`, show storage failures as warnings, and run Task 5's bundled audit for the Targets view.

- [ ] **Step 4: Verify and review checkpoint**

Run: `swift test && swift build`
Expected: all unit and shell-independent tests pass; the executable builds.

### Task 9: SwiftUI dashboard and packaged app

**Files:**
- Modify: `Sources/MacGuard/MacGuardApp.swift`
- Create: `Sources/MacGuard/ConnectionsView.swift`
- Create: `Sources/MacGuard/TargetsView.swift`
- Create: `Sources/MacGuard/HistoryView.swift`
- Create: `Sources/MacGuard/ProtectionView.swift`
- Create: `Packaging/Info.plist`
- Create: `Scripts/package-app.sh`
- Create: `Tests/Integration/local-connection.sh`

**Interfaces:**
- Consumes: Task 8 `MonitorViewModel` and Task 5 audit output.
- Produces: `dist/MacGuard.app` and a local integration test that creates only loopback connections.

- [ ] **Step 1: Build the four specified views**

Add Connections, Targets, History, and Protection with search, `Targets only`, and `Signature issues` filters. Show unknown/stale states explicitly. Protection displays audit output, exact setup commands, and opens `/Applications/LuLu.app` with `NSWorkspace`; it has no sudo or password field.

- [ ] **Step 2: Package the app**

Build release, create `Contents/MacOS` and `Contents/Resources`, copy the executable, Info.plist, and `Guard/macos-guard.sh`, and ad-hoc sign the bundle. `plutil -lint` must pass and the app must launch without a developer identity.

- [ ] **Step 3: Run the loopback integration scenario**

Use `/usr/bin/nc` and `127.0.0.1` only. Start a listener and client with identifiable PIDs and launch the packaged app. The script asserts executable/path, TCP endpoint, open/close events, permissions, and restart persistence in the JSONL history; visually verify the same row in Connections and confirm that `assistantd` does not appear under Targets. Stop both test processes and quit/relaunch the app for the persistence check.

- [ ] **Step 4: Verify and review checkpoint**

Run: `swift test && Scripts/package-app.sh && bash Tests/Integration/local-connection.sh`
Expected: tests pass, app launches, and integration assertions pass. Delete generated integration logs afterward.

### Task 10: LuLu setup and complete live acceptance

**Files:**
- Modify only if verification exposes a defect in an existing listed file; no new subsystem is allowed in this task.

**Interfaces:**
- Consumes: the packaged app, guard installer, and all previous verification.

- [ ] **Step 1: Install and approve LuLu**

Run: `brew install --cask lulu && open -a LuLu`
The user must approve the System Extension and Network Filter in System Settings. Do not continue until LuLu reports its filter active.

- [ ] **Step 2: Create explicit target block rules**

In LuLu, add block rules for every currently observed target executable path and the named Assist/remote-management paths. Confirm rules were not implicitly allowed as previously installed software. Use a loopback test process to verify a block rule denies it while an unrelated process remains allowed.

- [ ] **Step 3: Authenticate and install the guard**

Ask the user to run `sudo /Users/nguen.victor/projects/macos-guard/Guard/install.sh` in Terminal. The installer performs initial containment and installs the five-minute service. Never request or capture the password.

- [ ] **Step 4: Verify real containment and app behavior**

Run: `/usr/local/libexec/macos-guard/macos-guard.sh verify` and unprivileged `lsof`/`pgrep` checks. Confirm `AssistCore`, `assistd`, and `hubd` are stopped, launchd states are correct, no target socket remains, and the app displays the resulting state. Report any MDM restoration rather than claiming permanent removal.

- [ ] **Step 5: Run full delivery checks and clean generated artifacts**

Run: `swift test && bash Tests/Shell/test-guard-audit.sh && bash Tests/Shell/test-guard-containment.sh && bash Tests/Shell/test-guard-install.sh && bash Tests/Integration/local-connection.sh`
Expected: every check passes. Remove generated test logs/captures and temporary build artifacts not needed by `dist/MacGuard.app`; leave no background test listeners or clients.

## Execution notes

- Tasks 1–4 establish the testable app core; Tasks 5–7 deliver an independently usable guard; Tasks 8–9 integrate the app; Task 10 requires interactive local approvals.
- Keep task order because later interfaces consume earlier ones. Do not add payload capture, a privileged helper, or a custom Network Extension as a workaround.
- If a standard verification command is unavailable, fix the project/toolchain setup rather than silently substituting a weaker check; report any manual approval still outstanding.

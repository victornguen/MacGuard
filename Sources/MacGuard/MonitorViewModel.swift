import Combine
import Foundation
import MacGuardCore

@MainActor
final class MonitorViewModel: ObservableObject {
    @Published private(set) var connections: [ConnectionSnapshot] = []
    @Published private(set) var targets = GuardAudit()
    @Published private(set) var history: [HistoryEvent] = []
    @Published private(set) var signatures: [String: SignatureInfo] = [:]
    @Published private(set) var statusText = "Not started"
    @Published private(set) var errorMessage: String?
    @Published private(set) var storageWarning: String?
    @Published private(set) var auditWarning: String?
    @Published private(set) var auditText = ""
    @Published private(set) var isStale = false

    private let collector: ConnectionCollector
    private let historyStore: HistoryStore
    private let runner: any CommandRunning
    private let auditScriptURL: URL?
    private var auditSchedule = AuditSchedule()
    private var pollingTask: Task<Void, Never>?
    private var signatureTask: Task<Void, Never>?
    private var isRefreshing = false

    init(
        collector: ConnectionCollector,
        historyStore: HistoryStore,
        runner: any CommandRunning,
        auditScriptURL: URL?
    ) {
        self.collector = collector
        self.historyStore = historyStore
        self.runner = runner
        self.auditScriptURL = auditScriptURL
    }

    convenience init() {
        let runner = ProcessCommandRunner()
        let directory: URL
        if let override = ProcessInfo.processInfo.environment["MACGUARD_HISTORY_DIR"] {
            directory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("MacGuard", isDirectory: true)
        }
        self.init(
            collector: ConnectionCollector(runner: runner),
            historyStore: HistoryStore(directory: directory),
            runner: runner,
            auditScriptURL: Bundle.main.url(forResource: "macos-guard", withExtension: "sh")
        )
    }

    func start() {
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stored = try await self.historyStore.load()
                self.history = stored.sorted { $0.timestamp > $1.timestamp }
                let dropped = await self.historyStore.droppedLineCount
                self.storageWarning = dropped > 0 ? "Skipped \(dropped) unreadable history records" : nil
            } catch {
                self.storageWarning = "History is unavailable: \(error.localizedDescription)"
            }

            var delay: UInt64 = 3_000_000_000
            while !Task.isCancelled {
                await self.refresh()
                delay = self.isStale ? min(delay * 2, 30_000_000_000) : 3_000_000_000
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

    func stop() {
        pollingTask?.cancel()
        pollingTask = nil
        signatureTask?.cancel()
        signatureTask = nil
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let batch = try await collector.collect()
            connections = batch.current.values.sorted {
                ($0.processName, $0.id.pid, $0.id.fd) < ($1.processName, $1.id.pid, $1.id.fd)
            }
            scheduleSignatureRefresh()
            errorMessage = nil
            isStale = false
            statusText = "Updated \(Date())"

            do {
                try await historyStore.append(batch.events)
                history = try await historyStore.load().sorted { $0.timestamp > $1.timestamp }
                let dropped = await historyStore.droppedLineCount
                storageWarning = dropped > 0 ? "Skipped \(dropped) unreadable history records" : nil
            } catch {
                storageWarning = "History is unavailable: \(error.localizedDescription)"
            }
        } catch {
            errorMessage = error.localizedDescription
            isStale = true
            statusText = "Showing the last good snapshot"
        }

        await refreshAudit()
    }

    private func scheduleSignatureRefresh() {
        guard signatureTask == nil else { return }
        signatureTask = Task { [weak self] in
            guard let self else { return }
            await self.collector.refreshSignatures()
            let results = await self.collector.signatures()
            if !Task.isCancelled {
                self.signatures = results
            }
            self.signatureTask = nil
        }
    }

    private func refreshAudit() async {
        guard auditSchedule.shouldRun(now: Date()) else { return }
        guard let auditScriptURL else {
            auditWarning = "The packaged guard audit script is unavailable"
            return
        }

        do {
            let output = try await runner.run(Command(
                path: auditScriptURL.path,
                arguments: ["audit"],
                timeout: 20
            ))
            guard output.status == 0 else {
                auditWarning = "Guard audit exited with status \(output.status)"
                return
            }
            auditText = String(decoding: output.stdout, as: UTF8.self)
            targets = GuardAuditParser.parse(auditText)
            auditWarning = nil
        } catch {
            auditWarning = "Guard audit failed: \(error.localizedDescription)"
        }
    }
}

import AppKit
import Foundation
import SwiftUI

struct ProcessRow: Identifiable {
    let process: RunningProcess
    let cpuPercent: Double?
    let appIcon: NSImage?
    var id: ProcessIdentity { process.id }
}

struct StopPlan: Identifiable {
    let id = UUID()
    let targets: [RunningProcess]
    let mode: StopMode
}

struct StopReport {
    let mode: StopMode
    let exited: Int
    let remaining: [RunningProcess]
    let relaunched: [String]
    let details: [String]
}

@MainActor
final class ProcessModel: ObservableObject {
    static let shared = ProcessModel()

    @Published private(set) var hasSnapshot = false
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var currentCPU: Double?
    @Published private(set) var rows: [ProcessRow] = []
    @Published private(set) var exclusions: Set<String> = []
    @Published private(set) var running = false
    @Published private(set) var report: StopReport?
    @Published var plan: StopPlan?

    private let defaults: UserDefaults
    private let capture: @Sendable () -> [RunningProcess]
    private var previousCPU: [ProcessIdentity: UInt64] = [:]
    private var previousTime: UInt64?
    private var refreshTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, capture: @escaping @Sendable () -> [RunningProcess] = { Processes.capture() }) {
        self.defaults = defaults
        self.capture = capture
        exclusions = Set(defaults.stringArray(forKey: "BulkExclusions") ?? [])
    }

    var bulkTargets: [RunningProcess] {
        rows.map(\.process).filter { $0.canStop && !isExcluded($0) }
    }

    func isExcluded(_ process: RunningProcess) -> Bool {
        process.exclusionKey.map(exclusions.contains) ?? false
    }

    func setExclusion(_ exclude: Bool, for processes: [RunningProcess]) {
        let keys = Set(processes.filter(\.canStop).compactMap(\.exclusionKey))
        saveExclusions(exclude ? exclusions.union(keys) : exclusions.subtracting(keys))
    }

    func removeExclusion(_ key: String) {
        saveExclusions(exclusions.subtracting([key]))
    }

    private func saveExclusions(_ updated: Set<String>) {
        guard updated != exclusions else { return }
        exclusions = updated
        defaults.set(updated.sorted(), forKey: "BulkExclusions")
    }

    func dismissReport() {
        report = nil
    }

    func refresh() async {
        if let refreshTask {
            await refreshTask.value
            return
        }
        let task = Task { await readSnapshot() }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private func readSnapshot() async {
        let snapshot = await Task.detached(priority: .utility, operation: capture).value
        let now = DispatchTime.now().uptimeNanoseconds
        let elapsed = previousTime.map { Double(now - $0) }
        let apps = Dictionary(uniqueKeysWithValues: NSWorkspace.shared.runningApplications
            .filter { $0.processIdentifier > 1 && !$0.isTerminated }
            .map { ($0.processIdentifier, $0) })
        let byPID = Dictionary(uniqueKeysWithValues: snapshot.map { ($0.id.pid, $0) })

        let appIcons = apps.compactMapValues(\.icon)
        let appBundlePath = Bundle.main.bundleURL
        let ownAppPrefix = appBundlePath.pathExtension == "app"
            ? appBundlePath.resolvingSymlinksInPath().path + "/" : nil
        rows = snapshot.compactMap { process in
            guard process.id.pid != getpid(), !Processes.isSystemPath(process.path),
                  ownAppPrefix.map({ process.path?.hasPrefix($0) == true }) != true,
                  process.path != nil || process.uid == getuid() else { return nil }

            let owner = Self.findApp(for: process, apps: apps, processes: byPID)
            let app = owner.map {
                RunningApp(name: $0.localizedName ?? process.name, bundleIdentifier: $0.bundleIdentifier)
            }
            let named = RunningProcess(
                id: process.id, parent: process.parent, uid: process.uid,
                name: apps[process.id.pid]?.localizedName ?? process.name, path: process.path,
                cpuNanoseconds: process.cpuNanoseconds, app: app, protected: process.protected
            )
            var cpu: Double?
            if let sample = process.cpuNanoseconds, let previous = previousCPU[process.id],
               let elapsed, elapsed > 0, sample >= previous {
                cpu = 100 * Double(sample - previous) / elapsed
            }
            let icon = owner.flatMap { appIcons[$0.processIdentifier] }
            return ProcessRow(process: named, cpuPercent: cpu, appIcon: icon)
        }
        previousCPU = Dictionary(uniqueKeysWithValues: snapshot.compactMap { process in
            process.cpuNanoseconds.map { (process.id, $0) }
        })
        previousTime = now
        let samples = rows.compactMap(\.cpuPercent)
        let total = samples.isEmpty ? nil : samples.reduce(0, +)
        currentCPU = total
        if let total {
            cpuHistory = Array((cpuHistory + [total]).suffix(30))
        }
        hasSnapshot = true
    }

    private static func findApp(
        for process: RunningProcess, apps: [pid_t: NSRunningApplication],
        processes: [pid_t: RunningProcess]
    ) -> NSRunningApplication? {
        var node = process
        var seen: Set<pid_t> = []
        while seen.insert(node.id.pid).inserted {
            if let app = apps[node.id.pid] { return app }
            guard let parent = processes[node.parent], parent.uid == node.uid,
                  parent.id.startSeconds < node.id.startSeconds
                    || (parent.id.startSeconds == node.id.startSeconds
                        && parent.id.startMicroseconds <= node.id.startMicroseconds) else { break }
            // Terminal is a launcher here. Its exclusion should not automatically cover commands.
            if apps[parent.id.pid]?.bundleIdentifier == "com.apple.Terminal" { break }
            node = parent
        }
        return nil
    }

    func prepare(_ targets: [RunningProcess], mode: StopMode) {
        guard !running, !targets.isEmpty else { return }
        plan = StopPlan(targets: targets, mode: mode)
    }

    func prepareWidgetReview(_ review: WidgetReview) async {
        guard !running, plan == nil else { return }
        await refresh()
        guard !running, plan == nil else { return }

        let mode: StopMode = review == .forceQuitAll ? .force : .normal
        let targets = bulkTargets
        guard !targets.isEmpty else {
            showNoEligibleProcesses(mode: mode)
            return
        }
        prepare(targets, mode: mode)
    }

    func closeAllFromWidget() async throws {
        guard !running, plan == nil else { throw WidgetCommandError.busy }
        await refresh()
        guard !running, plan == nil else { throw WidgetCommandError.busy }
        let targets = bulkTargets
        if targets.isEmpty {
            showNoEligibleProcesses(mode: .normal)
            return
        }
        await execute(targets, mode: .normal)
    }

    private func showNoEligibleProcesses(mode: StopMode) {
        report = StopReport(
            mode: mode, exited: 0, remaining: [], relaunched: [],
            details: [String(localized: "No eligible processes to quit.")]
        )
    }

    func execute(_ targets: [RunningProcess], mode: StopMode) async {
        guard !running, !targets.isEmpty else { return }
        running = true
        report = nil
        defer { running = false }

        let targets = targets.filter(\.canStop)
        let before = Set(rows.map(\.id)).union(targets.map(\.id))
        let apps = Dictionary(uniqueKeysWithValues: targets.compactMap { target in
            NSRunningApplication(processIdentifier: target.id.pid).map { (target.id, $0) }
        })
        let appBundles = Set(apps.values.compactMap(\.bundleIdentifier))
        var results: [ProcessIdentity: StopRequest] = [:]

        for target in targets where apps[target.id] != nil {
            guard let app = apps[target.id], Processes.validated(target) != nil else {
                results[target.id] = .skipped
                continue
            }
            switch mode {
            case .normal:
                results[target.id] = app.terminate() ? .sent : .failed(String(localized: "The application declined the request"))
            case .force:
                results[target.id] = Processes.sendSignal(to: target, mode: .force)
            }
        }

        let deferred = targets.filter { target in
            apps[target.id] == nil && mode == .normal
                && target.app?.bundleIdentifier.map(appBundles.contains) == true
        }
        let deferredIDs = Set(deferred.map(\.id))
        for target in targets where apps[target.id] == nil && !deferredIDs.contains(target.id) {
            results[target.id] = Processes.sendSignal(to: target, mode: mode)
        }

        try? await Task.sleep(for: .seconds(mode == .normal ? 2 : 0.5))
        for target in deferred {
            let ownerStillRunning = apps.values.contains {
                $0.bundleIdentifier == target.app?.bundleIdentifier && !$0.isTerminated
            }
            results[target.id] = ownerStillRunning ? .skipped : Processes.sendSignal(to: target, mode: .normal)
        }
        if !deferred.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }

        await refresh()
        let remaining = targets.filter { original in Processes.read(original.id.pid)?.id == original.id }
        let retained = Set(remaining.map(\.id))
        let exitedPaths = Set(targets.filter { !retained.contains($0.id) }.compactMap(\.path))
        let possiblyRelaunched = rows.map(\.process).filter { current in
            !before.contains(current.id) && current.path.map(exitedPaths.contains) == true
        }
        let details = remaining.compactMap { target -> String? in
            switch results[target.id] {
            case .skipped: return String(localized: "\(target.name) (\(target.id.pid)): skipped")
            case .failed(let error): return "\(target.name) (\(target.id.pid)): \(error)"
            default: return nil
            }
        }
        report = StopReport(
            mode: mode, exited: targets.count - remaining.count, remaining: remaining,
            relaunched: Array(Set(possiblyRelaunched.map(\.name))).sorted(), details: details
        )
    }
}

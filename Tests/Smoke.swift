import Darwin
import Foundation

@main
struct Smoke {
    @MainActor
    static func main() async throws {
        let fixture = URL(fileURLWithPath: CommandLine.arguments[1])
        let ordinary = try launch(fixture)
        let stubborn = try launch(fixture, arguments: ["ignore-term"])
        defer {
            for child in [ordinary, stubborn] where child.isRunning {
                kill(child.processIdentifier, SIGKILL)
                child.waitUntilExit()
            }
        }

        let suite = "cc.codewright.processdesk.tests.\(UUID())"
        let defaults = try require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = ProcessModel(defaults: defaults)
        await model.refresh()
        let childPIDs = [ordinary.processIdentifier, stubborn.processIdentifier]
        let targets = model.bulkTargets.filter { childPIDs.contains($0.id.pid) }
        try check(targets.count == 2, "Both fixtures appear in the bulk candidate list")
        try check(!model.bulkTargets.contains { $0.id.pid == getpid() }, "Utility cannot target itself")
        try check(Processes.isSystemPath("/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"),
                  "Finder is protected")
        try check(!Processes.isSystemPath("/opt/homebrew/bin/node"), "Homebrew executable remains visible")

        let target = try require(targets.first { $0.id.pid == ordinary.processIdentifier })
        let key = try require(target.exclusionKey)
        model.setExclusion(true, for: targets)
        try check(model.isExcluded(target) && targets.allSatisfy(model.isExcluded),
                  "Shared exclusion keys are added once without toggling back")
        try check(!model.bulkTargets.contains { childPIDs.contains($0.id.pid) },
                  "Excluded fixtures are omitted from bulk candidates")
        try check(ProcessModel(defaults: defaults).isExcluded(target), "Exclusions persist")
        model.removeExclusion(key)
        try check(targets.allSatisfy { !model.isExcluded($0) }, "Saved exclusion can be removed by key")
        let stale = RunningProcess(
            id: ProcessIdentity(pid: target.id.pid, startSeconds: 0, startMicroseconds: 0),
            parent: target.parent, uid: target.uid, name: target.name, path: target.path,
            cpuNanoseconds: nil, app: nil, protected: false
        )
        try check(Processes.sendSignal(to: stale, mode: .force) == .exited && ordinary.isRunning,
                  "Stale process identity is refused")

        await model.execute(targets, mode: .normal)
        let report = try require(model.report)
        try check(report.exited == 1 && report.remaining.map(\.id.pid) == [stubborn.processIdentifier],
                  "Ordinary batch stops one fixture and reports the survivor")
        try check(!ordinary.isRunning && stubborn.isRunning, "Reports match fixture state")
        await model.execute(report.remaining, mode: .force)
        try check(model.report?.exited == 1 && model.report?.remaining.isEmpty == true,
                  "Follow-up force action stops the remaining fixture")
        try check(!stubborn.isRunning, "Force result matches fixture state")
        try await checkWidgetClose(fixture, defaults: defaults)
    }

    @MainActor
    private static func checkWidgetClose(_ fixture: URL, defaults: UserDefaults) async throws {
        let ordinary = try launch(fixture)
        let excluded = try launch(URL(fileURLWithPath: CommandLine.arguments[2]))
        defer {
            for child in [ordinary, excluded] where child.isRunning {
                kill(child.processIdentifier, SIGKILL)
                child.waitUntilExit()
            }
        }

        let ordinaryProcess = try require(Processes.read(ordinary.processIdentifier))
        let excludedProcess = try require(Processes.read(excluded.processIdentifier))
        let excludedPath = try require(excludedProcess.path)
        defaults.set([excludedPath], forKey: "BulkExclusions")
        let identities = Set([ordinaryProcess.id, excludedProcess.id])
        let coldModel = ProcessModel(defaults: defaults, capture: {
            identities.compactMap { original in
                guard let current = Processes.read(original.pid), current.id == original else { return nil }
                return current
            }
        })
        try check(!coldModel.hasSnapshot, "Widget handler starts with a fresh model")
        _ = try await CloseAllIntent().perform(using: coldModel)
        try check(coldModel.hasSnapshot && coldModel.report?.exited == 1 && !ordinary.isRunning,
                  "Widget handler refreshes on first call and gracefully stops the fixture")
        try check(excluded.isRunning && coldModel.isExcluded(excludedProcess),
                  "Widget handler respects persisted exclusions on first call")

        coldModel.prepare([excludedProcess], mode: .force)
        do {
            _ = try await CloseAllIntent().perform(using: coldModel)
            try check(false, "Widget handler must report a pending confirmation")
        } catch WidgetCommandError.busy {
            try check(excluded.isRunning && coldModel.plan != nil,
                      "Widget handler refuses to run while a confirmation is open")
        }

        coldModel.plan = nil
        _ = try await CloseAllIntent().perform(using: coldModel)
        try check(coldModel.report?.exited == 0 && excluded.isRunning,
                  "Widget handler reports zero targets when only excluded processes remain")
    }

    private static func launch(_ executable: URL, arguments: [String] = []) throws -> Process {
        let child = Process()
        let pipe = Pipe()
        child.executableURL = executable
        child.arguments = arguments
        child.standardOutput = pipe
        try child.run()
        let bytes = pipe.fileHandleForReading.availableData
        try check(String(decoding: bytes, as: UTF8.self) == "ready\n", "Fixture is ready")
        return child
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw NSError(domain: "Expected value", code: 1) }
        return value
    }

    private static func check(_ passed: Bool, _ message: String) throws {
        guard passed else { throw NSError(domain: message, code: 1) }
        print("PASS: \(message)")
    }
}

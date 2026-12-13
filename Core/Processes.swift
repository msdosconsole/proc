import Darwin
import Foundation

struct ProcessIdentity: Hashable {
    let pid: pid_t
    let startSeconds: UInt64
    let startMicroseconds: UInt64
}

struct RunningProcess: Identifiable {
    let id: ProcessIdentity
    let parent: pid_t
    let uid: uid_t
    let name: String
    let path: String?
    let cpuNanoseconds: UInt64?
    let app: RunningApp?
    let protected: Bool

    var canStop: Bool {
        uid == getuid() && path != nil && !protected
    }

    var exclusionKey: String? {
        app?.bundleIdentifier ?? path
    }
}

struct RunningApp {
    let name: String
    let bundleIdentifier: String?
}

enum StopMode {
    case normal
    case force
}

enum StopRequest: Equatable {
    case sent
    case exited
    case skipped
    case failed(String)
}

enum Processes {
    static func capture() -> [RunningProcess] {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }

        var pids = [pid_t](repeating: 0, count: Int(estimatedCount) + 128)
        let count = pids.withUnsafeMutableBytes {
            proc_listallpids($0.baseAddress, Int32($0.count))
        }
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).compactMap { read($0, includeCPU: true) }
    }

    static func read(_ pid: pid_t, includeCPU: Bool = false) -> RunningProcess? {
        guard pid > 1 else { return nil }

        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_status != UInt32(SZOMB) else { return nil }

        let id = ProcessIdentity(
            pid: pid, startSeconds: info.pbi_start_tvsec, startMicroseconds: info.pbi_start_tvusec
        )
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let pathLength = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        let path = pathLength > 0 ? String(cString: pathBuffer) : nil
        var command = info.pbi_name
        let kernelName = withUnsafeBytes(of: &command) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }

        var cpu: UInt64?
        if includeCPU {
            var task = proc_taskinfo()
            let taskSize = Int32(MemoryLayout<proc_taskinfo>.size)
            if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize {
                cpu = task.pti_total_user + task.pti_total_system
            }
        }

        // Resolve bundle names in the app, on the main actor, after collecting the snapshot.
        return RunningProcess(
            id: id, parent: pid_t(info.pbi_ppid), uid: info.pbi_uid,
            name: path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? kernelName,
            path: path, cpuNanoseconds: cpu, app: nil,
            protected: pid == getpid() || info.pbi_uid == 0 || info.pbi_ruid != info.pbi_uid
                || isSystemPath(path)
        )
    }

    static func isSystemPath(_ path: String?) -> Bool {
        guard let path else { return false }
        let prefixes = [
            "/System/", "/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/lib/",
            "/usr/libexec/", "/usr/share/", "/Library/Apple/", "/private/preboot/"
        ]
        return prefixes.contains { path.hasPrefix($0) }
    }

    // Refuse targets that cannot be reidentified or have changed since the preview.
    static func validated(_ target: RunningProcess) -> RunningProcess? {
        guard target.canStop, let current = read(target.id.pid),
              current.id == target.id, current.path == target.path, current.canStop else { return nil }
        return current
    }

    static func sendSignal(to target: RunningProcess, mode: StopMode) -> StopRequest {
        guard let current = validated(target) else {
            if read(target.id.pid)?.id != target.id { return .exited }
            return .skipped
        }
        return signal(current.id.pid, mode: mode)
    }

    private static func signal(_ pid: pid_t, mode: StopMode) -> StopRequest {
        guard Darwin.kill(pid, mode == .force ? SIGKILL : SIGTERM) != 0 else { return .sent }
        let error = errno
        if error == ESRCH { return .exited }
        return .failed(String(cString: strerror(error)))
    }
}

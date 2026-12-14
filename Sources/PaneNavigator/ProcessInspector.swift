import Darwin
import Foundation

/// Process facts a session reader uses to tie a pane's process to one session when the agent
/// does not write its process ID into its session files, or to check that a process ID it does
/// write still names the same process.
public protocol ProcessInspecting: Sendable {
    /// Paths of the files the process has open, or nil when it cannot be inspected.
    func openFilePaths(pid: Int32) -> [String]?

    /// The process's parent, or nil when it cannot be inspected.
    func parentPID(of pid: Int32) -> Int32?

    /// When the process started, in microseconds since 1970, or nil when it cannot be
    /// inspected. Telling a process from a later one that reuses its ID needs it.
    func startTime(of pid: Int32) -> UInt64?
}

extension ProcessInspecting {
    public func startTime(of pid: Int32) -> UInt64? { nil }
}

/// Reads process metadata with libproc. It never reads a process's arguments, environment, or
/// memory, and lists at most `maximumDescriptors` open descriptors.
public struct SystemProcessInspector: ProcessInspecting {
    public static let maximumDescriptors = 4_096

    public init() {}

    public func openFilePaths(pid: Int32) -> [String]? {
        guard pid > 0 else { return nil }
        let entrySize = MemoryLayout<proc_fdinfo>.stride
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return nil }
        let capacity = min(Int(needed) / entrySize, Self.maximumDescriptors)
        guard capacity > 0 else { return [] }
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        let written = descriptors.withUnsafeMutableBytes { buffer in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.baseAddress, Int32(buffer.count))
        }
        guard written > 0 else { return nil }

        var paths: [String] = []
        let infoSize = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
        for descriptor in descriptors.prefix(min(Int(written) / entrySize, capacity))
        where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var info = vnode_fdinfowithpath()
            guard
                proc_pidfdinfo(
                    pid, descriptor.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, infoSize)
                    == infoSize
            else { continue }
            let path = withUnsafeBytes(of: &info.pvip.vip_path) { bytes -> String? in
                let characters = bytes.prefix { $0 != 0 }
                guard !characters.isEmpty, characters.count < bytes.count else { return nil }
                return String(bytes: characters, encoding: .utf8)
            }
            if let path { paths.append(path) }
        }
        return paths
    }

    public func parentPID(of pid: Int32) -> Int32? {
        bsdInfo(pid).flatMap { Int32(exactly: $0.pbi_ppid) }
    }

    public func startTime(of pid: Int32) -> UInt64? {
        bsdInfo(pid).map { $0.pbi_start_tvsec * 1_000_000 + $0.pbi_start_tvusec }
    }

    private func bsdInfo(_ pid: Int32) -> proc_bsdinfo? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info
    }
}

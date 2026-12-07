import Darwin
import Foundation

public struct TerminalProcessTarget: Hashable, Sendable {
    public let id: UUID
    public let sessionID: pid_t

    public init(id: UUID, sessionID: pid_t) {
        self.id = id
        self.sessionID = sessionID
    }
}

public struct TerminalProcessGroup: Hashable, Sendable {
    public let targetID: UUID
    public let groupID: pid_t

    public init(targetID: UUID, groupID: pid_t) {
        self.targetID = targetID
        self.groupID = groupID
    }
}

public struct TerminalProcessSnapshot: Sendable {
    public let validTargets: Set<UUID>
    public let groups: Set<TerminalProcessGroup>

    public init(validTargets: Set<UUID>, groups: Set<TerminalProcessGroup>) {
        self.validTargets = validTargets
        self.groups = groups
    }
}

public enum TerminalProcessInspectionError: Error {
    case unavailable
    case tooLarge
    case changed
}

enum ProcessList {
    static func all() throws -> [pid_t] {
        let estimatedBytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard estimatedBytes > 0 else { throw TerminalProcessInspectionError.unavailable }
        var capacity = Int(estimatedBytes) / MemoryLayout<pid_t>.stride + 64
        for _ in 0..<4 {
            var pids = [pid_t](repeating: 0, count: capacity)
            let bufferBytes = capacity * MemoryLayout<pid_t>.stride
            guard bufferBytes <= Int(Int32.max) else {
                throw TerminalProcessInspectionError.tooLarge
            }
            let listedBytes = pids.withUnsafeMutableBufferPointer { buffer in
                proc_listpids(UInt32(PROC_ALL_PIDS), 0, buffer.baseAddress, Int32(bufferBytes))
            }
            guard listedBytes > 0 else { throw TerminalProcessInspectionError.unavailable }
            if listedBytes >= bufferBytes {
                capacity *= 2
                continue
            }
            return Array(pids.prefix(Int(listedBytes) / MemoryLayout<pid_t>.stride))
        }
        throw TerminalProcessInspectionError.changed
    }
}

public enum TerminalProcessMonitor {
    public static func sample(_ targets: Set<TerminalProcessTarget>) throws
        -> TerminalProcessSnapshot
    {
        guard !targets.isEmpty else {
            return TerminalProcessSnapshot(validTargets: [], groups: [])
        }
        let bySession = Dictionary(grouping: targets, by: \.sessionID)
        var groups: Set<TerminalProcessGroup> = []
        for pid in try ProcessList.all() where pid > 0 {
            let sessionID = getsid(pid)
            if sessionID < 0 {
                if errno == ESRCH { continue }
                throw TerminalProcessInspectionError.unavailable
            }
            guard pid != sessionID, let matching = bySession[sessionID] else { continue }
            var info = proc_bsdinfo()
            let size = MemoryLayout<proc_bsdinfo>.size
            if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(size)) != size {
                let currentSession = getsid(pid)
                if currentSession == sessionID || (currentSession < 0 && errno != ESRCH) {
                    throw TerminalProcessInspectionError.unavailable
                }
                continue
            }
            guard let groupID = pid_t(exactly: info.pbi_pgid) else {
                throw TerminalProcessInspectionError.unavailable
            }
            guard info.pbi_status != UInt32(SZOMB), groupID > 0, groupID != sessionID else {
                continue
            }
            for target in matching {
                groups.insert(TerminalProcessGroup(targetID: target.id, groupID: groupID))
            }
        }
        var validTargets: Set<UUID> = []
        for target in targets {
            let sessionID = getsid(target.sessionID)
            if sessionID < 0 && errno != ESRCH {
                throw TerminalProcessInspectionError.unavailable
            }
            if sessionID == target.sessionID {
                validTargets.insert(target.id)
            }
        }
        return TerminalProcessSnapshot(
            validTargets: validTargets,
            groups: groups.filter { validTargets.contains($0.targetID) })
    }
}

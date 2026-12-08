import Darwin
import Foundation

/// Reads a process's argument vector with `sysctl(KERN_PROCARGS2)`. Arguments can contain
/// secrets, so callers use them only to recognize launch flags; they are never shown or logged.
enum ProcessArguments {
    static let maximumBytes = 128 * 1024
    static let maximumCount = 64
    static let maximumLength = 256

    static func read(pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = maximumBytes
        var buffer = [UInt8](repeating: 0, count: size)
        let result = buffer.withUnsafeMutableBytes { raw in
            sysctl(&mib, UInt32(mib.count), raw.baseAddress, &size, nil, 0)
        }
        guard result == 0, size > MemoryLayout<Int32>.size else { return nil }
        return parse(Array(buffer.prefix(size)))
    }

    static func parse(_ bytes: [UInt8]) -> [String]? {
        let header = MemoryLayout<Int32>.size
        guard bytes.count > header else { return nil }
        var argc: Int32 = 0
        withUnsafeMutableBytes(of: &argc) { $0.copyBytes(from: bytes[0..<header]) }
        guard argc > 0 else { return nil }

        var index = header
        while index < bytes.count, bytes[index] != 0 { index += 1 }  // executable path
        while index < bytes.count, bytes[index] == 0 { index += 1 }  // padding

        var arguments: [String] = []
        let wanted = min(Int(argc), maximumCount)
        while arguments.count < wanted, index < bytes.count {
            var end = index
            while end < bytes.count, bytes[end] != 0 { end += 1 }
            let slice = bytes[index..<min(end, index + maximumLength)]
            arguments.append(String(decoding: slice, as: UTF8.self))
            index = end + 1
        }
        return arguments.isEmpty ? nil : arguments
    }
}

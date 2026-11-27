import Foundation

/// 可执行文件的指纹（inode + 大小 + 修改时间）。
/// 覆盖安装后，即使版本号、构建号不变，新文件的指纹也会不同，用来判断“正在运行的进程是不是旧文件”。
public struct ExecutableFingerprint: Equatable, Sendable, CustomStringConvertible {
    public let inode: UInt64
    public let size: UInt64
    public let modifiedAt: TimeInterval

    public init(inode: UInt64, size: UInt64, modifiedAt: TimeInterval) {
        self.inode = inode
        self.size = size
        self.modifiedAt = modifiedAt
    }

    /// 读取文件指纹；文件不存在或读不到时返回 nil。
    public init?(fileAt url: URL) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              let modified = attributes[.modificationDate] as? Date
        else {
            return nil
        }
        self.init(inode: inode, size: size, modifiedAt: modified.timeIntervalSince1970)
    }

    /// 序列化格式：`inode-size-mtime`，mtime 精确到毫秒。
    public var description: String {
        "\(inode)-\(size)-\(Int64((modifiedAt * 1_000).rounded()))"
    }

    public init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "-")
        guard parts.count == 3,
              let inode = UInt64(parts[0]),
              let size = UInt64(parts[1]),
              let millis = Int64(parts[2])
        else {
            return nil
        }
        self.init(inode: inode, size: size, modifiedAt: TimeInterval(millis) / 1_000)
    }

    /// 比较序列化后的值，避免浮点精度差异。
    public func matches(_ other: ExecutableFingerprint?) -> Bool {
        guard let other else { return false }
        return description == other.description
    }
}

/// 单实例锁文件内容：第一行 PID，第二行可执行文件指纹（旧版本只有 PID）。
public struct InstanceLockRecord: Equatable, Sendable {
    public let processID: Int32
    public let fingerprint: ExecutableFingerprint?

    public init(processID: Int32, fingerprint: ExecutableFingerprint?) {
        self.processID = processID
        self.fingerprint = fingerprint
    }

    public init?(_ text: String) {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard let first = lines.first, let pid = Int32(first.trimmingCharacters(in: .whitespaces)), pid > 0 else {
            return nil
        }
        self.init(processID: pid, fingerprint: lines.count > 1 ? ExecutableFingerprint(lines[1]) : nil)
    }

    public var serialized: String {
        if let fingerprint {
            return "\(processID)\n\(fingerprint)\n"
        }
        return "\(processID)\n"
    }

    /// 正在运行的实例是否来自另一个可执行文件（被覆盖安装前的旧文件，或旧版本没有记录指纹）。
    public func isDifferentBuild(from current: ExecutableFingerprint?) -> Bool {
        guard let current else { return false }
        return !current.matches(fingerprint)
    }
}

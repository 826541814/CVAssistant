import AppKit
import CVAssistantCore
import Darwin
import Foundation

/// 保证同一时间只运行一个 CVAssistant。锁文件记录 PID 和可执行文件指纹，
/// 新启动的进程如果发现正在运行的是另一个可执行文件（覆盖安装前的旧版本），会让旧进程退出并接管。
final class SingleInstanceCoordinator {
    static let activationNotificationName = Notification.Name("com.cvassistant.app.activate")

    /// 请旧进程正常退出后最多等待的时间。
    private static let gracefulQuitTimeout: TimeInterval = 5
    /// 强制结束后最多等待的时间。
    private static let forceQuitTimeout: TimeInterval = 3
    private static let pollInterval: UInt64 = 200_000_000

    private var lockFileDescriptor: Int32 = -1

    static var currentFingerprint: ExecutableFingerprint? {
        Bundle.main.executableURL.flatMap(ExecutableFingerprint.init(fileAt:))
    }

    func acquire() -> Bool {
        guard lockFileDescriptor < 0 else { return true }
        guard let lockURL = try? lockFileURL() else { return false }

        let descriptor = open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { return false }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return false
        }
        lockFileDescriptor = descriptor
        writeLockRecord()
        return true
    }

    /// 正在运行（持有锁）的实例信息。
    func runningInstance() -> InstanceLockRecord? {
        guard let url = try? lockFileURL(),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            return nil
        }
        return InstanceLockRecord(text)
    }

    /// 正在运行的实例是否来自另一个可执行文件，需要被当前进程接管。
    func shouldTakeOverRunningInstance() -> Bool {
        guard let record = runningInstance(),
              record.processID != getpid(),
              runningApplication(pid: record.processID) != nil
        else {
            return false
        }
        return record.isDifferentBuild(from: Self.currentFingerprint)
    }

    /// 让旧进程退出并拿到锁：先请它正常退出，超时后强制结束。成功拿到锁返回 true。
    @MainActor
    func takeOverRunningInstance() async -> Bool {
        guard let record = runningInstance(),
              let app = runningApplication(pid: record.processID)
        else {
            return await waitForLock(timeout: Self.forceQuitTimeout)
        }
        NSLog("CVAssistant: 检测到旧进程 %d，正在接管", record.processID)
        app.terminate()
        if await waitForLock(timeout: Self.gracefulQuitTimeout) { return true }
        NSLog("CVAssistant: 旧进程未正常退出，强制结束 %d", record.processID)
        app.forceTerminate()
        return await waitForLock(timeout: Self.forceQuitTimeout)
    }

    func requestActivationOfRunningInstance() {
        DistributedNotificationCenter.default().postNotificationName(
            Self.activationNotificationName,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    func release() {
        guard lockFileDescriptor >= 0 else { return }
        flock(lockFileDescriptor, LOCK_UN)
        close(lockFileDescriptor)
        lockFileDescriptor = -1
    }

    deinit {
        release()
    }

    // MARK: - Private

    @MainActor
    private func waitForLock(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if acquire() { return true }
            try? await Task.sleep(nanoseconds: Self.pollInterval)
        }
        return acquire()
    }

    /// 只认同一个 Bundle ID 的进程，避免 PID 被系统复用后误结束别的程序。
    private func runningApplication(pid: Int32) -> NSRunningApplication? {
        guard let app = NSRunningApplication(processIdentifier: pid),
              !app.isTerminated,
              let bundleID = app.bundleIdentifier,
              bundleID == Bundle.main.bundleIdentifier
        else {
            return nil
        }
        return app
    }

    private func lockFileURL() throws -> URL {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = baseURL.appendingPathComponent("CVAssistant", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory.appendingPathComponent("CVAssistant.lock")
    }

    private func writeLockRecord() {
        guard lockFileDescriptor >= 0 else { return }
        let text = InstanceLockRecord(processID: getpid(), fingerprint: Self.currentFingerprint).serialized
        ftruncate(lockFileDescriptor, 0)
        lseek(lockFileDescriptor, 0, SEEK_SET)
        text.withCString { pointer in
            _ = Darwin.write(lockFileDescriptor, pointer, strlen(pointer))
        }
    }
}

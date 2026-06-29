import Darwin
import Foundation

final class SingleInstanceCoordinator {
    static let activationNotificationName = Notification.Name("com.cvassistant.app.activate")

    private var lockFileDescriptor: Int32 = -1

    func acquire() -> Bool {
        guard lockFileDescriptor < 0 else { return true }

        do {
            let directory = try supportDirectory()
            let lockURL = directory.appendingPathComponent("CVAssistant.lock")
            let descriptor = open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
            guard descriptor >= 0 else { return false }

            guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
                close(descriptor)
                return false
            }

            lockFileDescriptor = descriptor
            writeCurrentProcessID()
            return true
        } catch {
            return false
        }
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

    private func supportDirectory() throws -> URL {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = baseURL.appendingPathComponent("CVAssistant", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory
    }

    private func writeCurrentProcessID() {
        guard lockFileDescriptor >= 0 else { return }
        let text = "\(getpid())\n"
        ftruncate(lockFileDescriptor, 0)
        lseek(lockFileDescriptor, 0, SEEK_SET)
        text.withCString { pointer in
            _ = Darwin.write(lockFileDescriptor, pointer, strlen(pointer))
        }
    }
}

import AppKit
import CVAssistantCore

/// 监视自己的 App 是否被覆盖安装（例如从 DMG 拖进“应用程序”并选择替换）。
/// 发现新文件且已拷贝完成后，启动新版本；新版本启动时会让当前进程退出并接管。
@MainActor
final class BundleReplacementWatcher {
    private static let pollInterval: TimeInterval = 3

    private let bundleURL: URL
    private let executableURL: URL
    private let launchFingerprint: ExecutableFingerprint
    private var pendingFingerprint: ExecutableFingerprint?
    private var isRelaunching = false
    private var timer: Timer?

    /// 只在以 .app 形式运行时启用（调试时直接运行可执行文件不需要）。
    init?(bundle: Bundle = .main) {
        guard bundle.bundleURL.pathExtension == "app",
              let executableURL = bundle.executableURL,
              let fingerprint = ExecutableFingerprint(fileAt: executableURL)
        else {
            return nil
        }
        bundleURL = bundle.bundleURL
        self.executableURL = executableURL
        launchFingerprint = fingerprint
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func check() {
        guard !isRelaunching else { return }
        guard let current = ExecutableFingerprint(fileAt: executableURL),
              !current.matches(launchFingerprint)
        else {
            // 文件还没换，或正在拷贝中暂时不存在。
            pendingFingerprint = nil
            return
        }
        // 连续两次读到相同的新指纹，才认为拷贝已完成，避免启动拷贝了一半的 App。
        guard current.matches(pendingFingerprint) else {
            pendingFingerprint = current
            return
        }
        relaunch()
    }

    private func relaunch() {
        isRelaunching = true
        NSLog("CVAssistant: 检测到 App 已被覆盖安装，正在启动新版本")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration) { _, error in
            guard let error else { return }
            // 启动失败（例如新文件损坏）：保留当前进程继续运行，不中断用户。
            Task { @MainActor [weak self] in
                NSLog("CVAssistant: 启动新版本失败：%@", error.localizedDescription)
                self?.isRelaunching = false
                self?.pendingFingerprint = nil
            }
        }
    }
}

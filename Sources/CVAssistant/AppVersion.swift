import Foundation

enum AppVersion {
    static let repositoryOwner = "826541814"
    static let repositoryName = "CVAssistant"

    static var latestReleaseURL: URL {
        URL(string: "https://api.github.com/repos/\(repositoryOwner)/\(repositoryName)/releases/latest")!
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? textFile(named: "VERSION")
            ?? "0.1.0"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            ?? textFile(named: "BUILD_NUMBER")
            ?? "1"
    }

    static var displayText: String {
        "版本 \(currentVersion)（Build \(buildNumber)）"
    }

    static var userAgent: String {
        "CVAssistant/\(currentVersion)"
    }

    private static func textFile(named name: String) -> String? {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(name)
        guard let value = try? String(contentsOf: url, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else {
            return nil
        }
        return value
    }
}

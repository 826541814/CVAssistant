import Foundation
import CVAssistantCore

struct AvailableUpdate: Equatable {
    let currentVersion: String
    let latestVersion: String
    let downloadURL: URL
    let releaseNotes: String
}

enum UpdateCheckResult: Equatable {
    case upToDate(latestVersion: String)
    case updateAvailable(AvailableUpdate)
}

enum UpdateCheckError: LocalizedError {
    case invalidResponse
    case noPublishedRelease

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "更新服务器返回了无法识别的内容。"
        case .noPublishedRelease:
            return "还没有可用的公开版本。"
        }
    }
}

actor UpdateChecker {
    private let releaseURL: URL
    private let session: URLSession

    init(releaseURL: URL = AppVersion.latestReleaseURL, session: URLSession = .shared) {
        self.releaseURL = releaseURL
        self.session = session
    }

    func check(currentVersion: String = AppVersion.currentVersion) async throws -> UpdateCheckResult {
        var request = URLRequest(url: releaseURL)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue(AppVersion.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              200..<300 ~= httpResponse.statusCode
        else {
            throw UpdateCheckError.invalidResponse
        }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard !release.isDraft, !release.isPrerelease else {
            throw UpdateCheckError.noPublishedRelease
        }

        let latestVersion = release.tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard VersionComparator.isNewer(latestVersion, than: currentVersion) else {
            return .upToDate(latestVersion: latestVersion)
        }

        let downloadURL = release.preferredDownloadURL ?? release.htmlURL
        let update = AvailableUpdate(
            currentVersion: currentVersion,
            latestVersion: latestVersion,
            downloadURL: downloadURL,
            releaseNotes: release.body ?? ""
        )
        return .updateAvailable(update)
    }
}

private struct GitHubRelease: Decodable {
    let tagName: String
    let body: String?
    let htmlURL: URL
    let isDraft: Bool
    let isPrerelease: Bool
    let assets: [GitHubReleaseAsset]

    var preferredDownloadURL: URL? {
        let dmgAssets = assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        return dmgAssets.first { $0.name.lowercased().contains("notarized") }?.browserDownloadURL
            ?? dmgAssets.first?.browserDownloadURL
            ?? assets.first?.browserDownloadURL
    }

    private enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body
        case htmlURL = "html_url"
        case isDraft = "draft"
        case isPrerelease = "prerelease"
        case assets
    }
}

private struct GitHubReleaseAsset: Decodable {
    let name: String
    let browserDownloadURL: URL

    private enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

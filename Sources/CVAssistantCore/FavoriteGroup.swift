import Foundation

/// 收藏分组。
public struct FavoriteGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let sortOrder: Int

    public init(id: String = UUID().uuidString, name: String, sortOrder: Int) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
    }

    public static let maxNameLength = 20

    /// 去掉首尾空白、截断过长名称；为空时返回 nil。
    public static func normalizedName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxNameLength))
    }
}

/// 收藏列表按分组筛选。
public enum FavoriteGroupFilter: Equatable, Sendable {
    /// 全部收藏。
    case all
    /// 不属于任何分组的收藏。
    case ungrouped
    case group(String)
}

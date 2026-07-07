import Foundation

public enum VersionComparator {
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        compare(candidate, current) == .orderedDescending
    }

    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = numericComponents(from: lhs)
        let right = numericComponents(from: rhs)
        let count = max(left.count, right.count)

        for index in 0..<count {
            let leftValue = index < left.count ? left[index] : 0
            let rightValue = index < right.count ? right[index] : 0
            if leftValue > rightValue { return .orderedDescending }
            if leftValue < rightValue { return .orderedAscending }
        }

        return .orderedSame
    }

    private static func numericComponents(from rawVersion: String) -> [Int] {
        let normalized = rawVersion
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .drop { $0 == "v" }

        let values = normalized
            .split { !$0.isNumber }
            .compactMap { Int($0) }

        return values.isEmpty ? [0] : values
    }
}

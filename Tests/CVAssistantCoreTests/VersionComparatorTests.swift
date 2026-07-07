import Testing
@testable import CVAssistantCore

@Test func versionComparatorHandlesSemanticTags() {
    #expect(VersionComparator.isNewer("v0.1.1", than: "0.1.0"))
    #expect(VersionComparator.isNewer("1.0.0", than: "0.9.9"))
    #expect(!VersionComparator.isNewer("0.1.0", than: "0.1.0"))
    #expect(!VersionComparator.isNewer("0.1.0", than: "0.1.1"))
}

@Test func versionComparatorPadsMissingSegments() {
    #expect(VersionComparator.compare("1.0", "1.0.0") == .orderedSame)
    #expect(VersionComparator.compare("1.0.1", "1") == .orderedDescending)
    #expect(VersionComparator.compare("1", "1.0.1") == .orderedAscending)
}

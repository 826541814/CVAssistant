import Foundation
import Testing
@testable import CVAssistantCore

private func makeGroupStore() throws -> (HistoryStore, URL) {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return (try HistoryStore(path: directory.appendingPathComponent("history.sqlite")), directory)
}

private func add(_ store: HistoryStore, _ text: String) throws -> ClipboardItem {
    try #require(try store.addText(text, sourceAppName: nil, sourceAppBundleID: nil, maxItems: 50))
}

@Test func favoriteGroupsCreateRenameAndPersist() throws {
    let (store, directory) = try makeGroupStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let work = try store.createFavoriteGroup(name: "  工作  ")
    let address = try store.createFavoriteGroup(name: "地址")
    #expect(try store.favoriteGroups().map(\.name) == ["工作", "地址"])

    try store.renameFavoriteGroup(id: work.id, name: "常用回复")
    let reopened = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))
    #expect(try reopened.favoriteGroups().map(\.id) == [work.id, address.id])
    #expect(try reopened.favoriteGroups().first?.name == "常用回复")

    #expect(throws: HistoryStoreError.self) { try store.createFavoriteGroup(name: "   ") }
    #expect(throws: HistoryStoreError.self) { try store.renameFavoriteGroup(id: work.id, name: "\n") }
    let long = try store.createFavoriteGroup(name: String(repeating: "长", count: 40))
    #expect(long.name.count == FavoriteGroup.maxNameLength)
}

@Test func moveToGroupFavoritesAndFilters() throws {
    let (store, directory) = try makeGroupStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let group = try store.createFavoriteGroup(name: "地址")
    let a = try add(store, "公司地址")
    let b = try add(store, "家庭地址")
    let c = try add(store, "随手收藏")
    _ = try add(store, "普通记录")
    try store.setFavorite(id: c.id, isFavorite: true)

    // 未收藏的条目移入分组时自动收藏。
    try store.moveToFavoriteGroup(id: a.id, groupID: group.id)
    try store.moveToFavoriteGroup(id: b.id, groupID: group.id)

    #expect(try store.query(favoritesOnly: true).count == 3)
    #expect(Set(try store.query(favoritesOnly: true, favoriteGroup: .group(group.id)).map(\.id)) == [a.id, b.id])
    #expect(try store.query(favoritesOnly: true, favoriteGroup: .ungrouped).map(\.id) == [c.id])
    #expect(try store.query(searchText: "公司", favoritesOnly: true, favoriteGroup: .group(group.id)).map(\.id) == [a.id])
    #expect(try store.query(searchText: "公司", favoritesOnly: true, favoriteGroup: .ungrouped).isEmpty)

    // 移回未分组。
    try store.moveToFavoriteGroup(id: b.id, groupID: nil)
    #expect(Set(try store.query(favoritesOnly: true, favoriteGroup: .ungrouped).map(\.id)) == [b.id, c.id])

    #expect(throws: HistoryStoreError.self) { try store.moveToFavoriteGroup(id: c.id, groupID: "missing") }
}

@Test func deletingGroupKeepsItsFavorites() throws {
    let (store, directory) = try makeGroupStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let group = try store.createFavoriteGroup(name: "临时")
    let item = try add(store, "组内内容")
    try store.moveToFavoriteGroup(id: item.id, groupID: group.id)
    try store.deleteFavoriteGroup(id: group.id)

    #expect(try store.favoriteGroups().isEmpty)
    let kept = try #require(try store.query(favoritesOnly: true, favoriteGroup: .ungrouped).first)
    #expect(kept.id == item.id)
    #expect(kept.favoriteGroupID == nil)
}

@Test func unfavoritingClearsGroupAndRestorePreservesIt() throws {
    let (store, directory) = try makeGroupStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let group = try store.createFavoriteGroup(name: "代码")
    let item = try add(store, "git status")
    try store.moveToFavoriteGroup(id: item.id, groupID: group.id)

    let grouped = try #require(try store.query(favoritesOnly: true).first)
    #expect(grouped.favoriteGroupID == group.id)

    // 删除后撤销，分组归属要恢复。
    try store.deleteItem(id: item.id, preserveResources: true)
    try store.restoreItem(grouped)
    #expect(try store.query(favoritesOnly: true, favoriteGroup: .group(group.id)).map(\.id) == [item.id])

    try store.setFavorite(id: item.id, isFavorite: false)
    try store.setFavorite(id: item.id, isFavorite: true)
    #expect(try store.query(favoritesOnly: true, favoriteGroup: .ungrouped).map(\.id) == [item.id])
}

@Test func reorderingInsideGroupDoesNotDisturbOthers() throws {
    let (store, directory) = try makeGroupStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let group = try store.createFavoriteGroup(name: "组")
    let x = try add(store, "x")
    let y = try add(store, "y")
    let z = try add(store, "z")
    try store.moveToFavoriteGroup(id: x.id, groupID: group.id)
    try store.setFavorite(id: y.id, isFavorite: true)
    try store.moveToFavoriteGroup(id: z.id, groupID: group.id)
    #expect(try store.query(favoritesOnly: true).map(\.id) == [z.id, y.id, x.id])

    // 只在分组内把 x 排到 z 前面；y 仍在 x、z 之间的位置不变。
    try store.reorderFavorites(ids: [x.id, z.id])
    #expect(try store.query(favoritesOnly: true, favoriteGroup: .group(group.id)).map(\.id) == [x.id, z.id])
    #expect(try store.query(favoritesOnly: true).map(\.id) == [x.id, y.id, z.id])
}

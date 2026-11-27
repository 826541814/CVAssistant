import Foundation
import Testing
@testable import CVAssistantCore

@Test func fingerprintRoundTripsAndDetectsReplacement() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CVAFingerprint-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let file = dir.appendingPathComponent("CVAssistant")
    try Data("old".utf8).write(to: file)
    let original = try #require(ExecutableFingerprint(fileAt: file))
    #expect(original.matches(ExecutableFingerprint(original.description)))
    #expect(original.matches(ExecutableFingerprint(fileAt: file)))

    // 模拟 Finder 覆盖安装：删除旧文件后写入同名新文件。
    let replacement = dir.appendingPathComponent("CVAssistant.new")
    try Data("newer".utf8).write(to: replacement)
    try FileManager.default.removeItem(at: file)
    try FileManager.default.moveItem(at: replacement, to: file)
    #expect(!original.matches(ExecutableFingerprint(fileAt: file)))

    #expect(ExecutableFingerprint(fileAt: dir.appendingPathComponent("missing")) == nil)
    #expect(ExecutableFingerprint("bad") == nil)
}

@Test func lockRecordParsesOldAndNewFormats() {
    let fingerprint = ExecutableFingerprint(inode: 42, size: 1_024, modifiedAt: 1_700_000_000.123)
    let record = InstanceLockRecord(processID: 123, fingerprint: fingerprint)
    #expect(InstanceLockRecord(record.serialized) == record)

    let legacy = InstanceLockRecord("456\n")
    #expect(legacy == InstanceLockRecord(processID: 456, fingerprint: nil))
    #expect(InstanceLockRecord("") == nil)
    #expect(InstanceLockRecord("abc\n") == nil)

    // 旧版本没写指纹：视为不同构建，需要接管。
    #expect(legacy?.isDifferentBuild(from: fingerprint) == true)
    #expect(record.isDifferentBuild(from: fingerprint) == false)
    let other = ExecutableFingerprint(inode: 43, size: 1_024, modifiedAt: 1_700_000_000.123)
    #expect(record.isDifferentBuild(from: other) == true)
    // 读不到自己的指纹时不接管，保持原来的“唤起已运行实例”行为。
    #expect(record.isDifferentBuild(from: nil) == false)
}

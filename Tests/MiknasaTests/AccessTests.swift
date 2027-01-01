import XCTest

@testable import Miknasa

final class AccessTests: XCTestCase {
  func testRefusedFolderIsNoticedAndRecovers() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    let folder = root.appendingPathComponent("Downloads")
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      chmod(folder.path, 0o700)
      try? fm.removeItem(at: root)
    }
    XCTAssertEqual(Access.check(folder), .allowed, "An empty folder is not a refused one")
    chmod(folder.path, 0)
    XCTAssertEqual(Access.check(folder), .denied)
    XCTAssertEqual(
      try FilePolicy(home: root, excluded: []).scan().issues.first?.reason, .permission)
    chmod(folder.path, 0o700)
    XCTAssertEqual(Access.check(folder), .allowed)
    XCTAssertEqual(Access.check(root.appendingPathComponent("none")), .missing)
  }
  func testAppleCachesAreNeverOpened() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    for owner in ["com.apple.Music", "com.example.player"] {
      let folder = root.appendingPathComponent("Library/Caches/" + owner)
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
      let file = folder.appendingPathComponent("old.cache")
      try Data("x".utf8).write(to: file)
      try fm.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: file.path)
    }
    let files = try FilePolicy(home: root, excluded: []).scan().files
    XCTAssertEqual(
      files.map { $0.url.deletingLastPathComponent().lastPathComponent }, ["com.example.player"])
  }
  func testOnlyTheFoldersThatMatterAreAskedAbout() {
    let home = URL(fileURLWithPath: "/Users/sample")
    func names(_ path: String) -> [String] {
      Access.needed(for: URL(fileURLWithPath: path), home: home).map(\.lastPathComponent)
    }
    XCTAssertEqual(names("/Users/sample"), ["Downloads", "Documents", "Desktop"])
    XCTAssertEqual(names("/Users/sample/Documents/Work"), ["Documents"])
    XCTAssertEqual(names("/Users/sample/DocumentsOld"), ["DocumentsOld"])
    XCTAssertEqual(names("/Volumes/Disk"), ["Disk"])
    XCTAssertEqual(
      Access.service(home.appendingPathComponent("Downloads/a"), home: home),
      "SystemPolicyDownloadsFolder")
    XCTAssertEqual(
      Access.service(URL(fileURLWithPath: "/Volumes/Disk"), home: home),
      "SystemPolicyRemovableVolumes")
    XCTAssertNil(Access.service(home.appendingPathComponent("Pictures"), home: home))
  }
  @MainActor func testBlockedListFollowsTheAnswer() async {
    let model = Model()
    let folder = URL(fileURLWithPath: "/private/sample/Downloads")
    let before = model.asked
    defer { model.asked = before }
    model.asking = folder
    model.answered(folder, .denied)
    model.answered(folder, .denied)
    XCTAssertEqual(model.blocked, [folder])
    XCTAssertNil(model.asking)
    model.answered(folder, .allowed)
    XCTAssertTrue(model.blocked.isEmpty)
    // Refusing the music question is fine, so it never shows a problem.
    model.answered(Access.music(home: folder), .denied)
    XCTAssertTrue(model.blocked.isEmpty)
  }
}

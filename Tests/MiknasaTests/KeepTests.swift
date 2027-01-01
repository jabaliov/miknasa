import XCTest

@testable import Miknasa

final class KeepTests: XCTestCase {
  // A cache and an installer, as Mole and the built-in scan would list them.
  private func scan(_ home: SampleHome) throws -> Scan {
    let cache = try home.add("Library/Caches/com.example.app/data.bin", "cache")
    let rest = try home.add("Library/Application Support/Old App/settings", "old")
    let installer = try home.add("Downloads/Old.dmg")
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSince1970: 1_500_000_000)], ofItemAtPath: installer)
    try FileManager.default.createDirectory(
      atPath: home.path("Library/Logs"), withIntermediateDirectories: true)
    let deep = try home.policy.review(
      [
        .init(path: (cache as NSString).deletingLastPathComponent, group: "App caches", bytes: 50),
        .init(path: rest, group: "App leftovers", bytes: 3),
      ], kind: .cleanup, scope: nil)
    return try home.policy.scan().adding(deep)
  }

  func testLastScanComesBackTheSame() throws {
    let home = try SampleHome()
    let kept = home.url.appendingPathComponent("kept")
    var scan = try scan(home)
    XCTAssertEqual(scan.files.count, 3)
    scan.skipped = 4
    scan.basic = .offline
    scan.issues = [.init(root: .log, path: "/x", reason: .permission)]
    LastScan.save(scan, in: kept)
    let back = try XCTUnwrap(LastScan.load(in: kept))
    XCTAssertEqual(back.files, scan.files)
    XCTAssertEqual(back.date, scan.date)
    XCTAssertEqual(back.skipped, 4)
    XCTAssertEqual(back.basic, .offline)
    XCTAssertEqual(back.issues, scan.issues)
    // Nothing changed, so everything is still ready to be approved.
    XCTAssertEqual(home.policy.ready(back.files), scan.files)
    let file = kept.appendingPathComponent(LastScan.name).path
    let mode = try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int
    XCTAssertEqual(mode, 0o600)
    LastScan.save(nil, in: kept)
    XCTAssertFalse(FileManager.default.fileExists(atPath: file))
  }

  func testOldScanIsForgotten() throws {
    let home = try SampleHome()
    let kept = home.url.appendingPathComponent("kept")
    let scan = try scan(home)
    LastScan.save(scan, in: kept)
    XCTAssertNotNil(LastScan.load(in: kept, now: scan.date + Keep.limit - 60))
    XCTAssertNil(LastScan.load(in: kept, now: scan.date + Keep.limit))
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: kept.appendingPathComponent(LastScan.name).path))
  }

  func testSavedListIsNotPermission() throws {
    let home = try SampleHome()
    let kept = home.url.appendingPathComponent("kept")
    var scan = try scan(home)
    let note = try home.add("Documents/note.txt")
    let real = scan.files[0]
    scan.files.append(
      Candidate(
        url: URL(fileURLWithPath: note), kind: .cleanup, device: real.device, inode: real.inode,
        bytes: 1, modified: real.modified, changed: real.changed))
    scan.files.append(
      Candidate(
        url: URL(fileURLWithPath: note), kind: .large, device: real.device, inode: real.inode,
        bytes: 1, modified: real.modified, changed: real.changed, scope: home.url))
    LastScan.save(scan, in: kept)
    let back = try XCTUnwrap(LastScan.load(in: kept))
    XCTAssertFalse(back.files.contains { $0.kind == .large })
    XCTAssertFalse(home.policy.ready(back.files).contains { $0.url.path == note })
  }

  func testOnlyCachesAreBroughtUpToDate() throws {
    let home = try SampleHome()
    let scan = try scan(home)
    try home.add("Library/Caches/com.example.app/new.bin")
    try home.add("Library/Application Support/Old App/settings", "the app is back")
    try FileManager.default.removeItem(atPath: home.path("Downloads/Old.dmg"))
    let ready = home.policy.ready(scan.files)
    XCTAssertEqual(ready.map(\.url.lastPathComponent), ["com.example.app"])
    // What is approved now is what is on disk now, so it can move.
    let outcome = try home.policy.apply(ready) { _ in }
    XCTAssertEqual(outcome.moved.count, 1)
  }

  func testTrashKnowsWhatIsLeft() throws {
    let home = try SampleHome()
    let kept = home.url.appendingPathComponent("kept")
    let trash = home.url.appendingPathComponent("Trash")
    let one = URL(fileURLWithPath: try home.add("Trash/one", "1"))
    let two = URL(fileURLWithPath: try home.add("Trash/two", "22"))
    try home.add("Trash/.DS_Store")
    TrashBin.remember([(one, 700), (two, 300)], in: kept)
    XCTAssertEqual(TrashBin.look(trash, kept: kept).ours, 1000)
    // As macOS does without Full Disk Access: names are hidden, known items can be checked.
    try FileManager.default.setAttributes([.posixPermissions: 0o111], ofItemAtPath: trash.path)
    var bin = TrashBin.look(trash, kept: kept)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: trash.path)
    XCTAssertEqual(bin, TrashBin(count: 2, bytes: 1000, whole: false, ours: 1000))
    try FileManager.default.removeItem(at: one)
    XCTAssertEqual(TrashBin.look(trash, kept: kept).ours, 300)
    // Another file with the same name is not the one that was moved.
    try FileManager.default.moveItem(at: two, to: home.url.appendingPathComponent("back"))
    try home.add("Trash/two", "other")
    XCTAssertEqual(TrashBin.look(trash, kept: kept).ours, 0)
    try FileManager.default.removeItem(at: two)
    bin = TrashBin.look(trash, kept: kept)
    XCTAssertEqual(bin.count, 0)
    XCTAssertTrue(bin.whole)
    XCTAssertEqual(TrashBin.look(home.url.appendingPathComponent("none"), kept: kept).count, 0)
  }

  func testTestsNeverTouchTheRealList() {
    XCTAssertFalse(Keep.folder.path.contains("Application Support"))
  }

  func testReminderOnlyWhenItMatters() {
    XCTAssertFalse(TrashBin(count: 3, bytes: 900, whole: true).matters(full: true))
    XCTAssertTrue(TrashBin(count: 1, bytes: 5_000_000, whole: true).matters(full: false))
    XCTAssertFalse(TrashBin(count: 3).matters(full: false))
    XCTAssertTrue(TrashBin(count: 3).matters(full: true))
    XCTAssertTrue(TrashBin(count: 20).matters(full: false))
    XCTAssertFalse(TrashBin().matters(full: true))
  }
}

import AppKit
import CoreImage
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

  @MainActor func testExcludingAFolderKeepsTheOtherResults() throws {
    let home = try SampleHome()
    let before = UserDefaults.standard.object(forKey: "exclude")
    defer {
      UserDefaults.standard.set(before, forKey: "exclude")
      LastScan.save(nil)
    }
    let model = Model()
    model.excluded = []
    let scan = try scan(home)
    LastScan.save(scan)
    model.clean.show(scan)
    model.clean.selection = Set(scan.files.map(\.id))
    // A folder with nothing from the scan changes nothing.
    model.excluded = [home.path("Library/CloudStorage")]
    XCTAssertEqual(model.clean.scan?.files, scan.files)
    XCTAssertEqual(LastScan.load()?.files, scan.files)
    model.excluded.append(home.path("Downloads"))
    let left = scan.files.filter { $0.url.lastPathComponent != "Old.dmg" }
    XCTAssertEqual(left.count, 2)
    XCTAssertEqual(model.clean.scan?.files, left)
    XCTAssertEqual(model.clean.selection, Set(left.map(\.id)))
    XCTAssertEqual(LastScan.load()?.files, left)
    XCTAssertEqual(LastScan.load()?.date, scan.date)
    // Taking a folder off the list does not clear anything either.
    model.excluded.removeLast()
    XCTAssertEqual(model.clean.scan?.files, left)
    model.excluded.append(home.path("Library"))
    XCTAssertNil(model.clean.scan)
    XCTAssertNil(LastScan.load())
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

  // What macOS does when a file is opened or previewed.
  private func look(at path: String) {
    XCTAssertEqual(setxattr(path, "com.apple.lastuseddate#PS", "now", 3, 0, 0), 0)
  }

  func testLookingAtFilesDoesNotStopCleaning() throws {
    let home = try SampleHome()
    let names = ["a1", "a2", "b1", "b2", "c1", "c2"]
    for name in names { try home.add("Downloads/" + name, "copy " + name.prefix(1)) }
    let scan = try home.policy.review(
      names.map {
        .init(path: home.path("Downloads/" + $0), group: String($0.prefix(1)), bytes: 6)
      },
      kind: .duplicate, scope: URL(fileURLWithPath: home.path("Downloads")))
    XCTAssertEqual(scan.files.count, 6)
    let plan = scan.files.filter { $0.url.lastPathComponent.hasSuffix("2") }
    // A copy that stays was previewed. It is the same file, so nothing is refused.
    look(at: home.path("Downloads/a1"))
    XCTAssertEqual(try home.policy.apply(plan, listed: scan.files) { _ in }.moved.count, 3)
    // A chosen copy was previewed too, and another group lost the copy that stays.
    look(at: home.path("Downloads/a2"))
    try home.add("Downloads/c1", "edited")
    let (ready, stays) = home.policy.ready(plan, listed: scan.files)
    XCTAssertEqual(ready.map(\.url.lastPathComponent).sorted(), ["a2", "b2"])
    XCTAssertEqual(stays.map(\.url.lastPathComponent).sorted(), ["a1", "b1"])
    XCTAssertEqual(try home.policy.apply(ready, listed: stays) { _ in }.moved.count, 2)
    // Different text in a copy is still caught, even with the old size and date.
    let file = home.path("Downloads/b2")
    let date = try FileManager.default.attributesOfItem(atPath: file)[.modificationDate]!
    try Data("COPY b".utf8).write(to: URL(fileURLWithPath: file), options: [])
    try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file)
    let again = home.policy.ready(plan, listed: scan.files).plan
    let outcome = try home.policy.apply(again, listed: scan.files) { _ in }
    XCTAssertFalse(outcome.moved.contains { $0.url.path == file })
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

  func testOnlyDeletedFilesAreCountedAndOnlyOnce() throws {
    let home = try SampleHome()
    let kept = home.url.appendingPathComponent("kept")
    let trash = home.url.appendingPathComponent("Trash")
    let files = try ["gone", "back", "waits"].map {
      URL(fileURLWithPath: try home.add("Trash/" + $0, $0))
    }
    TrashBin.remember([(files[0], 5_000_000), (files[1], 700)], in: kept)
    XCTAssertEqual(Saved.load(in: kept), Saved())
    try FileManager.default.removeItem(at: files[0])
    // Cleaning again before anyone looked must not lose the first file.
    TrashBin.remember([(files[2], 300)], in: kept)
    try FileManager.default.moveItem(at: files[1], to: home.url.appendingPathComponent("home"))
    XCTAssertEqual(TrashBin.look(trash, kept: kept).ours, 300)
    XCTAssertEqual(Saved.load(in: kept), Saved(bytes: 5_000_000, count: 1))
    XCTAssertEqual(TrashBin.look(trash, kept: kept).ours, 300)
    XCTAssertEqual(Saved.load(in: kept), Saved(bytes: 5_000_000, count: 1))
    try FileManager.default.removeItem(at: files[2])
    DispatchQueue.concurrentPerform(iterations: 8) { _ in _ = TrashBin.settle(in: kept) }
    XCTAssertEqual(Saved.load(in: kept), Saved(bytes: 5_000_300, count: 2))
    Saved.forget(in: kept)
    XCTAssertEqual(Saved.load(in: kept), Saved())
  }

  func testDisconnectedDiskIsNotCounted() {
    let item = TrashBin.Moved(path: "/Volumes/No Such Disk/.Trashes/501/a", inode: 9, bytes: 1)
    XCTAssertEqual(TrashBin.fate(item), .unknown)
  }

  func testRoundNumberShowsOnce() {
    let gb: UInt64 = 1_000_000_000
    XCTAssertNil(Saved(bytes: 9 * gb).passed(adding: 9 * gb))
    XCTAssertEqual(Saved(bytes: 12 * gb).passed(adding: 3 * gb), 10 * gb)
    XCTAssertNil(Saved(bytes: 13 * gb).passed(adding: gb))
    XCTAssertEqual(Saved(bytes: 120 * gb).passed(adding: 90 * gb), 100 * gb)
    XCTAssertFalse(Saved(bytes: 18, count: 3).worthShowing)
  }

  @MainActor func testSharedCodeAndMessage() throws {
    let code = try XCTUnwrap(Sharing.code(Sharing.link.absoluteString))
    let large = CIImage(cgImage: code).transformed(by: .init(scaleX: 8, y: 8))
    let found = CIDetector(ofType: CIDetectorTypeQRCode, context: nil)?.features(in: large)
    XCTAssertEqual(
      (found?.first as? CIQRCodeFeature)?.messageString, Sharing.link.absoluteString)
    let model = Model()
    model.saved = Saved(bytes: 12_400_000_000, count: 1280)
    model.ar = false
    XCTAssertTrue(model.invitation(withSize: true).contains("12.4 GB"))
    XCTAssertFalse(model.invitation(withSize: false).contains("12.4"))
    model.ar = true
    XCTAssertTrue(model.invitation(withSize: true).contains("نظّفت"))
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    XCTAssertTrue(Sharing.copy("مرحبًا", to: board))
    XCTAssertEqual(board.string(forType: .string), "مرحبًا\n" + Sharing.link.absoluteString)
    model.saved = Saved()
    XCTAssertFalse(model.invitation(withSize: true).contains("نظّفت"))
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

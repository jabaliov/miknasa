import XCTest

@testable import Miknasa

final class BucketTests: XCTestCase {
  func file(
    _ path: String, _ group: String = "", _ kind: Candidate.Kind = .cleanup, folder: Bool = false
  )
    -> Candidate
  {
    Candidate(
      url: URL(fileURLWithPath: "/Users/me/" + path), kind: kind, device: 1, inode: 1, bytes: 10,
      modified: .now, changed: 1, isFolder: folder, group: group)
  }

  func testPlainCategories() {
    let cases: [(Candidate, Bucket)] = [
      (file("Library/Caches/pip", "User essentials"), .apps),
      (file("Library/Caches/Microsoft Edge", "User essentials"), .browsers),
      (file("Library/Application Support/Google/GoogleUpdater/crx_cache/a", "Browsers"), .browsers),
      (file("Library/Application Support/Notion/Cache/Cache_Data", "Apps & utilities"), .apps),
      (file("Library/Logs/DiagnosticReports/a.ips", "User essentials"), .logs),
      (file("Library/Application Support/Code/Crashpad/a.dmp", "Application Support"), .logs),
      (file(".npm/_cacache/content-v2", "Developer tools"), .developer),
      (file("Library/Caches/Homebrew/a", "Developer tools"), .developer),
      (file("Library/Developer/Xcode/DerivedData/A", "Whatever"), .developer),
      (file("Library/Containers/gone.app", "App leftovers"), .leftovers),
      (file("Downloads/a.dmg", "", .installer), .installers),
      (file("Library/Caches/a.tmp", "", .cache), .apps),
      (file("Library/Logs/a.log", "", .log), .logs),
    ]
    for (file, bucket) in cases { XCTAssertEqual(file.bucket, bucket, file.url.path) }
  }

  // Only places that are plainly caches or logs may be recommended, whatever Mole calls them.
  func testUnclearItemsAreNeverRecommended() {
    for path in [
      "Library/Saved Application State/a.savedState", "Library/HTTPStorages/com.app",
      "Library/Application Support/Microsoft/Teams/tmp/Teams_osx.pkg", ".lesshst",
      "Library/Application Support/Google/Chrome/Default/Bookmarks",
    ] {
      for group in ["User essentials", "App caches", "Browsers", "Apps & utilities", ""] {
        XCTAssertFalse(file(path, group).bucket.recommended, path)
      }
    }
    XCTAssertEqual(Bucket.allCases.filter(\.recommended), [.apps, .browsers, .logs])
  }

  func testMergedScanCountsOnce() {
    let basics = Scan(files: [
      file("Library/Caches/App/a.tmp", "", .cache), file("Library/Logs/b.log", "", .log),
      file("Downloads/c.dmg", "", .installer),
    ])
    let deep = Scan(
      files: [
        file("Library/Caches/App", "User essentials", folder: true),
        file("Library/Logs/b.log", "User essentials"),
      ], skipped: 3)
    let all = basics.adding(deep)
    XCTAssertEqual(all.files.count, 3)
    XCTAssertEqual(all.total, 30)
    XCTAssertEqual(all.skipped, 3)
    XCTAssertEqual(Scan.groups(all.files).reduce(0) { $0 + $1.files.count }, 3)
  }

  func testProgressCountsOnlyItems() {
    let text = "# Mole Cleanup Preview\n=== App caches ===\n/a  # 1KB\n/b  # 2KB\n/unfinished"
    XCTAssertEqual(MoleList.found(text), 2)
  }

  @MainActor func testScanStartsUnselected() {
    let results = Results()
    results.selection = [URL(fileURLWithPath: "/old")]
    results.show(Scan(files: [file("Library/Caches/pip", "User essentials")]))
    XCTAssertTrue(results.selection.isEmpty)
    XCTAssertTrue(results.selected.isEmpty)
  }

  // Removing copies must not leave a lone file listed as a duplicate.
  @MainActor func testLoneCopyLeavesTheList() {
    let model = Model()
    let saved = UserDefaults.standard.data(forKey: "activity2")
    defer { UserDefaults.standard.set(saved, forKey: "activity2") }
    let copies = ["a", "b"].map { file("Pictures/" + $0, "1", .duplicate) }
    model.find.show(Scan(files: copies))
    model.finish(.init(moved: [copies[1]]), model.find)
    XCTAssertEqual(model.find.scan?.files.count, 0)
    XCTAssertEqual(model.find.finished?.bytes, 10)
  }

  // The pushed list must be gone before the page below it changes, and come back on failure.
  @MainActor func testListClosesForWorkAndReturnsOnFailure() async throws {
    let model = Model()
    model.page = .find
    let copies = ["a", "b"].map { file("Pictures/missing-" + $0, "1", .duplicate) }
    model.find.show(Scan(files: copies))
    model.path = [.found]
    model.find.selection = [copies[1].id]
    model.submit([copies[1]], from: model.find)
    XCTAssertTrue(model.path.isEmpty)
    while model.busy { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertEqual(model.path, [.found])
    XCTAssertEqual(model.find.selection, [copies[1].id])
    XCTAssertNotNil(model.notice)
    model.page = .clean
    XCTAssertTrue(model.path.isEmpty)
  }
}

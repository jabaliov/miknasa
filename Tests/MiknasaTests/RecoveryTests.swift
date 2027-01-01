import XCTest

@testable import Miknasa

final class RecoveryTests: XCTestCase {
  @MainActor func testPartialMoveKeepsTheRest() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    let logs = root.appendingPathComponent("Library/Logs")
    try fm.createDirectory(at: logs, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    for name in ["a.log", "b.log", "c.log", "d.log"] {
      let url = logs.appendingPathComponent(name)
      try Data("sample".utf8).write(to: url)
      try fm.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: url.path)
    }
    let policy = FilePolicy(home: root, excluded: [])
    let scan = try policy.scan()
    let plan = scan.files.filter { $0.url.lastPathComponent != "d.log" }
      .sorted { $0.url.path < $1.url.path }
    let outcome = try policy.apply(plan) { url in
      if url.lastPathComponent == "a.log" { throw CocoaError(.fileWriteNoPermission) }
      // c.log changes while b.log is being moved.
      if url.lastPathComponent == "b.log" {
        try Data("newer".utf8).write(to: logs.appendingPathComponent("c.log"))
      }
    }
    XCTAssertEqual(outcome.moved.map(\.url.lastPathComponent), ["b.log"])
    XCTAssertEqual(outcome.failed.map(\.file.url.lastPathComponent), ["a.log", "c.log"])
    XCTAssertEqual(outcome.failed.map(\.reason), [.permission, .changed])

    let model = Model()
    let saved = UserDefaults.standard.data(forKey: "activity2")
    defer { UserDefaults.standard.set(saved, forKey: "activity2") }
    model.clean.scan = scan
    model.finish(outcome, model.clean)
    XCTAssertEqual(
      Set(model.clean.scan?.files.map(\.url.lastPathComponent) ?? []), ["a.log", "c.log", "d.log"])
    XCTAssertEqual(model.clean.selection, Set(outcome.failed.map(\.file.id)))
    XCTAssertEqual(model.clean.finished?.count, 1)
    XCTAssertEqual(model.clean.finished?.failed.count, 2)
    XCTAssertTrue(model.clean.finished?.failed.first?.contains("a.log") == true)
    XCTAssertNotNil(model.history.first?.bytes)
  }

  // The parent ignores the polite signal and its child sits in the background.
  func testQuittingStopsHelpers() async throws {
    let work = Task.detached {
      try Runner.run(URL(fileURLWithPath: "/bin/sleep"), ["30"])
    }
    let start = Date()
    try await Task.sleep(for: .milliseconds(500))
    Runner.stopAll()
    do {
      _ = try await work.value
      XCTFail("The helper kept running")
    } catch Failure.command {}
    XCTAssertLessThan(Date().timeIntervalSince(start), 5)
  }
  func testStopEndsChildren() async throws {
    let fm = FileManager.default
    let marker = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: marker) }
    let script = "trap '' TERM; /bin/sleep 300 & echo $! > \"$1\"; echo $$ >> \"$1\"; wait; wait"
    let task = Task.detached {
      try Runner.run(URL(fileURLWithPath: "/bin/bash"), ["-c", script, "test", marker.path])
    }
    var pids: [pid_t] = []
    for _ in 0..<100 where pids.count < 2 {
      try await Task.sleep(for: .milliseconds(50))
      pids = ((try? String(contentsOf: marker, encoding: .utf8)) ?? "").split(separator: "\n")
        .compactMap { pid_t($0) }
    }
    XCTAssertEqual(pids.count, 2)
    task.cancel()
    do {
      _ = try await task.value
      XCTFail()
    } catch is CancellationError {}
    try await Task.sleep(for: .milliseconds(200))
    for pid in pids { XCTAssertEqual(kill(pid, 0), -1, "Process \(pid) survived") }
  }

  func testTimeoutKinds() {
    XCTAssertThrowsError(
      try Runner.run(URL(fileURLWithPath: "/bin/sleep"), ["30"], seconds: 0.2)
    ) {
      guard case Failure.timeout(folder: false) = $0 else { return XCTFail() }
    }
    XCTAssertGreaterThan(Tool.clean.limit, 180)
    XCTAssertEqual(Tool.analyze.limit, 180)
  }

  func testLanguageChoice() {
    XCTAssertTrue(AppLanguage.wantsArabic("ar"))
    XCTAssertFalse(AppLanguage.wantsArabic("en"))
    for choice in ["ar", "system"] {
      let values = AppLanguage.launchDefaults(choice, arabic: true)
      XCTAssertEqual(values["NSForceRightToLeftWritingDirection"] as? Bool, true)
      XCTAssertEqual(values["AppleTextDirection"] as? Bool, true)
      XCTAssertEqual(values["AppleLanguages"] as? [String], choice == "ar" ? ["ar"] : nil)
    }
  }
}

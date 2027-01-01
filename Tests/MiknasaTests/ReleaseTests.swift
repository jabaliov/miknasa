import Foundation
import XCTest

@testable import Miknasa

final class ReleaseTests: XCTestCase {
  func testScopeAndLimit() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let policy = FilePolicy(home: home, excluded: [])
    for (kind, root) in policy.roots {
      try fm.createDirectory(at: root, withIntermediateDirectories: true)
      for name in ["b", "a"] {
        let url = root.appendingPathComponent(
          name + (kind == .installer ? ".dmg" : kind == .log ? ".log" : ".tmp"))
        try Data("test".utf8).write(to: url)
        try fm.setAttributes(
          [.modificationDate: Date(timeIntervalSince1970: 1_500_000_000)], ofItemAtPath: url.path)
      }
    }
    let scan = try policy.scan(only: [.log], limit: 1)
    XCTAssertEqual(scan.issues.first?.reason, .limit)
    let logs = try policy.scan(only: [.log])
    XCTAssertEqual(logs.total, 8)
    var filter = ReviewFilter(query: "none", byName: true)
    let selected = Set(logs.files.map(\.url))
    XCTAssertTrue(filter.visible(logs.files, selected).isEmpty)
    filter.selectedOnly = true
    XCTAssertEqual(
      filter.visible(logs.files, selected).map { $0.url.lastPathComponent }, ["a.log", "b.log"])
  }
  func testReports() throws {
    let output =
      #"{"sessions":[{"command":"clean","started_at":"2026","items":2,"actions":{"trashed":2}}],"deletions":[{"path":"/private/not-for-display","mode":"trash"}]}"#
    guard case .history(let history) = try Report.decode(.history, nil, output).content else {
      return XCTFail()
    }
    XCTAssertEqual(history.sessions[0].actions?["trashed"], 2)
    XCTAssertFalse(String(describing: history).contains("not-for-display"))
    XCTAssertThrowsError(try Report.decode(.analyze, nil, "{broken"))
    guard
      case .health(let snapshot) = try Report.decode(
        .status, nil, #"{"cpu":{"usage":26.335806},"health_score":90}"#
      ).content
    else { return XCTFail() }
    XCTAssertEqual(snapshot.healthScore, 90)
    guard
      case .text(let body, let truncated) = try Report.decode(
        .clean, nil, String(repeating: "A", count: 150012)
      ).content
    else { return XCTFail() }
    XCTAssertTrue(truncated)
    XCTAssertEqual(body.count, 150000)
  }
  func testInteractiveBoundaries() throws {
    for item in MoleAction.allCases where item != .external {
      XCTAssertTrue(
        Set(try item.arguments()).isDisjoint(with: ["--yes", "--permanent", "--force"]))
    }
    XCTAssertEqual(try MoleAction.paths.arguments(), ["purge", "--paths"])
    XCTAssertThrowsError(try MoleAction.external.arguments(volume: URL(fileURLWithPath: "/")))
    XCTAssertThrowsError(try MoleAction.quoted("bad\npath"))
    XCTAssertEqual(try MoleAction.quoted("test's"), "'test'\\''s'")
  }
  @MainActor func testLocales() {
    let model = Model()
    model.ar = true
    XCTAssertFalse(model.bytes(0).contains("Zero"))
    XCTAssertEqual(model.event("scan"), "فحص")
    XCTAssertFalse(model.oldEvent("1 Jan · Scan · 846").contains("Scan"))
    XCTAssertEqual(
      [1, 2, 5, 11, 100].map(model.items),
      ["عنصر واحد", "عنصران", "٥ عناصر", "١١ عنصرًا", "١٠٠ عنصر"])
    model.ar = false
    XCTAssertEqual(model.items(1), "1 item")
    XCTAssertEqual(model.bytes(0), "0 bytes")
  }
  func testCancelBeforeExecution() async throws {
    let task = Task {
      try? await Task.sleep(for: .seconds(1))
      return try Runner.run(URL(fileURLWithPath: "/usr/bin/true"), [])
    }
    task.cancel()
    do {
      _ = try await task.value
      XCTFail()
    } catch is CancellationError {}
  }
}

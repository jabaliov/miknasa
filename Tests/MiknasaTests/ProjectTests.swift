import XCTest

@testable import Miknasa

final class ProjectTests: XCTestCase {
  var home: URL!
  override func setUpWithError() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    home = URL(fileURLWithPath: try XCTUnwrap(FilePolicy.canonical(folder.path)))
  }
  override func tearDown() { try? FileManager.default.removeItem(at: home) }

  func make(_ path: String) throws {
    let url = home.appendingPathComponent(path)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("same".utf8).write(to: url)
  }
  // Each inner list is one set of identical files.
  func search(
    _ scope: String, _ sets: [[String]], kind: Candidate.Kind = .duplicate
  ) throws -> Scan {
    for path in sets.joined() { try make(path) }
    let found = sets.enumerated().flatMap { number, paths in
      paths.map {
        Suggestion(path: home.appendingPathComponent($0).path, group: String(number))
      }
    }
    return try FilePolicy(home: home, excluded: []).review(
      found, kind: kind, scope: scope.isEmpty ? home : home.appendingPathComponent(scope))
  }

  func testCopiesInsideProjectsAreLeftOut() throws {
    try make("Documents/مواقع/site/package.json")
    try make("Documents/App/App.xcodeproj/project.pbxproj")
    try make("Documents/App/Inner/Package.swift")
    let sets = [
      ["Documents/مواقع/site/public/a.png", "Documents/مواقع/site/dist/a.png"],
      ["Documents/App/one.txt", "Documents/App/Inner/one.txt"],
      // The only copy outside a project has nothing left to be compared with.
      ["Documents/logo.png", "Documents/App/logo.png"],
      ["Documents/b.pdf", "Documents/c/b.pdf", "Documents/App/b.pdf"],
    ]
    let scan = try search("Documents", sets)
    XCTAssertEqual(
      Set(scan.files.map(\.url.path)),
      Set(["Documents/b.pdf", "Documents/c/b.pdf"].map { home.appendingPathComponent($0).path }))
    // A project inside another one counts once.
    XCTAssertEqual(scan.projects, 2)
    XCTAssertEqual(try search("Documents", sets, kind: .similar).files.count, 2)
    // Other searches are not changed.
    let large = try search("Documents", sets, kind: .large)
    XCTAssertEqual(large.files.count, 9)
    XCTAssertEqual(large.projects, 0)
  }

  func testChoosingTheProjectSearchesIt() throws {
    try make("Documents/site/package.json")
    let scan = try search("Documents/site", [["Documents/site/a.png", "Documents/site/b/a.png"]])
    XCTAssertEqual(scan.files.count, 2)
    XCTAssertEqual(scan.projects, 0)
  }

  func testWindowsProgramsAreLeftOut() throws {
    let scan = try search(
      "Documents",
      [["Documents/game/drive_c/a.dll", "Documents/game/drive_c/b/a.dll", "Documents/a.dll"]])
    XCTAssertTrue(scan.files.isEmpty)
    XCTAssertEqual(scan.projects, 1)
  }

  func testHomeInGitIsNotOneProject() throws {
    try make(".git/HEAD")
    try make("package.json")
    try make("Documents/.git/HEAD")
    let scan = try search("", [["Documents/a.pdf", "Downloads/a.pdf"]])
    XCTAssertEqual(scan.files.count, 2)
    XCTAssertEqual(scan.projects, 0)
  }
}

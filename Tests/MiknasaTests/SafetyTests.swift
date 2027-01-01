import XCTest

@testable import Miknasa

final class SafetyTests: XCTestCase {
  func testPlan() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    try fm.createDirectory(
      at: root.appendingPathComponent("Downloads"), withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let a = root.appendingPathComponent("Downloads/مشروع 🧹.dmg")
    try Data("test".utf8).write(to: a)
    let policy = FilePolicy(home: root, excluded: [])
    XCTAssertTrue(try policy.scan().files.isEmpty)
    try fm.setAttributes(
      [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: a.path)
    let link = root.appendingPathComponent("Downloads/link.pkg")
    try fm.createSymbolicLink(at: link, withDestinationURL: a)
    let plan = try policy.scan().files
    XCTAssertEqual(plan.count, 1)
    XCTAssertTrue(try FilePolicy(home: root, excluded: [a]).scan().files.isEmpty)
    XCTAssertEqual(
      try policy.apply(plan) {
        XCTAssertEqual($0.standardizedFileURL.path, a.standardizedFileURL.path)
      }.moved.count, 1)
    try Data("modified".utf8).write(to: a)
    XCTAssertThrowsError(try policy.apply(plan) { _ in XCTFail() }) {
      guard case Failure.changed(let names) = $0 else { return XCTFail() }
      XCTAssertEqual(names, [a.lastPathComponent])
    }
  }
}

final class BootstrapTests: XCTestCase {
  func testRejectCorruption() throws {
    XCTAssertThrowsError(
      try Installer.check(URL(fileURLWithPath: #filePath), Engine.cz.pinned.assets[0].sha))
  }
  @MainActor func testLocalPackages() async throws {
    guard let fixtures = ProcessInfo.processInfo.environment["MIKNASA_FIXTURES"] else {
      throw XCTSkip("Provide pinned offline assets")
    }
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    for engine in [Engine.mole, .cz, .mole] {
      try await Installer(root: root).install(engine, fixture: URL(fileURLWithPath: fixtures))
      let exe = root.appendingPathComponent(engine.rawValue + "/" + engine.binary)
      XCTAssertTrue(try Runner.run(exe, ["--version"]).contains(engine.pinned.version))
      try Receipt.validate(exe.deletingLastPathComponent())
      if engine == .mole {
        XCTAssertTrue(try Runner.run(exe, ["analyze", "--json", root.path]).contains("entries"))
      }
    }
    // Installing again kept the first Mole copy, and going back swaps the two.
    let installer = Installer(root: root)
    let current = root.appendingPathComponent("mole/marker")
    XCTAssertThrowsError(try installer.goBack(.cz))
    try Receipt.validate(installer.previous(.mole))
    let before =
      try FileManager.default.attributesOfItem(
        atPath: root.appendingPathComponent("mole").path)[.systemFileNumber] as? Int
    try installer.goBack(.mole)
    let after =
      try FileManager.default.attributesOfItem(
        atPath: installer.previous(.mole).path)[.systemFileNumber] as? Int
    XCTAssertEqual(before, after)
    // A damaged copy is replaced and never kept as the previous version.
    try Data("damage".utf8).write(to: current)
    try await installer.install(.mole, fixture: URL(fileURLWithPath: fixtures))
    XCTAssertFalse(FileManager.default.fileExists(atPath: current.path))
    try Receipt.validate(installer.previous(.mole))
    // A release whose download does not match leaves the working copy alone.
    let wrong = Release.make(.mole, "1.79.0", sums: Engine.mole.pinned.assets.map(\.sha).reversed())
    do {
      try await installer.install(
        .mole, release: wrong, fixture: URL(fileURLWithPath: fixtures))
      XCTFail()
    } catch Failure.verification {}
    try Receipt.validate(root.appendingPathComponent("mole"))
  }
}
final class CommandTests: XCTestCase {
  func testPreviewBoundaries() throws {
    for tool in [Tool.clean, .purge, .slim, .optimize, .installer, .uninstall] {
      let args = try tool.arguments(URL(fileURLWithPath: "/Applications/Example App.app"))
      XCTAssertTrue(args.contains("--dry-run"))
      XCTAssertFalse(args.contains("--yes"))
    }
    for tool in Tool.allCases where tool.folder { XCTAssertThrowsError(try tool.arguments(nil)) }
    XCTAssertThrowsError(try Tool.uninstall.arguments(URL(fileURLWithPath: "/")))
  }
}
final class IntegrationTests: XCTestCase {
  @MainActor func testOnlineInstall() async throws {
    guard ProcessInfo.processInfo.environment["MIKNASA_NETWORK_TEST"] == "1" else {
      throw XCTSkip("Opt in to pinned downloads")
    }
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    for engine in Engine.allCases {
      let latest = try await EngineUpdates.latest(engine)
      if let latest { XCTAssertTrue(engine.accepts(latest.version)) }
      try await Installer(root: root).install(engine, release: latest)
      let folder = root.appendingPathComponent(engine.rawValue)
      try Receipt.validate(folder)
      if engine == .cz {
        let samples = root.appendingPathComponent("samples")
        try FileManager.default.createDirectory(at: samples, withIntermediateDirectories: false)
        for name in ["one", "two"] + (0..<300).map(String.init) {
          try Data(repeating: 42, count: 20000).write(to: samples.appendingPathComponent(name))
        }
        // The real tool still writes its progress the way it is read here.
        var seen: [Pace] = []
        _ = try Runner.run(
          folder.appendingPathComponent(engine.binary),
          ["dup", "-d", samples.path, "-T", "1", "-N", "-M", "-W", "-H"],
          watch: { if let pace = Pace.czkawka($0) { seen.append(pace) } })
        XCTAssertFalse(seen.isEmpty)
        XCTAssertTrue(seen.allSatisfy { $0.done <= $0.total ?? .max })
        let output = try Runner.run(
          folder.appendingPathComponent(engine.binary), Tool.dup.arguments(samples), codes: [0, 11])
        XCTAssertTrue(output.contains("one") && output.contains("two"))
      }
      try Data("changed".utf8).write(to: folder.appendingPathComponent("test"))
      XCTAssertThrowsError(try Receipt.validate(folder))
    }
  }
}

final class LocalReviewTests: XCTestCase {
  func testOnlyReviewedFilesMove() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    let logs = root.appendingPathComponent("Library/Logs")
    try fm.createDirectory(at: logs, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    for name in ["a.log", "b.log", "c.txt", "d.log"] {
      let path = logs.appendingPathComponent(name)
      try Data("sample".utf8).write(to: path)
      try fm.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: path.path)
    }
    try fm.linkItem(
      at: logs.appendingPathComponent("d.log"), to: logs.appendingPathComponent("copy.log"))
    let policy = FilePolicy(home: root, excluded: [])
    let scan = try policy.scan()
    XCTAssertEqual(Set(scan.files.map { $0.url.lastPathComponent }), Set(["a.log", "b.log"]))
    let chosen = try XCTUnwrap(scan.files.first { $0.url.lastPathComponent == "a.log" })
    XCTAssertThrowsError(try policy.apply([chosen, chosen]) { _ in XCTFail() })
    XCTAssertEqual(
      try policy.apply([chosen]) {
        try fm.moveItem(at: $0, to: root.appendingPathComponent("moved"))
      }.moved.count, 1)
    XCTAssertEqual(try policy.scan().files.map { $0.url.lastPathComponent }, ["b.log"])
  }
  func testLocalMole() throws {
    guard ProcessInfo.processInfo.environment["MIKNASA_LOCAL_TEST"] == "1" else {
      throw XCTSkip("Requires local Mole")
    }
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    try Data("sample".utf8).write(to: root.appendingPathComponent("fixture.txt"))
    guard case .disk(let disk) = try Tool.analyze.fetch(root).content else { return XCTFail() }
    XCTAssertEqual(disk.entries.first?.name, "fixture.txt")
  }
}

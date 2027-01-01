import XCTest

@testable import Miknasa

/// A disposable home folder whose path is exactly as stored on disk.
final class SampleHome {
  let url: URL
  init() throws {
    // Not the system temporary folder, which has two spellings: /var and /private/var.
    let base = URL.cachesDirectory.appendingPathComponent("MiknasaTests-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    url = URL(fileURLWithPath: FilePolicy.canonical(base.path)!)
  }
  deinit { try? FileManager.default.removeItem(at: url) }
  @discardableResult func add(_ path: String, _ text: String = "sample") throws -> String {
    let file = url.appendingPathComponent(path)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
    return file.path
  }
  func path(_ name: String) -> String { url.path + "/" + name }
  var policy: FilePolicy { FilePolicy(home: url, excluded: []) }
}

final class EngineListTests: XCTestCase {
  func testMoleList() throws {
    let text = """
      # Mole Cleanup Preview - 2027
      #

      === User essentials ===
      /Users/a/Library/Caches/one  # 1.5MB
      /Users/a/Library/Logs/odd  # name.log  # 12KB, counted under /Users/a/Library/Logs

      === App caches ===
      /Users/a/Library/Caches/ملف  # size unknown

      # ====
      # Summary
      # ====
      """
    let list = try MoleList.parse(text)
    XCTAssertEqual(
      list,
      [
        Suggestion(path: "/Users/a/Library/Caches/one", group: "User essentials", bytes: 1_500_000),
        Suggestion(
          path: "/Users/a/Library/Logs/odd  # name.log", group: "User essentials", bytes: 12000),
        Suggestion(path: "/Users/a/Library/Caches/ملف", group: "App caches", bytes: 0),
      ])
    // An interrupted preview has no summary.
    XCTAssertThrowsError(
      try MoleList.parse(text.replacingOccurrences(of: "# Summary", with: "")))
    XCTAssertThrowsError(try MoleList.parse("something else"))
  }

  func testCzkawkaShapes() throws {
    let dup =
      #"{"10":[[{"path":"/a","size":10},{"path":"/b","size":10}]],"90":[[{"path":"/c","size":90},{"path":"/d","size":90}]]}"#
    let pairs = try CzkawkaList.parse(Data(dup.utf8))
    XCTAssertEqual(pairs.map(\.path), ["/c", "/d", "/a", "/b"])
    XCTAssertEqual(pairs.map(\.group), ["1", "1", "2", "2"])
    XCTAssertEqual(
      try CzkawkaList.parse(Data(#"[[{"path":"/a","size":1},{"path":"/b","size":2}]]"#.utf8)).count,
      2)
    XCTAssertEqual(
      try CzkawkaList.parse(Data(#"[{"path":"/a","size":7}]"#.utf8)),
      [Suggestion(path: "/a", group: "", bytes: 7)])
    XCTAssertEqual(
      try CzkawkaList.parse(Data(#"["/empty"]"#.utf8)), [Suggestion(path: "/empty", group: "")])
    XCTAssertTrue(try CzkawkaList.parse(Data("[]".utf8)).isEmpty)
    XCTAssertThrowsError(try CzkawkaList.parse(Data(#"[{"name":"/a"}]"#.utf8)))
    XCTAssertThrowsError(try CzkawkaList.parse(Data("{".utf8)))
  }
}

final class EnginePolicyTests: XCTestCase {
  func testCleanupLocations() throws {
    let policy = FilePolicy(home: URL(fileURLWithPath: "/Users/a"), excluded: [])
    for path in [
      "Library/Caches/app", "Library/Logs/app/x.log", "Library/Application Support/App/Cache",
      "Library/Containers/id/Data/Library/Caches/x", ".npm/_cacache", ".local/share/NuGet/cache",
    ] { XCTAssertTrue(policy.allowsCleanup("/Users/a/" + path), path) }
    for path in [
      "Library/Caches", "Library/Application Support/App", "Library/Keychains/login.keychain-db",
      "Library/Mail/V10/x", "Library/Mobile Documents/x/y",
      "Library/Containers/id/Data/Documents/x",
      "Documents/project/__pycache__", "Desktop/a", ".ssh/id_ed25519", ".config/mole/list", ".npm",
      ".zshrc", ".Trash/a", "project/node_modules", ".local/share",
    ] { XCTAssertFalse(policy.allowsCleanup("/Users/a/" + path), path) }
    for path in ["/Applications/A.app/x", "/Users/b/Library/Caches/x", "/Users/ab/.npm/x", "/"] {
      XCTAssertFalse(policy.allowsCleanup(path), path)
    }
  }

  func testRefusedSuggestions() throws {
    let home = try SampleHome()
    let good = try home.add("Library/Caches/app/data.bin")
    let secret = try home.add("Documents/thesis.txt")
    let fm = FileManager.default
    try fm.createSymbolicLink(
      atPath: home.path("Library/Caches/link"), withDestinationPath: home.path("Documents"))
    try fm.createSymbolicLink(
      atPath: home.path("Library/Caches/file-link"), withDestinationPath: secret)
    let hard = home.path("Library/Caches/hard")
    try fm.linkItem(atPath: secret, toPath: hard)
    let bad = [
      secret, hard, home.path("Library/Caches/link/thesis.txt"), home.path("Library/Caches/link"),
      home.path("Library/Caches/file-link"), home.path("Library/Caches/../../Documents/thesis.txt"),
      home.path("Library/Caches/missing"), home.path("Library/Caches"), "relative/path",
    ]
    let suggestions = ([good] + bad).map { Suggestion(path: $0, group: "App caches") }
    let scan = try home.policy.review(suggestions, kind: .cleanup, scope: nil)
    XCTAssertEqual(scan.files.map(\.url.path), [good])
    XCTAssertEqual(scan.skipped, bad.count)

    let excluded = FilePolicy(
      home: home.url, excluded: [URL(fileURLWithPath: home.path("Library/Caches/app"))])
    // The same folder excluded through a link is still protected.
    try fm.createSymbolicLink(
      atPath: home.path("shortcut"), withDestinationPath: home.path("Library/Caches/app"))
    let linked = FilePolicy(
      home: home.url, excluded: [URL(fileURLWithPath: home.path("shortcut"))])
    XCTAssertTrue(linked.overlapsExclusion(good))
    // An exclusion also protects the folder that contains it.
    XCTAssertTrue(
      try excluded.review([Suggestion(path: good, group: "")], kind: .cleanup, scope: nil).files
        .isEmpty)
  }

  func testNestedItemsCountOnce() throws {
    let home = try SampleHome()
    let inner = try home.add("Library/Caches/app/data.bin")
    let scan = try home.policy.review(
      [
        Suggestion(path: inner, group: "a", bytes: 6),
        Suggestion(path: home.path("Library/Caches/app"), group: "a", bytes: 6),
      ], kind: .cleanup, scope: nil)
    XCTAssertEqual(scan.files.map(\.url.path), [home.path("Library/Caches/app")])
    XCTAssertTrue(scan.files[0].isFolder)
  }

  func testFolderReplacedAfterReview() throws {
    let home = try SampleHome()
    try home.add("Library/Caches/app/data.bin")
    let folder = home.path("Library/Caches/app")
    let scan = try home.policy.review(
      [Suggestion(path: folder, group: "a", bytes: 6)], kind: .cleanup, scope: nil)
    try FileManager.default.removeItem(atPath: folder)
    try home.add("Library/Caches/app/other.bin")
    XCTAssertThrowsError(try home.policy.apply(scan.files) { _ in XCTFail() })
  }

  func testOneCopyStays() throws {
    let home = try SampleHome()
    let paths = try ["Pictures/a.txt", "Pictures/b.txt", "Pictures/c.txt"].map {
      try home.add($0, "same")
    }
    let scan = try home.policy.review(
      paths.map { Suggestion(path: $0, group: "1") }, kind: .duplicate, scope: home.url)
    XCTAssertEqual(scan.files.count, 3)
    func lastCopy(_ work: @autoclosure () throws -> FilePolicy.Outcome) {
      XCTAssertThrowsError(try work()) {
        guard case Failure.lastCopy = $0 else { return XCTFail("\($0)") }
      }
    }
    lastCopy(try home.policy.apply(scan.files, listed: scan.files) { _ in XCTFail() })
    // Without the full list there is no proof that a copy stays.
    lastCopy(try home.policy.apply([scan.files[0]]) { _ in XCTFail() })
    var moved: [String] = []
    let plan = scan.files.filter { $0.url.lastPathComponent != "a.txt" }
    let outcome = try home.policy.apply(plan, listed: scan.files) { moved.append($0.path) }
    XCTAssertEqual(outcome.moved.count, 2)
    XCTAssertEqual(Set(moved), Set(paths.dropFirst()))
    // The kept copy disappears before confirmation.
    try FileManager.default.removeItem(atPath: paths[0])
    lastCopy(try home.policy.apply(plan, listed: scan.files) { _ in XCTFail() })
  }

  func testFalseDuplicateIsNotMoved() throws {
    let home = try SampleHome()
    let paths = [try home.add("Pictures/a.txt", "one"), try home.add("Pictures/b.txt", "two")]
    let scan = try home.policy.review(
      paths.map { Suggestion(path: $0, group: "1") }, kind: .duplicate, scope: home.url)
    let outcome = try home.policy.apply([scan.files[0]], listed: scan.files) { _ in XCTFail() }
    XCTAssertEqual(outcome.failed.map(\.reason), [.changed])
  }

  func testFindersStayInsideTheFolder() throws {
    let home = try SampleHome()
    let names = [
      "Pictures/ok.txt", "Desktop/out.txt", "Pictures/Lib.photoslibrary/x.jpg",
      "Pictures/.git/x", "Pictures/node_modules/x.js",
    ]
    let found = try names.map { Suggestion(path: try home.add($0), group: "") }
    let scope = URL(fileURLWithPath: home.path("Pictures"))
    let scan = try home.policy.review(found, kind: .large, scope: scope)
    XCTAssertEqual(scan.files.map(\.url.lastPathComponent), ["ok.txt"])
    try FileManager.default.createDirectory(
      atPath: home.path("Pictures/empty/inner"), withIntermediateDirectories: true)
    let empty = [Suggestion(path: home.path("Pictures/empty"), group: "")]
    let folders = try home.policy.review(empty, kind: .emptyFolder, scope: scope)
    XCTAssertEqual(folders.files.count, 1)
    try home.add("Pictures/empty/inner/new.txt")
    XCTAssertThrowsError(try home.policy.apply(folders.files) { _ in XCTFail() })
  }

  @MainActor func testSelectExtraCopiesKeepsOldest() throws {
    let home = try SampleHome()
    let paths = try ["a", "b", "c"].map { try home.add("Pictures/\($0).txt", "same") }
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: paths[1])
    let model = Model()
    model.find.scan = try home.policy.review(
      paths.map { Suggestion(path: $0, group: "1") }, kind: .duplicate, scope: home.url)
    model.find.selectExtraCopies()
    XCTAssertEqual(Set(model.find.selection.map(\.path)), [paths[0], paths[2]])
  }
}

final class EngineUpdateTests: XCTestCase {
  let a = String(repeating: "a", count: 64)
  let b = String(repeating: "b", count: 64)
  func github(_ tag: String, _ asset: String, _ digest: String, beta: Bool = false) -> Data {
    Data(
      #"{"tag_name":"\#(tag)","draft":false,"prerelease":\#(beta),"assets":[{"name":"\#(asset)","digest":"\#(digest)"}]}"#
        .utf8)
  }
  func brew(_ version: String, url: String? = nil) -> Data {
    let url = url ?? "https://github.com/tw93/Mole/archive/refs/tags/V\(version).tar.gz"
    return Data(
      #"{"versions":{"stable":"\#(version)"},"urls":{"stable":{"url":"\#(url)","checksum":"\#(b)"}}}"#
        .utf8)
  }

  func testVersions() {
    XCTAssertLessThan(Version("1.9.0")!, Version("1.10.0")!)
    for text in ["1.2", "1.2.3.4", "1.2.x", "-1.2.3", "1..2", "v1.2.3", "1.2.9999999"] {
      XCTAssertNil(Version(text), text)
    }
    XCTAssertTrue(Engine.mole.accepts("1.78.0"))
    XCTAssertTrue(Engine.mole.accepts("1.79.2"))
    XCTAssertFalse(Engine.mole.accepts("1.77.9"))
    XCTAssertFalse(Engine.mole.accepts("2.0.0"))
    XCTAssertFalse(Engine.mole.accepts(nil))
  }

  func testMoleNeedsBothSources() throws {
    let asset = "binaries-darwin-arm64.tar.gz"
    let good = github("V1.79.0", asset, "sha256:" + a)
    let release = try XCTUnwrap(
      EngineUpdates.release(.mole, github: good, homebrew: brew("1.79.0")))
    XCTAssertEqual(release.version, "1.79.0")
    XCTAssertEqual(release.assets.map(\.sha), [b, a])
    XCTAssertNil(try EngineUpdates.release(.mole, github: good, homebrew: nil))
    XCTAssertNil(try EngineUpdates.release(.mole, github: good, homebrew: brew("1.78.0")))
    XCTAssertNil(
      try EngineUpdates.release(
        .mole, github: good, homebrew: brew("1.79.0", url: "https://example.com/x.tar.gz")))
  }

  func testRejectedReleases() throws {
    let name = "mac_czkawka_cli_arm64"
    func check(_ data: Data) throws -> Release? {
      try EngineUpdates.release(.cz, github: data, homebrew: nil)
    }
    XCTAssertEqual(
      try check(github("12.1.0", name, "sha256:" + a))?.assets[0].address,
      "https://github.com/qarmin/czkawka/releases/download/12.1.0/mac_czkawka_cli_arm64")
    XCTAssertNil(try check(github("12.1.0", name, "sha256:" + a, beta: true)))
    XCTAssertNil(try check(github("13.0.0", name, "sha256:" + a)))
    XCTAssertNil(try check(github("12.1.0", name, "md5:abc")))
    XCTAssertNil(try check(github("12.1.0", "other", "sha256:" + a)))
    XCTAssertNil(try check(github("12.1.0/../x", name, "sha256:" + a)))
    XCTAssertThrowsError(try check(Data("<html>".utf8)))
  }

  func testLockBlocksReplacement() async throws {
    let home = try SampleHome()
    let root = home.url
    let started = DispatchSemaphore(value: 0)
    let reader = Task.detached {
      try EngineLock.shared(root) {
        started.signal()
        Thread.sleep(forTimeInterval: 1)
      }
    }
    await withCheckedContinuation { done in
      DispatchQueue.global().async {
        started.wait()
        done.resume()
      }
    }
    try EngineLock.shared(root) {}
    let begin = Date()
    try EngineLock.exclusive(root) {}
    XCTAssertGreaterThan(Date().timeIntervalSince(begin), 0.3)
    try await reader.value
  }
}

final class MCPTests: XCTestCase {
  private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var value: [String] = []
    func add(_ path: String) { lock.withLock { value.append(path) } }
    var all: [String] { lock.withLock { value } }
  }

  private func send(
    _ server: MCPServer, _ method: String, _ params: [String: Any] = [:]
  ) async throws -> [String: Any] {
    let line = try JSONSerialization.data(withJSONObject: [
      "jsonrpc": "2.0", "id": 7, "method": method, "params": params,
    ])
    let reply = await server.handle(line)
    let data = try XCTUnwrap(reply)
    XCTAssertFalse(data.contains(10), "Replies must stay on one line")
    return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
  }
  private func call(
    _ server: MCPServer, _ name: String, _ arguments: [String: Any] = [:]
  ) async throws -> (error: Bool, value: [String: Any]) {
    let reply = try await send(server, "tools/call", ["name": name, "arguments": arguments])
    let result = try XCTUnwrap(reply["result"] as? [String: Any])
    return (
      result["isError"] as? Bool == true, result["structuredContent"] as? [String: Any] ?? [:]
    )
  }

  func testProtocol() async throws {
    let server = MCPServer(policy: try SampleHome().policy)
    for (asked, given) in [("2025-06-18", "2025-06-18"), ("1999-01-01", "2025-11-25")] {
      let reply = try await send(server, "initialize", ["protocolVersion": asked])
      XCTAssertEqual((reply["result"] as? [String: Any])?["protocolVersion"] as? String, given)
      XCTAssertEqual(reply["id"] as? Int, 7)
    }
    let silent = await server.handle(
      Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8))
    XCTAssertNil(silent)
    for (method, code) in [("nope", -32601), ("tools/call", -32602)] {
      let reply = try await send(server, method, ["name": "nope"])
      XCTAssertEqual((reply["error"] as? [String: Any])?["code"] as? Int, code)
    }
    let broken = await server.handle(Data("{".utf8))
    XCTAssertTrue(String(decoding: broken ?? Data(), as: UTF8.self).contains("-32700"))
    let list = try await send(server, "tools/list")
    let tools = try XCTUnwrap((list["result"] as? [String: Any])?["tools"] as? [[String: Any]])
    XCTAssertEqual(tools.count, 10)
    for tool in tools { XCTAssertNotNil(tool["inputSchema"]) }
  }

  func testTrashNeedsPermissionAndConfirmation() async throws {
    let home = try SampleHome()
    let log = try home.add("Library/Logs/old.log")
    try home.add("Downloads/note.txt")
    try FileManager.default.createDirectory(
      atPath: home.path("Library/Caches"), withIntermediateDirectories: true)
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSince1970: 1_500_000_000)], ofItemAtPath: log)
    let moved = Box()
    let saved = UserDefaults.standard.data(forKey: "activity2")
    defer { UserDefaults.standard.set(saved, forKey: "activity2") }
    for allowed in [false, true] {
      let server = MCPServer(
        policy: home.policy, mayTrash: { allowed },
        trash: {
          moved.add($0.path)
          return nil
        })
      let scan = try await call(server, "quick_scan").value
      XCTAssertEqual(scan["state"] as? String, "done")
      XCTAssertEqual(scan["count"] as? Int, 1)
      let path = try XCTUnwrap((scan["items"] as? [[String: Any]])?.first?["path"] as? String)
      var arguments: [String: Any] = ["scan_id": "scan-1", "paths": [path]]
      let preview = try await call(server, "move_to_trash", arguments)
      XCTAssertEqual(preview.value["state"] as? String, "preview")
      XCTAssertEqual(moved.all, [])
      // A path outside the scan refuses the whole request.
      let outside = try await call(
        server, "move_to_trash",
        ["scan_id": "scan-1", "paths": [path, home.path("Downloads/note.txt")], "confirm": true])
      XCTAssertTrue(outside.error)
      arguments["confirm"] = true
      let result = try await call(server, "move_to_trash", arguments)
      XCTAssertEqual(result.error, !allowed)
      XCTAssertEqual(moved.all.count, allowed ? 1 : 0)
      if allowed {
        let again = try await call(server, "move_to_trash", arguments)
        XCTAssertTrue(again.error)
      }
    }
    XCTAssertEqual(moved.all.count, 1)
  }

  func testFolderLimits() async throws {
    let home = try SampleHome()
    let server = MCPServer(policy: home.policy)
    for arguments in [
      ["folder": "relative", "type": "large"], ["folder": "/System", "type": "large"],
      ["type": "large"], ["folder": home.url.path, "type": "other"],
    ] {
      let reply = try await call(server, "find_files", arguments)
      XCTAssertTrue(reply.error)
    }
    let unknown = try await call(server, "get_results", ["scan_id": "scan-9"])
    XCTAssertTrue(unknown.error)
  }
}

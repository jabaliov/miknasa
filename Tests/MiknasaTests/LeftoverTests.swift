import XCTest

@testable import Miknasa

final class LeftoverTests: XCTestCase {
  let casks = [
    "oldpaint studio.app": ["~/Library/Preferences/com.oldpaint.studio.plist"],
    "big editor.app": ["~/Library/Caches/com.bigmaker.editor"],
    "logitech options+.app": ["~/Library/Preferences/com.logi.optionsplus.plist"],
  ]
  func app(_ home: SampleHome, _ path: String, _ id: String) throws {
    let info = try home.add("Applications/" + path + ".app/Contents/Info.plist")
    XCTAssertTrue(
      NSDictionary(dictionary: ["CFBundleIdentifier": id]).write(toFile: info, atomically: true))
  }
  func start(_ home: SampleHome, _ path: String, _ program: String) throws {
    let file = try home.add(path)
    XCTAssertTrue(
      NSDictionary(dictionary: ["Label": "x", "Program": program]).write(
        toFile: file, atomically: true))
  }
  func find(_ home: SampleHome) throws -> [Leftovers] {
    let here = try XCTUnwrap(Present.read(home.policy))
    return try Leftovers.find(home.policy, here, casks: casks)
  }
  func names(_ left: Leftovers?) -> Set<String> {
    Set(left?.files.map(\.url.lastPathComponent) ?? [])
  }

  func testGroupsEverythingOfOneMaker() throws {
    let home = try SampleHome()
    try app(home, "Sample Notes", "com.example.notes")
    try home.add("Library/Preferences/com.oldpaint.studio.plist")
    try home.add("Library/Caches/com.oldpaint.helper/a")
    try home.add("Library/Application Support/OldPaint/signature")
    try home.add("Library/Application Support/Oldpainters/a")
    try home.add("Library/Caches/com.example.notes/a")
    try home.add("All/Application Support/OldPaint/engine")
    try home.add("All/Fonts/OldPaint/font")
    try home.add("Shared/OldPaint Extras/a")
    let all = try find(home)
    XCTAssertEqual(all.count, 1)
    let left = try XCTUnwrap(all.first)
    XCTAssertTrue(left.known)
    XCTAssertEqual(
      left.files.map(\.url.path).map { $0.replacingOccurrences(of: home.url.path + "/", with: "") }
        .sorted(),
      [
        "All/Application Support/OldPaint", "Library/Application Support/OldPaint",
        "Library/Caches/com.oldpaint.helper", "Library/Preferences/com.oldpaint.studio.plist",
        "Shared/OldPaint Extras",
      ])
    let parts = Dictionary(
      uniqueKeysWithValues: left.files.map {
        ($0.url.path.dropFirst(home.url.path.count), $0.group)
      })
    XCTAssertEqual(parts["/Library/Application Support/OldPaint"], "data")
    XCTAssertEqual(parts["/All/Application Support/OldPaint"], "sure")
    XCTAssertEqual(parts["/Shared/OldPaint Extras"], "check")
  }
  func testOnlyANameIsNeverConfirmed() throws {
    let home = try SampleHome()
    try home.add("Library/Caches/com.unknown.thing/a")
    let all = try find(home)
    XCTAssertEqual(all.map(\.known), [false])
    XCTAssertEqual(Set(all.flatMap(\.files).map(\.group)), ["check"])
  }
  func testAnotherAppOfTheMakerKeepsSharedFiles() throws {
    let home = try SampleHome()
    try app(home, "Big Viewer", "com.bigmaker.viewer")
    try home.add("Library/Caches/com.bigmaker.editor/a")
    try home.add("Library/Caches/com.bigmaker.shared/a")
    try home.add("Library/Application Support/BigMaker/a")
    try home.add("All/Application Support/BigMaker/a")
    let all = try find(home)
    XCTAssertEqual(all.map(\.app.name), ["Big Editor"])
    XCTAssertEqual(names(all.first), ["com.bigmaker.editor"])
  }
  func testAnAppUnderAnotherNameIsNotGone() throws {
    let home = try SampleHome()
    try app(home, "logioptionsplus", "com.logi.optionsplus.main")
    try home.add("Library/Preferences/com.logi.optionsplus.plist")
    // The file's identifier and the app's do not match, but the app's name does.
    try app(home, "DB Browser", "net.sourceforge.sqlitebrowser")
    try home.add("Library/Preferences/com.sqlitebrowser.sqlitebrowser.plist")
    XCTAssertEqual(try find(home).count, 0)
  }
  func testPiecesKeepTheirOwnFiles() throws {
    let home = try SampleHome()
    try app(home, "Sample Games", "com.example.games")
    let inner = "Applications/Sample Games.app/Contents/Frameworks/Air.framework/Resources/"
    let info = try home.add(inner + "Info.plist")
    NSDictionary(dictionary: ["CFBundleIdentifier": "com.oldpaint.air"])
      .write(toFile: info, atomically: true)
    try home.add("Library/Caches/com.oldpaint.air/a")
    try home.add("Library/Caches/com.oldpaint.more/a")
    // Only names so far, and a piece of this maker is here.
    XCTAssertEqual(try find(home).count, 0)
    try home.add("Library/Preferences/com.oldpaint.studio.plist")
    XCTAssertFalse(names(try find(home).first).contains("com.oldpaint.air"))
  }
  func testSystemAndSharedPiecesAreNeverListed() throws {
    let home = try SampleHome()
    for id in [
      "com.apple.finder", "is.workflow.shortcuts", "org.cups.PrintingPrefs", "org.swift.swiftpm",
      "com.android.emulator", "io.sentry.cache", "com.segment.storage", "pl.Qarmin.Czkawka",
      "com.Breakpad.crash_report_sender", "group.com.apple.notes", "ABCDE12345.com.apple.x",
    ] {
      try home.add("Library/Caches/" + id + "/a")
      try home.add("All/Preferences/" + id + ".plist")
    }
    XCTAssertEqual(try find(home).flatMap(\.files).map(\.url.lastPathComponent), [])
  }
  func testAProgramInUseKeepsItsGroup() throws {
    let home = try SampleHome()
    let tool = try home.add("tools/run")
    try start(home, "Library/LaunchAgents/com.mytool.agent.plist", tool)
    try home.add("Library/Caches/com.mytool.data/a")
    try start(home, "Library/LaunchAgents/com.lost.agent.plist", "/Nowhere/lost")
    let all = try find(home)
    XCTAssertEqual(all.map(\.app.bundle), ["com.lost"])
    XCTAssertEqual(all.first?.known, true)
    XCTAssertEqual(all.first?.starts, 1)
  }
  func testFoldersWithNoApp() throws {
    let home = try SampleHome()
    try home.add("Applications/Empty Suite 20/Readme.txt")
    try app(home, "Full Suite/Suite", "com.example.suite")
    try home.add("Applications/Windows Tool/tool.exe")
    let all = try find(home)
    XCTAssertEqual(all.map(\.app.name), ["Empty Suite 20"])
    XCTAssertEqual(all.first?.known, false)
  }
  func testProtectionGoesToItsMaker() throws {
    let home = try SampleHome()
    try start(home, "All/LaunchDaemons/com.oldshield.vpn.plist", "/Nowhere/vpn")
    try home.add("Library/Preferences/com.quietvpn.client.plist")
    let all = try find(home)
    XCTAssertEqual(all.first { $0.app.bundle == "com.oldshield" }?.guarded, true)
    XCTAssertEqual(all.first { $0.app.bundle == "com.quietvpn" }?.guarded, false)
  }
  func testPlacesForAllUsersAreFew() throws {
    let home = try SampleHome()
    let policy = home.policy
    let gone = home.url.appendingPathComponent("Applications/Gone.app")
    for path in ["Application Support/Old", "LaunchDaemons/com.old.a.plist", "Logs/Old"] {
      XCTAssertTrue(policy.allowsShared(home.path("All/" + path), of: gone), path)
    }
    for path in [
      "Application Support", "Application Support/Old/inside", "Application Support/Apple",
      "Application Support/CrashReporter", "LaunchDaemons/com.apple.a.plist", "Fonts/Old",
      "Extensions/Old.kext", "Keychains/System.keychain", "Preferences/SystemConfiguration",
      "Application Support/.hidden",
    ] {
      XCTAssertFalse(policy.allowsShared(home.path("All/" + path), of: gone), path)
    }
    XCTAssertFalse(policy.allowsShared(home.path("All/Logs/Old"), of: nil))
    // While the app is here, files for all users stay.
    try app(home, "Gone", "com.old.gone")
    XCTAssertFalse(policy.allowsShared(home.path("All/Logs/Old"), of: gone))
  }
  func testNothingMovesWhenTheAppIsBack() throws {
    let home = try SampleHome()
    try home.add("Library/Preferences/com.oldpaint.studio.plist")
    let left = try XCTUnwrap(find(home).first)
    try app(home, "OldPaint Studio", "com.oldpaint.studio")
    XCTAssertThrowsError(try Model.stillLeft(left.app, left.files, home.policy))
  }
  func testEachFileMovesToTheTrash() throws {
    let home = try SampleHome()
    try home.add("Library/Preferences/com.oldpaint.studio.plist")
    try home.add("All/Logs/OldPaint/a")
    let left = try XCTUnwrap(find(home).first)
    let outcome = try home.policy.apply(left.files) {
      try FileManager.default.removeItem(at: $0)
    }
    XCTAssertEqual(outcome.moved.count, 2)
    XCTAssertEqual(try find(home).count, 0)
  }
}

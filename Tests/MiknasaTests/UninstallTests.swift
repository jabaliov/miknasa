import XCTest

@testable import Miknasa

final class UninstallTests: XCTestCase {
  let home = "/Users/sample"
  let app = "/Users/sample/Applications/Example Studio.app"
  let text = """
    ○ DRY RUN MODE, No app files or settings will be modified

    \u{1B}[2J\u{1B}[H◎ Matched 1 app(s):
    1. Example Studio       --  |  Last: Today


    Files to be removed:
    ◎ Example Studio · 618KB
      ◎ Shared leftovers kept because another copy of this app was found
      ✓ ~/Applications/Example Studio.app · 8KB
      ✓ ~/Library/Logs/Example Studio · 303KB
      ◎ Review only: /Library/LaunchDaemons/com.example.studio.plist · 4KB

    Personal data to remove:
      ✓ ~/Library/Preferences/com.example.studio.plist · 4KB

    Personal data kept:
      ⊙ ~/Library/Application Support/Example Studio


    Dry run complete; the list above is the plan and no apps were removed.

    """
  // By default everything exists, except a name that still ends in a size.
  func parse(_ text: String, exists: @escaping (String) -> Bool = { !$0.hasSuffix("B") }) throws
    -> MolePlan
  { try MolePlan.parse(text, app: app, home: home, exists: exists) }

  func testReadsThePlan() throws {
    let plan = try parse(text)
    XCTAssertEqual(
      plan.items,
      [
        .init(path: app, bytes: 8000, personal: false),
        .init(path: home + "/Library/Logs/Example Studio", bytes: 303_000, personal: false),
        .init(
          path: home + "/Library/Preferences/com.example.studio.plist", bytes: 4000, personal: true),
        .init(
          path: home + "/Library/Application Support/Example Studio", bytes: 0, personal: true),
      ])
    XCTAssertEqual(plan.system, 1)
    XCTAssertTrue(plan.held)
    XCTAssertFalse(plan.official)
  }

  // Anything new, missing or out of place stops the whole reading.
  func testStopsRatherThanGuess() {
    let changes: [(String, String)] = [
      ("Files to be removed:", "Files that will be removed:"),
      ("Dry run complete; the list above is the plan and no apps were removed.", ""),
      ("Personal data kept:", "Personal data we keep:"),
      ("  ✓ ~/Library/Logs", "  ✗ ~/Library/Logs"),
      ("  ✓ ~/Library/Logs", "  ✓~/Library/Logs"),
      ("  ◎ Shared leftovers kept", "  ◎ Something new"),
      ("✓ ~/Applications/Example Studio.app", "✓ ~/Applications/Other.app"),
      ("  ⊙ ~/Library", "  ✓ ~/Library"),
      ("◎ Example Studio · 618KB\n", "◎ Example Studio · 618KB\n◎ Second App · 1KB\n"),
      ("Personal data to remove:", "\n  folder\nPersonal data to remove:"),
    ]
    for (old, new) in changes {
      XCTAssertTrue(text.contains(old), old)
      XCTAssertThrowsError(try parse(text.replacingOccurrences(of: old, with: new)), new) {
        guard case Failure.unsupported = $0 else { return XCTFail("\($0)") }
      }
    }
    XCTAssertThrowsError(try parse(""))
    XCTAssertThrowsError(try parse(text + "\nOne more line"))
  }

  // A file whose name itself ends like a size could mean two files, so neither is offered.
  func testLeavesOutUnclearNames() throws {
    let both = try parse(text) { !$0.hasSuffix(" 8KB") }
    XCTAssertEqual(both.unclear, 2)
    XCTAssertFalse(both.items.contains { $0.path.contains("/Logs/") })
    let gone = try parse(text) { !$0.hasSuffix("B") && !$0.contains("/Logs/") }
    XCTAssertEqual(gone.unclear, 1)
  }

  func testOfficialUninstaller() throws {
    XCTAssertTrue(
      try parse("Example Guard requires the official Example uninstaller\n").official)
    // The same words inside a file name mean nothing.
    XCTAssertThrowsError(try parse("  ✓ ~/a requires the official b uninstaller"))
  }

  func sample(_ home: SampleHome) throws -> InstalledApp {
    try add(home, "Example Studio", "com.example.studio")
    return try XCTUnwrap(
      InstalledApp(
        home.url.appendingPathComponent(
          "Applications/Example Studio.app"), home.policy))
  }
  func add(_ home: SampleHome, _ name: String, _ id: String, _ version: String = "1") throws {
    try home.add(
      "Applications/\(name).app/Contents/Info.plist",
      """
      <?xml version="1.0" encoding="UTF-8"?>
      <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>\(id)</string><key>CFBundleShortVersionString</key><string>\(version)</string></dict></plist>
      """)
  }

  func testGroups() throws {
    let home = try SampleHome()
    let app = try sample(home)
    func part(
      _ path: String, personal: Bool = false, listed: [String] = [], others: [String] = []
    ) -> AppPart {
      .of(
        home.path(path), app, personal: personal, listed: listed, others: others,
        home: home.url.path)
    }
    XCTAssertEqual(part("Library/Caches/com.example.studio"), .sure)
    XCTAssertEqual(part("Library/Caches/com.example.studio", personal: true), .data)
    XCTAssertEqual(part("Library/Preferences/com.example.studio.plist", personal: true), .sure)
    XCTAssertEqual(part("Library/Application Support/com.example.studio"), .data)
    XCTAssertEqual(part("Library/Containers/com.example.studio"), .data)
    // A name alone is not proof.
    XCTAssertEqual(part("Library/Caches/Example Studio"), .check)
    XCTAssertEqual(part("Library/Caches/com.example.studio2"), .check)
    XCTAssertEqual(part("Library/Caches/com.example.studio.helper"), .check)
    XCTAssertEqual(part("Library/Group Containers/ABC.com.example.studio"), .check)
    // Homebrew's list confirms what Mole found.
    let listed = [
      "~/Library/Logs/Example Studio", "~/.example", "~/Library/Caches/com.example.studio*",
    ]
    XCTAssertEqual(part("Library/Logs/Example Studio", listed: listed), .sure)
    XCTAssertEqual(part(".example", listed: listed), .data)
    XCTAssertEqual(part("Library/Caches/com.example.studio.beta", listed: listed), .sure)
    // Unless another installed app goes by that name.
    XCTAssertEqual(
      part(
        "Library/Caches/com.example.studio.beta", listed: listed,
        others: ["com.example.studio", "com.example.studio.beta"]), .check)
    // A star covers one folder name, not everything below it.
    XCTAssertEqual(part("Library/Caches/com.example.studio/a/b", listed: listed), .check)
  }

  func testPlacesThatAreNeverOffered() throws {
    let home = try SampleHome()
    let policy = home.policy
    for path in [
      "Documents/Example Studio", "Library", "Library/Caches", "Library/Application Support",
      "Library/Keychains/com.example.studio", "Library/Preferences/ByHost",
      "Library/Preferences/com.apple.dock.plist", "Library/Application Support/AddressBook/a",
      "Library/Mobile Documents/com~example", "Library/Group Containers/group.com.apple.notes",
      ".ssh/example", ".config", ".local/share", ".Trash/a", ".zshrc", "Example Studio",
    ] {
      XCTAssertFalse(
        policy.allowsLeftover(home.path(path), folder: !path.hasSuffix("rc")), path)
    }
    for path in [
      "Library/Caches/com.example.studio", "Library/Application Support/Example Studio",
      "Library/Preferences/ByHost/com.example.studio.A.plist", ".example", ".config/example",
    ] {
      XCTAssertTrue(policy.allowsLeftover(home.path(path), folder: true), path)
    }
    XCTAssertFalse(policy.allowsLeftover("/Library/Caches/com.example.studio", folder: true))
    XCTAssertFalse(policy.allowsApp("/Applications/Example.app"))
    XCTAssertFalse(policy.allowsApp("/System/Applications/Mail.app"))
    XCTAssertFalse(policy.allowsApp(home.path("Applications/A.app/Contents/B.app")))
    XCTAssertTrue(policy.allowsApp(home.path("Applications/Maker/A.app")))
    // Only the real home folder reaches the real Applications folder.
    let real = FilePolicy(home: FileManager.default.homeDirectoryForCurrentUser, excluded: [])
    XCTAssertTrue(real.allowsApp("/Applications/Example.app"))
    XCTAssertFalse(real.allowsApp("/Applications"))
  }

  func testListOfApps() throws {
    let home = try SampleHome()
    _ = try sample(home)
    try add(home, "Maker/Tool", "com.maker.tool")
    try add(home, "Apple", "com.apple.example")
    try add(home, "Miknasa", "io.github.jabaliov.Miknasa")
    try add(home, "Broken", "not an identifier")
    try add(home, "Guard", "com.example.guard")
    try home.add(
      "Applications/Guard.app/Contents/Library/SystemExtensions/a.systemextension/Info.plist")
    try FileManager.default.createSymbolicLink(
      atPath: home.path("Applications/Link.app"),
      withDestinationPath: home.path("Applications/Example Studio.app"))
    let apps = InstalledApp.list(home.policy)
    XCTAssertEqual(Set(apps.map(\.name)), ["Example Studio", "Tool", "Guard"])
    XCTAssertEqual(apps.filter(\.special).map(\.name), ["Guard"])
    XCTAssertTrue(apps.allSatisfy { $0.bytes > 0 && !$0.shared })
  }

  // An iPad app has no Contents. Its one real app is inside Wrapper.
  func testAppsFromAppleAndForIPad() throws {
    let home = try SampleHome()
    _ = try sample(home)
    try add(home, "GarageBand", "com.apple.garageband10")
    try add(home, "Xcode", "com.apple.dt.Xcode")
    try add(home, "Safari", "com.apple.Safari")
    try add(home, "Tool", "com.apple.dt.Xcode.helper")
    try add(home, "Miknasa", "io.github.jabaliov.Miknasa")
    try add(home, "Maker/Deep/Inner", "com.maker.inner")
    try add(home, "Broken", "not an identifier")
    let fm = FileManager.default
    func wrap(_ name: String, _ apps: [String]) throws {
      for app in apps {
        try add(home, "Plain", "com.example.\(app.lowercased())", "3.2")
        try home.add("Applications/\(name).app/Wrapper/\(app).app/a")
        try fm.moveItem(
          atPath: home.path("Applications/Plain.app/Contents/Info.plist"),
          toPath: home.path("Applications/\(name).app/Wrapper/\(app).app/Info.plist"))
        try fm.removeItem(atPath: home.path("Applications/Plain.app"))
      }
    }
    try wrap("Drawing", ["Pad"])
    try wrap("Two", ["One", "Other"])
    try fm.createSymbolicLink(
      atPath: home.path("Applications/Link.app"),
      withDestinationPath: home.path("Applications/Example Studio.app"))
    try fm.createSymbolicLink(
      atPath: home.path("Applications/Again"), withDestinationPath: home.path("Applications/Maker"))
    let (apps, staying) = InstalledApp.survey(home.policy)
    XCTAssertEqual(
      Set(apps.map(\.name)), ["Example Studio", "GarageBand", "Xcode", "Drawing"])
    let pad = try XCTUnwrap(apps.first { $0.name == "Drawing" })
    XCTAssertEqual(pad.bundle, "com.example.pad")
    XCTAssertEqual(pad.version, "3.2")
    XCTAssertEqual(apps.filter(\.mobile), [pad])
    XCTAssertEqual(apps.filter(\.builds).map(\.name), ["Xcode"])
    // Everything else is there with its reason.
    XCTAssertEqual(
      Dictionary(uniqueKeysWithValues: staying.map { ($0.url.lastPathComponent, $0.reason) }),
      [
        "Safari.app": .apple, "Tool.app": .apple, "Miknasa.app": .itself, "Inner.app": .deep,
        "Broken.app": .unread, "Two.app": .unread, "Link.app": .link,
      ])
    let policy = FilePolicy(
      home: home.url, excluded: [home.url.appendingPathComponent("Applications/Xcode.app")])
    XCTAssertEqual(
      InstalledApp.survey(policy).staying.first { $0.name == "Xcode" }?.reason, .excluded)
    XCTAssertTrue(StayingApp.builtIn().count > 20)
    XCTAssertEqual(StayingApp.builtIn().filter { $0.url.path.hasSuffix("/Safari.app") }.count, 1)
    XCTAssertTrue(StayingApp.builtIn().allSatisfy { $0.reason == .system })
  }

  // A file named after Apple goes only with the app it is named after.
  func testFilesNamedAfterApple() throws {
    let home = try SampleHome()
    try add(home, "GarageBand", "com.apple.garageband10")
    try add(home, "Xcode", "com.apple.dt.Xcode")
    let studio = try sample(home).url
    let policy = home.policy
    let band = home.url.appendingPathComponent("Applications/GarageBand.app")
    let own = [
      "Library/Containers/com.apple.garageband10",
      "Library/Application Scripts/com.apple.garageband10.Extension",
      "Library/Preferences/com.apple.GarageBand10.plist",
    ]
    for path in own {
      XCTAssertTrue(policy.allowsLeftover(home.path(path), folder: true, of: band), path)
      XCTAssertFalse(policy.allowsLeftover(home.path(path), folder: true, of: studio), path)
      XCTAssertFalse(policy.allowsLeftover(home.path(path), folder: true), path)
    }
    let never = [
      "Library/Caches/com.apple.dock", "Library/Preferences/com.apple.finder.plist",
      "Library/Caches/com.apple.garageband100", "Library/Containers/com.apple.Notes",
      "Library/Group Containers/group.com.apple.garageband10", "Library/Caches",
      "Library/Keychains/com.apple.garageband10", "Documents/GarageBand",
    ]
    for path in never + ["Library/Caches/com.apple.dt.Xcode"] {
      XCTAssertFalse(policy.allowsLeftover(home.path(path), folder: true, of: band), path)
    }
    // The whole way: the app moves, then the files it left.
    try home.add("Library/Application Support/com.apple.garageband10/song")
    try home.add("Library/Caches/com.apple.garageband10/a")
    try home.add("Library/Caches/com.apple.dt.Xcode/a")
    try home.add("Library/Caches/com.apple.dock/a")
    let app = try XCTUnwrap(InstalledApp(band, policy))
    let list = MolePlan(
      items: [
        band.path, home.path("Library/Application Support/com.apple.garageband10"),
        home.path("Library/Caches/com.apple.garageband10"),
        home.path("Library/Caches/com.apple.dt.Xcode"), home.path("Library/Caches/com.apple.dock"),
      ].map { .init(path: $0, bytes: 0, personal: false) })
    let found = try app.review(list, policy, casks: [:]).scan
    XCTAssertEqual(found.files.count, 3)
    XCTAssertEqual(found.skipped, 2)
    XCTAssertEqual(found.files.filter { $0.group == "data" }.count, 1)
    let trash = home.url.appendingPathComponent("Trash")
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    let moved = try policy.apply(found.files) {
      try FileManager.default.moveItem(
        at: $0, to: trash.appendingPathComponent(UUID().uuidString))
    }
    XCTAssertEqual(moved.moved.count, 3)
    XCTAssertTrue(moved.failed.isEmpty)
    XCTAssertFalse(policy.allowsLeftover(home.path(never[0]), folder: true, of: band))
  }

  func plan(_ home: SampleHome, _ paths: [(String, Bool)]) -> MolePlan {
    MolePlan(
      items: [
        .init(path: home.path("Applications/Example Studio.app"), bytes: 8000, personal: false)
      ] + paths.map { .init(path: home.path($0.0), bytes: 0, personal: $0.1) })
  }

  func testReview() throws {
    let home = try SampleHome()
    let app = try sample(home)
    try home.add("Library/Caches/com.example.studio/a")
    try home.add("Library/Caches/com.example.studio/work/b")
    try home.add("Library/Preferences/com.example.studio.plist")
    try home.add("Library/Application Support/com.example.studio/project")
    try home.add("Library/Application Support/Example/shared")
    try home.add("Documents/Example Studio/thesis")
    let found = try app.review(
      plan(
        home,
        [
          ("Library/Caches/com.example.studio", false),
          ("Library/Preferences/com.example.studio.plist", true),
          ("Library/Application Support/com.example.studio", true),
          ("Library/Application Support/Example", true), ("Documents/Example Studio", true),
        ]), home.policy, casks: [:])
    func names(_ part: AppPart, _ review: AppReview) -> [String] {
      review.scan.files.filter { $0.group == part.rawValue }.map(\.url.lastPathComponent)
    }
    XCTAssertEqual(found.scan.files.first?.kind, .app)
    XCTAssertEqual(
      Set(names(.sure, found)),
      ["Example Studio.app", "com.example.studio", "com.example.studio.plist"])
    XCTAssertEqual(names(.data, found), ["com.example.studio"])
    XCTAssertEqual(names(.check, found), ["Example"])
    XCTAssertEqual(found.scan.skipped, 1)
    XCTAssertTrue(found.scan.files.allSatisfy { $0.bytes > 0 })
    // A folder that holds something less certain is not taken with the app.
    let careful = try app.review(
      plan(
        home,
        [
          ("Library/Caches/com.example.studio", false),
          ("Library/Caches/com.example.studio/work", true),
        ]), home.policy, casks: [:])
    XCTAssertEqual(names(.sure, careful), ["Example Studio.app"])
    XCTAssertEqual(names(.check, careful), ["com.example.studio"])
    // An excluded folder is never offered.
    let policy = FilePolicy(
      home: home.url, excluded: [home.url.appendingPathComponent("Library/Caches")])
    XCTAssertEqual(
      try app.review(
        plan(home, [("Library/Caches/com.example.studio", false)]), policy, casks: [:]
      ).scan.files.map(\.kind), [.app])
  }

  func testCountsKnownPlaces() throws {
    let home = try SampleHome()
    let app = try sample(home)
    try home.add("Library/Caches/com.example.studio/a")
    try home.add("Library/Preferences/com.example.studio.plist")
    try home.add("Library/Application Support/Studio Files/a")
    let casks = [
      "example studio.app": ["~/Library/Application Support/Studio Files", "~/Library/Caches/ab*"]
    ]
    nonisolated(unsafe) var seen: [Pace] = []
    XCTAssertEqual(try app.known(home.policy, casks: casks) { seen.append($0) }, 3)
    XCTAssertEqual(seen.map(\.done), Array(1...seen.count))
    XCTAssertTrue(seen.allSatisfy { $0.total == seen.count })
    XCTAssertEqual(seen.last?.found, 3)
  }

  // The copy that stays still needs the shared files, even when Mole lists them.
  func testAnotherCopyKeepsTheFiles() throws {
    let home = try SampleHome()
    let app = try sample(home)
    try home.add("Library/Caches/com.example.studio/a")
    let list = plan(home, [("Library/Caches/com.example.studio", false)])
    XCTAssertEqual(try app.review(list, home.policy, casks: [:]).scan.files.count, 2)
    let found = try app.review(list, home.policy, copied: true, casks: [:])
    XCTAssertEqual(found.scan.files.map(\.kind), [.app])
    XCTAssertTrue(found.held)
    // Mole is not needed for it.
    XCTAssertEqual(
      try app.review(home.policy, copied: true, casks: [:]).scan.files.map(\.kind), [.app])
  }

  // Advice needs evidence, and never points at both copies.
  func testWhichCopyIsSpare() throws {
    let home = try SampleHome()
    func copy(_ name: String, _ version: String, opened days: Int? = nil) throws -> InstalledApp {
      try add(home, name, "com.example.browser", version)
      let url = home.url.appendingPathComponent("Applications/\(name).app")
      if let days {
        var time = timespec(tv_sec: Int(Date().timeIntervalSince1970) - days * 86_400, tv_nsec: 0)
        XCTAssertEqual(
          setxattr(url.path, "com.apple.lastuseddate#PS", &time, MemoryLayout<timespec>.size, 0, 0),
          0)
      }
      return try XCTUnwrap(InstalledApp(url, home.policy))
    }
    let used = try copy("Browser", "5.10", opened: 1)
    let same = try copy("A/Browser", "5.10")
    let earlier = try copy("B/Browser", "5.9", opened: 40)
    let newer = try copy("C/Browser", "5.11")
    let unopened = try copy("D/Browser", "5.9")
    func spare(_ a: InstalledApp, _ b: InstalledApp, _ open: Bool = false, _ other: Bool = false)
      -> Bool
    { a.isSpare(beside: b, open: open, otherOpen: other) }
    // Spotlight makes up a date for a new app. That is not a sign of use.
    XCTAssertNil(same.used)
    XCTAssertTrue(spare(same, used))
    XCTAssertFalse(spare(used, same))
    XCTAssertTrue(spare(earlier, used))
    XCTAssertFalse(spare(used, earlier))
    // A newer version, an open copy, and two copies with no record are left to the person.
    XCTAssertFalse(spare(newer, used))
    XCTAssertFalse(spare(same, used, true))
    XCTAssertFalse(spare(unopened, same))
    XCTAssertTrue(spare(unopened, same, false, true))
    XCTAssertFalse(spare(used, used))
    try add(home, "Other", "com.example.other")
    let other = try XCTUnwrap(
      InstalledApp(home.url.appendingPathComponent("Applications/Other.app"), home.policy))
    XCTAssertFalse(spare(other, used))
    XCTAssertEqual(InstalledApp.together([used, other, same]), [used, same, other])
  }

  // The disk may keep other capitals than the identifier.
  func testCapitals() throws {
    let home = try SampleHome()
    let app = try sample(home)
    let stored = try home.add("Library/Caches/com.example.Studio/a")
    try XCTSkipUnless(
      TrashBin.item(home.path("Library/Caches/com.example.studio")) != nil, "Case matters here")
    let files = try app.review(
      plan(home, [("Library/Caches/com.example.studio", false)]), home.policy, casks: [:]
    ).scan.files
    XCTAssertEqual(files.count, 2)
    XCTAssertEqual(files.last?.url.path, (stored as NSString).deletingLastPathComponent)
    XCTAssertEqual(files.last?.group, "sure")
  }

  @MainActor func testWhenOpened() {
    let m = Model()
    m.ar = false
    XCTAssertEqual(m.opened(Date() - 430 * 86_400), "1 year ago")
    XCTAssertEqual(m.opened(Date() - 760 * 86_400), "2 years ago")
    XCTAssertEqual(m.opened(Date()), "today")
  }

  func testAppGoesFirstOrNothingGoes() throws {
    let home = try SampleHome()
    let app = try sample(home)
    try home.add("Library/Caches/com.example.studio/a")
    try home.add("Library/Preferences/com.example.studio.plist")
    let policy = home.policy
    let files = try app.review(
      plan(
        home,
        [
          ("Library/Caches/com.example.studio", false),
          ("Library/Preferences/com.example.studio.plist", true),
        ]), policy, casks: [:]
    ).scan.files
    XCTAssertEqual(files.count, 3)
    // The files of an app that stays are refused.
    XCTAssertThrowsError(
      try policy.apply(files.filter { $0.kind == .leftover }) { _ in XCTFail() }
    ) {
      guard case Failure.verification = $0 else { return XCTFail("\($0)") }
    }
    // When the app cannot move, its files are not tried.
    var tried: [String] = []
    let stayed = try policy.apply(files.reversed()) {
      tried.append($0.lastPathComponent)
      throw CocoaError(.fileWriteNoPermission)
    }
    XCTAssertEqual(tried, ["Example Studio.app"])
    XCTAssertTrue(stayed.moved.isEmpty)
    XCTAssertEqual(stayed.failed.map(\.reason), [.permission])
    // Files the app wrote in its folder meanwhile do not hide the folder.
    try home.add("Library/Caches/com.example.studio/later")
    let ready = policy.ready(files)
    XCTAssertEqual(ready.count, 3)
    let trash = home.url.appendingPathComponent("Trash")
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    let move: (URL) throws -> Void = {
      try FileManager.default.moveItem(
        at: $0, to: trash.appendingPathComponent(UUID().uuidString))
    }
    let first = try policy.apply(ready.filter { $0.kind == .app }, move: move)
    XCTAssertEqual(first.moved.count, 1)
    // Once the app is gone, what it left can go.
    let rest = try policy.apply(ready.filter { $0.kind == .leftover }, move: move)
    XCTAssertEqual(rest.moved.count, 2)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path).count, 3)
  }

  func testAsksOnceForWhatMacOSRefuses() throws {
    let home = try SampleHome()
    let app = try sample(home)
    try home.add("Library/Caches/com.example.studio/a")
    try home.add("Library/Preferences/com.example.studio.plist")
    let policy = home.policy
    let files = try app.review(
      plan(
        home,
        [
          ("Library/Caches/com.example.studio", false),
          ("Library/Preferences/com.example.studio.plist", true),
        ]), policy, casks: [:]
    ).scan.files
    let trash = home.url.appendingPathComponent("Trash")
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    var asked: [[String]] = []
    let refuse: (URL) throws -> Void = { _ in throw CocoaError(.fileWriteNoPermission) }
    // The person says no: nothing else is tried.
    let no = try policy.apply(
      files,
      ask: {
        asked.append($0.map(\.lastPathComponent))
        return .refused
      }, move: refuse)
    XCTAssertEqual(asked, [["Example Studio.app"]])
    XCTAssertTrue(no.moved.isEmpty)
    XCTAssertEqual(no.failed.map(\.reason), [.finder])
    // Finder moves the app only. The rest is asked about once, and only what is gone counts.
    asked = []
    let part = try policy.apply(
      files,
      ask: { urls in
        asked.append(urls.map(\.lastPathComponent).sorted())
        for url in urls where url.lastPathComponent != "com.example.studio" {
          try? FileManager.default.moveItem(
            at: url, to: trash.appendingPathComponent(UUID().uuidString))
        }
        return .asked
      }, move: refuse)
    XCTAssertEqual(
      asked, [["Example Studio.app"], ["com.example.studio", "com.example.studio.plist"]])
    XCTAssertEqual(part.moved.count, 2)
    XCTAssertEqual(part.failed.map(\.file.url.lastPathComponent), ["com.example.studio"])
    XCTAssertEqual(part.failed.map(\.reason), [.permission])

    // What stayed is remembered, and checked again before it is offered.
    let folder = home.url.appendingPathComponent("Keep")
    let left = part.failed.map(\.file)
    Unfinished.save([.init(app: app, files: left + files.filter { $0.kind == .app })], in: folder)
    let back = Unfinished.load(policy, in: folder)
    XCTAssertEqual(back.first?.app, app)
    XCTAssertEqual(back.first?.files.map(\.url), left.map(\.url))
    try FileManager.default.moveItem(atPath: left[0].url.path, toPath: home.path("old"))
    try home.add("Library/Caches/com.example.studio/other")
    XCTAssertTrue(Unfinished.load(policy, in: folder).isEmpty, "Another folder took its place")
    try FileManager.default.removeItem(at: left[0].url)
    try FileManager.default.moveItem(atPath: home.path("old"), toPath: left[0].url.path)
    XCTAssertEqual(Unfinished.load(policy, in: folder).count, 1)
    _ = try sample(home)
    XCTAssertTrue(Unfinished.load(policy, in: folder).isEmpty, "The app is back")
    Unfinished.save([], in: folder)
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: folder.appendingPathComponent(Unfinished.name).path))
  }

  // macOS 27 moved the file that used to tell. A missing place must not read as a refusal.
  func testFullDiskAccessLooksFurther() throws {
    let home = try SampleHome()
    try home.add("Second/file")
    let path = home.url.path
    XCTAssertTrue(Access.full(path, ["Missing/file", "Second"]))
    XCTAssertFalse(Access.full(path, ["Missing/file"]))
    XCTAssertEqual(chmod(path + "/Second", 0), 0)
    defer { chmod(path + "/Second", 0o700) }
    XCTAssertFalse(Access.full(path, ["Second", "Missing/file"]))
    try home.add("Third/file")
    XCTAssertFalse(Access.full(path, ["Second", "Third"]), "A refusal is the answer")
  }

  func testReplacedAppIsRefused() throws {
    let home = try SampleHome()
    let app = try sample(home)
    let files = try app.review(plan(home, []), home.policy, casks: [:]).scan.files
    try FileManager.default.moveItem(atPath: app.url.path, toPath: home.path("old"))
    try add(home, "Example Studio", "com.other.app")
    XCTAssertTrue(home.policy.ready(files).isEmpty)
    XCTAssertThrowsError(try home.policy.apply(files) { _ in XCTFail() })
  }

  func testUninstallerBesideTheApp() throws {
    let home = try SampleHome()
    let app = try sample(home)
    XCTAssertFalse(app.special)
    try add(home, "Uninstall Something Else", "com.example.other")
    XCTAssertNil(InstalledApp.remover(app.url, app.name))
    try add(home, "Example Studio Uninstaller", "com.example.remover")
    XCTAssertNotNil(InstalledApp.remover(app.url, app.name))
  }

  func testHomebrewList() throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Scripts/casks.json")
    let list = try Casks.read(file)
    XCTAssertGreaterThan(list.count, 3000)
    XCTAssertEqual(list["slack.app"]?.contains("~/Library/Application Support/Slack"), true)
    var owners: [String: Int] = [:]
    for (name, paths) in list {
      XCTAssertEqual(name, name.lowercased())
      for path in paths {
        XCTAssertTrue(path.hasPrefix("~/"), path)
        owners[path, default: 0] += 1
      }
    }
    XCTAssertTrue(owners.values.allSatisfy { $0 == 1 })
  }

  // Assistants can look, but never remove an app.
  func testAssistantsCannotRemoveApps() throws {
    let source = try String(
      contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/Miknasa/MCPServer.swift"), encoding: .utf8)
    for word in ["InstalledApp", "MolePlan", ".leftover", "uninstall"] {
      XCTAssertFalse(source.contains(word), word)
    }
  }

  // Mole itself, on a made-up app in a made-up home folder. Only its preview runs.
  func testMolePreview() throws {
    guard ProcessInfo.processInfo.environment["MIKNASA_NETWORK_TEST"] != nil,
      Engine.mole.executable != nil
    else { throw XCTSkip("Needs Mole") }
    let home = try SampleHome()
    let app = try sample(home)
    try home.add("Library/Caches/com.example.studio/a")
    try home.add("Library/Application Support/com.example.studio/project")
    let review = try app.review(home.policy, casks: [:])
    XCTAssertEqual(review.scan.files.first?.url.path, app.url.path)
    XCTAssertTrue(
      review.scan.files.contains {
        $0.url.path == home.path("Library/Caches/com.example.studio") && $0.group == "sure"
      })
    XCTAssertTrue(
      review.scan.files.contains {
        $0.url.path == home.path("Library/Application Support/com.example.studio")
          && $0.group == "data"
      })
    XCTAssertTrue(FileManager.default.fileExists(atPath: app.url.path))
  }
}

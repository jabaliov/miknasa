import AppKit
import CoreServices

// Removing an app with the files it keeps elsewhere. Mole finds them, Homebrew's public list
// and the app's own identifier confirm them, and FilePolicy checks each one again.

struct InstalledApp: Identifiable, Hashable, Codable, Sendable {
  let url: URL
  let name: String
  // The identifier macOS knows the app by, such as com.example.studio.
  let bundle: String
  let version: String
  let bytes: UInt64
  let used: Date?
  // Installed for all users, so only Finder may move it, and it asks for a password.
  let shared: Bool
  // Apps that reach into macOS need their maker's way of removing them.
  let special: Bool
  // Stands for an app that is already gone. Its address is only a name, not a place.
  var leftover: Bool?
  var id: URL { url }
  func old(_ now: Date = Date()) -> Bool {
    used.map { now.timeIntervalSince($0) > 365 * 86_400 } ?? false
  }

  // Every app in the Applications folders: the ones that can go, and the rest with the reason.
  static func survey(_ policy: FilePolicy) -> (apps: [InstalledApp], staying: [StayingApp]) {
    let fm = FileManager.default
    func inside(_ folder: URL) -> [URL] {
      (try? fm.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    }
    var apps: [InstalledApp] = []
    var staying: [StayingApp] = []
    func look(_ folder: URL, _ depth: Int) {
      for url in inside(folder) {
        if Task.isCancelled { return }
        if url.pathExtension != "app" {
          // A link to a folder would show the same apps twice.
          if depth < 3, TrashBin.item(url.path).map({ $0.st_mode & S_IFMT == S_IFDIR }) == true {
            look(url, depth + 1)
          }
        } else if let app = InstalledApp(url, policy) {
          apps.append(app)
        } else {
          staying.append(StayingApp(url, policy))
        }
      }
    }
    for root in policy.appRoots { look(root, 1) }
    return (apps, staying)
  }
  static func list(_ policy: FilePolicy) -> [InstalledApp] { survey(policy).apps }
  init?(_ url: URL, _ policy: FilePolicy) {
    let path = url.path
    guard policy.allowsApp(path), FilePolicy.canonical(path) == path,
      !policy.overlapsExclusion(path), let s = TrashBin.item(path), s.st_mode & S_IFMT == S_IFDIR,
      let bundle = Self.identifier(url), !FilePolicy.keepsApple(bundle),
      !bundle.hasPrefix("io.github.jabaliov.Miknasa")
    else { return nil }
    let item = MDItemCreateWithURL(nil, url as CFURL)
    func value<T>(_ name: String) -> T? { MDItemCopyAttribute(item, name as CFString) as? T }
    let size: NSNumber? = item == nil ? nil : value("kMDItemPhysicalSize") ?? value("kMDItemFSSize")
    // Spotlight gives an app that was never opened the time it was made. A real date has a count.
    let times: NSNumber? = item == nil ? nil : value("kMDItemUseCount")
    let opened: Date? = (times?.intValue ?? 0) > 0 ? value("kMDItemLastUsedDate") : nil
    self.url = URL(fileURLWithPath: path, isDirectory: true)
    name = url.deletingPathExtension().lastPathComponent
    self.bundle = bundle
    version = Self.info(url)?["CFBundleShortVersionString"] as? String ?? ""
    bytes = size.map(\.uint64Value).flatMap { $0 > 0 ? $0 : nil } ?? Self.size(url)
    used = [opened, Self.marked(path)].compactMap { $0 }.max()
    shared = s.st_uid != getuid()
    special = Self.reachesSystem(url) || Self.remover(url, name) != nil
  }
  // Read from the file itself. Bundle keeps what it read the first time.
  static func info(_ url: URL) -> [String: Any]? {
    let inner = wrapped(url)?.appendingPathComponent("Info.plist")
    guard
      let data = try? Data(contentsOf: inner ?? url.appendingPathComponent("Contents/Info.plist"))
    else { return nil }
    return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
  }
  // An iPhone or iPad app is one app inside a folder named Wrapper, with no Contents.
  static func wrapped(_ url: URL) -> URL? {
    let folder = url.appendingPathComponent("Wrapper")
    guard TrashBin.item(url.appendingPathComponent("Contents").path) == nil,
      let items = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
    else { return nil }
    let apps = items.filter { $0.hasSuffix(".app") }
    guard apps.count == 1, let app = apps.first.map(folder.appendingPathComponent),
      TrashBin.item(app.path).map({ $0.st_mode & S_IFMT == S_IFDIR }) == true
    else { return nil }
    return app
  }
  var mobile: Bool { Self.wrapped(url) != nil }
  var builds: Bool { bundle.lowercased() == "com.apple.dt.xcode" }
  static func identifier(_ url: URL) -> String? {
    guard let id = info(url)?["CFBundleIdentifier"] as? String,
      id.range(of: "^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)+$", options: .regularExpression) != nil
    else { return nil }
    return id
  }
  // The date macOS leaves on an item when it is opened, for a disk Spotlight does not cover.
  static func marked(_ path: String) -> Date? {
    var time = timespec()
    let size = MemoryLayout<timespec>.size
    guard getxattr(path, "com.apple.lastuseddate#PS", &time, size, 0, 0) == size,
      time.tv_sec > 0
    else { return nil }
    return Date(timeIntervalSince1970: Double(time.tv_sec))
  }
  static func size(_ url: URL) -> UInt64 {
    let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
    func own(_ url: URL) -> UInt64 {
      UInt64((try? url.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
    }
    var total = own(url)
    let walker = FileManager.default.enumerator(
      at: url, includingPropertiesForKeys: Array(keys), options: [],
      errorHandler: { _, _ in true })
    while !Task.isCancelled, let item = walker?.nextObject() as? URL { total += own(item) }
    return total
  }
  // Network filters, VPNs and security tools live in here. macOS keeps them after the app goes.
  static func reachesSystem(_ url: URL) -> Bool {
    let folder = url.appendingPathComponent("Contents/Library/SystemExtensions")
    let items = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
    return items?.contains { $0.hasSuffix(".systemextension") } == true
  }
  // The maker's own uninstaller, inside the app or beside it.
  static func remover(_ url: URL, _ name: String) -> URL? {
    let parent = url.deletingLastPathComponent()
    let own = parent.lastPathComponent != "Applications"
    for folder in [url.appendingPathComponent("Contents/Resources"), parent] {
      let items = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
      let found = items.first {
        let item = $0.lowercased()
        return item.hasSuffix(".app") && item.contains("uninstall")
          && $0 != url.lastPathComponent
          && (folder != parent || own || item.contains(name.lowercased()))
      }
      if let found { return folder.appendingPathComponent(found) }
    }
    return nil
  }
  func isCopy(of other: InstalledApp) -> Bool {
    url != other.url && bundle.lowercased() == other.bundle.lowercased()
  }
  func compare(_ other: InstalledApp) -> ComparisonResult {
    version.compare(other.version, options: .numeric)
  }
  // Whether this copy can go because the person uses the other one. It takes evidence: the other
  // is open or was opened later, and is not an older version. Without it nothing is advised.
  func isSpare(beside other: InstalledApp, open: Bool, otherOpen: Bool) -> Bool {
    guard isCopy(of: other), !open, !version.isEmpty, !other.version.isEmpty,
      compare(other) != .orderedDescending
    else { return false }
    if otherOpen { return true }
    guard let last = other.used else { return false }
    return used.map { last > $0 } ?? true
  }
  // Copies of one app stand together, at the place of the first.
  static func together(_ apps: [InstalledApp]) -> [InstalledApp] {
    var groups: [String: [InstalledApp]] = [:]
    for app in apps { groups[app.bundle.lowercased(), default: []].append(app) }
    return apps.flatMap { groups.removeValue(forKey: $0.bundle.lowercased()) ?? [] }
  }
  @MainActor var open: [NSRunningApplication] {
    NSWorkspace.shared.runningApplications.filter {
      $0.bundleURL.map { $0.path == url.path || $0.path.hasPrefix(url.path + "/") } == true
    }
  }
}

// An app that is on this Mac but is not offered, so that nothing is missing without a reason.
struct StayingApp: Identifiable, Hashable, Sendable {
  enum Reason: Sendable { case system, itself, apple, link, excluded, deep, unread }
  let url: URL
  let name: String
  let reason: Reason
  var id: URL { url }
  init(_ url: URL, _ policy: FilePolicy) {
    let bundle = InstalledApp.identifier(url)?.lowercased() ?? ""
    let link = TrashBin.item(url.path).map { $0.st_mode & S_IFMT == S_IFLNK } == true
    self.url = url
    name = Self.title(url)
    reason =
      url.resolvingSymlinksInPath().path.hasPrefix("/System/")
      ? .system
      : bundle.hasPrefix("io.github.jabaliov.miknasa")
        ? .itself
        : link
          ? .link
          : policy.overlapsExclusion(url.path)
            ? .excluded
            : FilePolicy.keepsApple(bundle)
              ? .apple : policy.allowsApp(url.path) ? .unread : .deep
  }
  private init(system url: URL) {
    self.url = url
    name = Self.title(url)
    reason = .system
  }
  // The name Finder shows, such as Calendar in the language of the Mac.
  static func title(_ url: URL) -> String {
    let name = FileManager.default.displayName(atPath: url.path)
    return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
  }
  // Finder shows these in the same Applications folder, though they live in a locked one.
  static func builtIn() -> [StayingApp] {
    let root = URL(fileURLWithPath: "/System/Applications")
    // Safari is kept apart, and its link in Applications is hidden.
    let safari = URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications")
    return [root, root.appendingPathComponent("Utilities"), safari].flatMap { folder in
      ((try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
        .filter { $0.pathExtension == "app" }.map(StayingApp.init(system:))
    }
  }
}

// Where a file belongs on the review page. Only the first group goes without a further choice.
enum AppPart: String, CaseIterable, Sendable {
  case sure, data, check

  static func of(
    _ path: String, _ app: InstalledApp, personal: Bool, listed: [String], others: [String] = [],
    home: String
  ) -> AppPart {
    guard path.hasPrefix(home + "/") else { return .check }
    let inside = String(path.dropFirst(home.count + 1))
    let parts = inside.split(separator: "/").map(String.init)
    let last = parts.last?.lowercased() ?? ""
    let id = app.bundle.lowercased()
    // Exactly the app's own identifier. A longer one may be a second app by the same maker.
    let own = ["", ".plist", ".savedstate", ".binarycookies"].contains { last == id + $0 }
    guard
      own
        || listed.contains(where: { fnmatch($0, "~/" + inside, FNM_PATHNAME | FNM_CASEFOLD) == 0 })
    else { return .check }
    // A wide pattern may also cover another app that is still installed.
    if !own,
      others.contains(where: {
        let other = $0.lowercased()
        return other != id && !id.hasPrefix(other + ".")
          && (last == other || last.hasPrefix(other + "."))
      })
    {
      return .check
    }
    guard parts.count > 2, parts[0] == "Library" else { return .data }
    switch parts[1] {
    // Some apps keep real work in here. Mole knows which.
    case "Caches", "Logs": return personal ? .data : .sure
    case "Preferences", "Saved Application State", "HTTPStorages", "Cookies",
      "Application Scripts", "LaunchAgents":
      return .sure
    default: return .data
    }
  }
}

// Homebrew's list of what each app leaves behind, made by Scripts/Casks.swift.
enum Casks {
  static let all: [String: [String]] = {
    guard let file = Bundle.main.url(forResource: "casks", withExtension: "json") else {
      return [:]
    }
    return (try? read(file)) ?? [:]
  }()
  static func read(_ file: URL) throws -> [String: [String]] {
    try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: file))
  }
}

// Mole offers this preview only as text, so it is read strictly: one line that is not fully
// understood stops everything. Even then a path is only a hint. It must exist exactly as written,
// pass FilePolicy and, to go with the app, be confirmed by something other than Mole.
struct MolePlan: Equatable {
  struct Item: Equatable {
    let path: String
    let bytes: UInt64
    let personal: Bool
  }
  var items: [Item] = []
  // Files for all users. Mole never removes them and neither does Miknasa.
  var system = 0
  // Mole kept files back, for example because another copy of the app uses them.
  var held = false
  // The maker offers its own uninstaller and Mole refuses to take its place.
  var official = false
  // Printed in a way that could mean two different files.
  var unclear = 0

  static func parse(
    _ text: String, app: String, home: String,
    exists: (String) -> Bool = { TrashBin.item($0) != nil }
  ) throws -> MolePlan {
    let lines = text.replacingOccurrences(
      of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression
    ).components(separatedBy: "\n")
    var plan = MolePlan()
    if lines.contains(where: {
      !$0.hasPrefix(" ") && $0.contains(" requires the official ") && $0.hasSuffix(" uninstaller")
    }) {
      plan.official = true
      return plan
    }
    enum Section { case before, files, removed, kept, end }
    var section = Section.before
    var titled = false
    var first = true
    for line in lines {
      if section == .before {
        if line == "Files to be removed:" { section = .files }
        continue
      }
      if line.isEmpty { continue }
      guard section != .end else { throw Failure.unsupported }
      switch line {
      case "Personal data to remove:" where section == .files && !first:
        section = .removed
        continue
      case "Personal data kept:" where (section == .files || section == .removed) && !first:
        section = .kept
        continue
      case "Dry run complete; the list above is the plan and no apps were removed." where !first:
        section = .end
        continue
      default: break
      }
      guard line.hasPrefix("  ") else {
        // The name of the one app, above its files.
        guard section == .files, !titled, line.hasPrefix("◎ ") else { throw Failure.unsupported }
        titled = true
        continue
      }
      guard titled, line.count > 4 else { throw Failure.unsupported }
      let mark = line.dropFirst(2).first
      guard line.dropFirst(3).first == " " else { throw Failure.unsupported }
      let rest = String(line.dropFirst(4))
      switch (section, mark) {
      case (.files, "◎"):
        if rest.hasPrefix("System: ") || rest.hasPrefix("Review only: ") {
          plan.system += 1
        } else if rest.hasPrefix("Shared leftovers kept") || rest.hasPrefix("Leftovers kept") {
          plan.held = true
        } else {
          throw Failure.unsupported
        }
      case (.files, "✓"), (.removed, "✓"), (.kept, "⊙"):
        guard let (path, bytes) = read(rest, sized: section != .kept, home: home, exists) else {
          if first { throw Failure.unsupported }
          plan.unclear += 1
          continue
        }
        // The app itself always comes first. Anything else means a different app was matched.
        if first {
          guard path == app else { throw Failure.unsupported }
          first = false
        }
        plan.items.append(Item(path: path, bytes: bytes, personal: section != .files))
      default: throw Failure.unsupported
      }
    }
    guard section == .end else { throw Failure.unsupported }
    return plan
  }
  // `~/Library/Caches/com.example · 1.2MB`. The size is missing when it is zero.
  private static func read(
    _ text: String, sized: Bool, home: String, _ exists: (String) -> Bool
  ) -> (String, UInt64)? {
    func full(_ text: String) -> String? {
      text.hasPrefix("~/") ? home + text.dropFirst(1) : text.hasPrefix("/") ? text : nil
    }
    guard let whole = full(text) else { return nil }
    guard sized,
      let size = text.range(
        of: " · [0-9]+(\\.[0-9]+)?(B|KB|MB|GB|TB)$", options: .regularExpression),
      let short = full(String(text[..<size.lowerBound]))
    else { return exists(whole) ? (whole, 0) : nil }
    guard exists(short), !exists(whole) else { return nil }
    return (short, MoleList.size(String(text[size].dropFirst(3))))
  }
}

struct AppReview: Sendable {
  var scan = Scan()
  var system = 0
  var held = false
  var official = false
}

extension InstalledApp {
  func review(
    _ policy: FilePolicy, others: [String] = [], copied: Bool = false,
    casks: [String: [String]] = Casks.all, report: ReportPace = { _ in }
  ) throws -> AppReview {
    // With another copy on this Mac only the app itself may go, so there is nothing to look for.
    // Mole does not always find a second copy either.
    if copied {
      let alone = MolePlan(items: [.init(path: url.path, bytes: 0, personal: false)])
      return try review(alone, policy, copied: true, casks: [:])
    }
    let found = try known(policy, casks: casks, report: report)
    report(Pace(phase: .deep, found: found))
    return try EngineLock.shared(Engine.mole.root) {
      let exe = try Engine.mole.verified()
      let text = try Runner.run(
        exe, Tool.uninstall.arguments(url), seconds: Tool.uninstall.limit, home: policy.home)
      let plan = try MolePlan.parse(text, app: url.path, home: policy.home.path)
      return try review(plan, policy, others: others, copied: copied, casks: casks, report: report)
    }
  }
  func review(
    _ plan: MolePlan, _ policy: FilePolicy, others: [String] = [], copied: Bool = false,
    casks: [String: [String]], report: ReportPace = { _ in }
  ) throws -> AppReview {
    var result = AppReview(system: plan.system, held: plan.held || copied, official: plan.official)
    guard !plan.official else { return result }
    let listed = casks[url.lastPathComponent.lowercased()] ?? []
    let home = policy.home.path
    var found: [String: Candidate] = [:]
    result.scan.skipped = plan.unclear
    for (n, item) in plan.items.enumerated() {
      try Task.checkCancellation()
      report(Pace(phase: .sizing, done: n + 1, total: plan.items.count, found: found.count))
      let whole = item.path == url.path
      // The copy that stays uses the same settings and data, whatever Mole lists.
      if !whole, result.held { continue }
      // Mole spells a name the way the app does. The disk may keep other capitals.
      let stored = FilePolicy.canonical(item.path) ?? item.path
      let path = stored.lowercased() == item.path.lowercased() ? stored : item.path
      let part =
        whole
        ? AppPart.sure
        : .of(
          path, self, personal: item.personal, listed: listed, others: others,
          home: home)
      let bytes = item.bytes > 0 ? item.bytes : whole ? self.bytes : Self.quiet(path, home)
      let suggestion = Suggestion(path: path, group: part.rawValue, bytes: bytes)
      if let file = policy.inspect(suggestion, kind: whole ? .app : .leftover, scope: url) {
        found[path] = file
      } else {
        // Without the app itself there is nothing to offer.
        if whole { throw Failure.changed([url.lastPathComponent]) }
        result.scan.skipped += 1
      }
    }
    // A folder covers what is inside it. It goes with the app only if everything Mole named
    // inside it would too, so the more careful group wins.
    for path in found.keys.sorted(by: { $0.count > $1.count }) {
      guard let file = found[path], file.kind == .leftover else { continue }
      var parent = (path as NSString).deletingLastPathComponent
      while parent.count > home.count {
        if let cover = found[parent], cover.isFolder {
          if cover.group == AppPart.sure.rawValue { found[parent]?.group = file.group }
          found[path] = nil
          break
        }
        parent = (parent as NSString).deletingLastPathComponent
      }
    }
    result.scan.files = found.values.sorted {
      ($0.kind == .app ? 0 : 1, $1.bytes, $0.url.path) < (
        $1.kind == .app ? 0 : 1, $0.bytes, $1.url.path
      )
    }
    return result
  }
  // The places where this app would keep files, checked one by one while the person waits. Only
  // for showing progress: what may be removed still comes from Mole.
  func known(
    _ policy: FilePolicy, casks: [String: [String]], report: ReportPace = { _ in }
  ) throws -> Int {
    let own = [
      "Caches/*", "Logs/*", "HTTPStorages/*", "HTTPStorages/*.binarycookies", "WebKit/*",
      "Cookies/*.binarycookies", "Application Support/*", "Application Scripts/*", "Containers/*",
      "Preferences/*.plist", "Saved Application State/*.savedState", "LaunchAgents/*.plist",
    ].map { "~/Library/" + $0.replacingOccurrences(of: "*", with: bundle) }
    let listed = casks[url.lastPathComponent.lowercased()] ?? []
    let named = ["Caches/", "Logs/", "Application Support/"].map { "~/Library/" + $0 + name }
    // A name with a wildcard would need the whole folder read, which Mole does anyway.
    let places = Set(own + named + listed.filter { !$0.contains(where: "*?[".contains) }).sorted()
    var found = 0
    for (n, place) in places.enumerated() {
      try Task.checkCancellation()
      let path = policy.home.path + place.dropFirst()
      let item = Suggestion(path: path, group: "", bytes: 0)
      if policy.inspect(item, kind: .leftover, scope: url) != nil { found += 1 }
      report(Pace(phase: .known, done: n + 1, total: places.count, found: found))
    }
    return found
  }
  // Looking inside another app's container makes macOS ask the person about private data.
  static func quiet(_ path: String, _ home: String) -> UInt64 {
    let guarded = ["Containers", "Group Containers"].map { home + "/Library/" + $0 + "/" }
    return guarded.contains(where: path.hasPrefix) ? 0 : size(URL(fileURLWithPath: path))
  }
}

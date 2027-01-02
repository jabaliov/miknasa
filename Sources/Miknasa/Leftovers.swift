import AppKit
import CoreServices

// Files whose app is no longer on this Mac. No list of companies is used: the identifier in a
// file's name is compared with every app that is here. When in doubt a file is left out, or
// shown for the person to check.

// What is on this Mac now, as seen by Spotlight and by reading the Applications folders.
struct Present: Sendable {
  var ids: Set<String> = []
  // "example studio.app"
  var files: Set<String> = []
  // Pieces that are not an app of their own: helpers inside an app, and updaters in Library. They
  // keep their own files safe, but do not mean that their maker still has an app here.
  var inner: Set<String> = []
  var innerFiles: Set<String> = []
  // The signing teams of these apps, such as the first part of "ABCDE12345.com.example".
  var teams: Set<String> = []
  var makers: Set<String> { Set(ids.compactMap(Identity.maker)) }
  // Every word an app here goes by, so "sqlitebrowser" is known from net.sourceforge.sqlitebrowser.
  var words: Set<String> {
    Set(
      ids.flatMap { $0.split(separator: ".").dropFirst().map { Identity.plain(String($0)) } }
        + files.map { Identity.plain(String($0.dropLast(4))) })
  }

  // Nil when the list cannot be trusted. Without Spotlight an app kept elsewhere would look gone.
  static func read(_ policy: FilePolicy, report: ReportPace = { _ in }) throws -> Present? {
    let near = policy.appRoots.flatMap { inside($0.path, 1) }
    // A link counts as the app it leads to, and a broken link as nothing.
    var paths = Set(near.compactMap(FilePolicy.canonical))
    if policy.real {
      let found = spotlight()
      let known = near.filter { $0.hasPrefix("/Applications/") }
      guard !known.isEmpty, known.filter(found.contains).count * 2 >= known.count else {
        return nil
      }
      paths.formUnion(found)
    }
    var here = Present()
    let list = paths.sorted()
    for (n, path) in list.enumerated() {
      try Task.checkCancellation()
      report(Pace(phase: .looking, done: n + 1, total: list.count))
      guard !path.contains("/.Trash/"), let id = InstalledApp.identifier(URL(fileURLWithPath: path))
      else { continue }
      if isPart(path, id) {
        here.inner.insert(id.lowercased())
        here.innerFiles.insert((path as NSString).lastPathComponent.lowercased())
      } else {
        here.add(path, id)
      }
    }
    for app in NSWorkspace.shared.runningApplications where policy.real {
      if let id = app.bundleIdentifier?.lowercased() { here.ids.insert(id) }
    }
    return here
  }
  // Apps in a folder and in the folders below it, without measuring them.
  private static func inside(_ folder: String, _ depth: Int) -> [String] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    return names.filter { !$0.hasPrefix(".") }.flatMap { name -> [String] in
      let path = folder + "/" + name
      if name.lowercased().hasSuffix(".app") { return [path] }
      let isFolder = TrashBin.item(path).map { $0.st_mode & S_IFMT == S_IFDIR } == true
      return isFolder && depth < 4 ? inside(path, depth + 1) : []
    }
  }
  mutating func add(_ path: String, _ id: String) {
    ids.insert(id.lowercased())
    files.insert((path as NSString).lastPathComponent.lowercased())
    guard !path.hasPrefix("/System/") else { return }
    // Helpers and libraries inside an app leave files under their own names.
    let inside = [
      "Frameworks", "PlugIns", "Extensions", "XPCServices", "Helpers", "Library/LoginItems",
      "Library/SystemExtensions", "Library/LaunchServices", "Library/LaunchAgents",
      "Library/LaunchDaemons",
    ]
    for folder in inside {
      let place = URL(fileURLWithPath: path + "/Contents/" + folder)
      for name in (try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? [] {
        let item = place.appendingPathComponent(name)
        let named = Identity.read(name)?.id
        let plist = item.appendingPathComponent("Resources/Info.plist")
        let own =
          (NSDictionary(contentsOf: plist)?["CFBundleIdentifier"] as? String)
          ?? InstalledApp.identifier(item)
        for id in [named, own?.lowercased()].compactMap({ $0 }) where !id.hasPrefix("com.apple.") {
          inner.insert(id)
        }
      }
    }
    if let team = Self.team(path) { teams.insert(team) }
  }
  // An updater or a service that an app put inside its own folder in Library is not the app.
  static func isPart(_ path: String, _ id: String) -> Bool {
    guard let library = path.range(of: "/Library/") else { return false }
    let word = Identity.maker(id.lowercased()).map(Identity.word)
    let name = Identity.plain((path as NSString).lastPathComponent)
    return path[library.upperBound...].split(separator: "/").dropFirst().dropLast().contains {
      let folder = $0.lowercased()
      if let word { return folder.hasPrefix(word) || folder.contains("." + word) }
      return folder.count > 3 && name.hasPrefix(Identity.plain(folder))
    }
  }
  // The same identifier, one above it or one below it.
  static func near(_ id: String, _ all: Set<String>) -> Bool {
    all.contains { $0 == id || $0.hasPrefix(id + ".") || id.hasPrefix($0 + ".") }
  }
  // An app may be here under a slightly different name, such as "Logi Options" for
  // "Logitech Options+". Words of the maker alone say nothing.
  func mayHold(_ app: String, maker: String) -> Bool {
    let all = files.union(innerFiles)
    if all.contains(app) { return true }
    let plain = all.map { Identity.plain($0) }
    return app.dropLast(4).split { !$0.isLetter && !$0.isNumber }.map(String.init).contains {
      word in
      word.count > 3 && !word.hasPrefix(maker) && plain.contains { $0.contains(word) }
    }
  }
  private static func team(_ path: String) -> String? {
    var code: SecStaticCode?
    var info: CFDictionary?
    guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == 0,
      let code,
      SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        == 0
    else { return nil }
    return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
  }
  private static func spotlight() -> Set<String> {
    let text = "kMDItemContentTypeTree == 'com.apple.application-bundle'" as CFString
    guard let query = MDQueryCreate(nil, text, nil, nil),
      MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
    else { return [] }
    var paths: Set<String> = []
    for n in 0..<MDQueryGetResultCount(query) {
      guard let raw = MDQueryGetResultAtIndex(query, n) else { continue }
      let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
      if let path = MDItemCopyAttribute(item, kMDItemPath) as? String { paths.insert(path) }
    }
    return paths
  }
}

// Reading who a file belongs to from its name.
enum Identity {
  static func read(_ name: String) -> (id: String, team: String?)? {
    var text = name
    for end in [".plist", ".savedState", ".binarycookies"] where text.hasSuffix(end) {
      text = String(text.dropLast(end.count))
    }
    var team: String?
    if let found = text.range(of: "^[A-Z0-9]{10}\\.", options: .regularExpression) {
      team = String(text[found].dropLast())
      text.removeSubrange(found)
    }
    if text.hasPrefix("group.") { text = String(text.dropFirst(6)) }
    let id = text.lowercased()
    guard id.range(of: "^[a-z0-9_-]+(\\.[a-z0-9_ -]+)+$", options: .regularExpression) != nil,
      let first = id.split(separator: ".").first.map(String.init),
      first.count == 2 || endings.contains(first)
    else { return nil }
    return (id, team)
  }
  private static let endings: Set = [
    "com", "org", "net", "edu", "gov", "app", "dev", "info", "biz", "xyz", "ai", "pro", "tech",
    "software", "design", "studio", "cloud", "online", "site", "gg", "fm",
  ]
  // Places where many people publish, so the third part is the maker.
  private static let hosts: Set = [
    "com.github", "io.github", "com.gitlab", "io.gitlab", "com.todesktop", "com.electron",
    "net.sourceforge", "org.sourceforge", "com.google.code", "com.example", "com.yourcompany",
    "com.mycompany", "uk.co", "au.com", "br.com", "jp.co",
  ]
  static func maker(_ id: String) -> String? {
    let parts = id.split(separator: ".")
    guard parts.count > 1 else { return nil }
    let two = parts.prefix(2).joined(separator: ".")
    return hosts.contains(two) && parts.count > 2
      ? parts.prefix(3).joined(separator: ".") : two
  }
  static func word(_ maker: String) -> String {
    maker.split(separator: ".").last.map(String.init) ?? maker
  }
  static func plain(_ text: String) -> String {
    text.lowercased().filter { $0.isLetter || $0.isNumber }
  }
  // macOS itself, languages and building blocks that many apps share. None of them is an app
  // someone removed, so their files are never listed.
  static let common: Set = [
    "apple", "workflow", "cups", "swift", "python", "java", "oracle", "openjdk", "android",
    "qtproject", "trolltech", "jcef", "cef", "chromium", "electron", "nodejs", "npm", "webkit",
    "gnu", "openssh", "x", "xquartz", "macports", "homebrew", "sentry", "segment", "amplitude",
    "mixpanel", "crashlytics", "firebase", "hockeyapp", "bugsnag", "appcenter", "sparkle",
    "sparkleproject", "squirrel", "breakpad", "crashpad", "plausiblelabs", "intel", "default",
    "test", "local", "temp",
    // Miknasa itself and the search tool it uses.
    "jabaliov", "qarmin",
  ]
  // What these hold may exist nowhere else, so it is always called the person's data.
  static let secret = [
    "1password", "agilebits", "bitwarden", "lastpass", "dashlane", "keepass", "enpass", "authy",
    "yubico", "gpg", "wallet", "ledger", "trezor", "exodus", "electrum", "metamask", "keychain",
  ]
  // "Adobe", "Adobe Photoshop", "Adobe-Hub" and "AdobeGCData" start with the word. "Adobes" does not.
  static func starts(_ name: String, _ word: String) -> Bool {
    guard word.count > 3, name.count >= word.count,
      name.prefix(word.count).lowercased() == word
    else { return false }
    guard let next = name.dropFirst(word.count).first else { return true }
    return !next.isLetter || next.isUppercase
  }
}

struct Leftovers: Identifiable, Sendable {
  // Stands for the app that is gone, so the page, the move and the finish step are the same ones
  // used when an app is removed here.
  let app: InstalledApp
  // True when something besides the name says which app this was.
  let known: Bool
  // Protection and network tools reach into macOS, so their maker has to remove them.
  let guarded: Bool
  var files: [Candidate]
  var starts: Int { files.filter(\.starts).count }
  var id: URL { app.url }
  var bytes: UInt64 { files.reduce(0) { $0 + $1.bytes } }

  private struct Item {
    let path: String
    let area: String
    let shared: Bool
    let id: String?
    let team: String?
    var name: String { (path as NSString).lastPathComponent }
  }
  private struct Group {
    var items: [Item] = []
    var apps: Set<String> = []
    var word = ""
    var known = false
    var single = false
  }

  static func now(_ policy: FilePolicy, report: ReportPace = { _ in }) throws -> [Leftovers] {
    guard let here = try Present.read(policy, report: report) else { throw Failure.spotlight }
    return try find(policy, here, report: report)
  }
  private static let protection = [
    "vpn", "anyconnect", "globalprotect", "crowdstrike", "falcon", "sentinel", "norton", "mcafee",
    "kaspersky", "sophos", "bitdefender", "eset", "avast", "malwarebytes", "jamf", "fortinet",
    "forticlient", "zscaler", "netskope", "littlesnitch", "carbonblack", "trendmicro", "antivirus",
    "firewall", "security",
  ]
  // Preferences alone do no harm. A part that runs with full rights does.
  private static func reaches(_ group: Group) -> Bool {
    group.items.contains { ["LaunchDaemons", "PrivilegedHelperTools"].contains($0.area) }
      && (group.items.map(\.name) + group.apps).contains { name in
        protection.contains { Identity.plain(name).contains($0) }
      }
  }
  // macOS would keep it running, or start it again, while its files are on their way out. Parts
  // that run for all users need the next restart, because stopping them takes a password.
  static func stop(_ files: [Candidate]) {
    #if DEBUG
      if Sandbox.folder != nil { return }
    #endif
    let tool = URL(fileURLWithPath: "/bin/launchctl")
    for file in files
    where file.url.deletingLastPathComponent().lastPathComponent == "LaunchAgents" {
      guard let info = NSDictionary(contentsOf: file.url), let label = info["Label"] as? String,
        label.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil
      else { continue }
      let name = "gui/\(getuid())/" + label
      // Another file may use the same label. Only the one being removed is stopped.
      guard let state = try? Runner.run(tool, ["print", name], seconds: 10),
        state.contains("path = " + file.url.path + "\n")
      else { continue }
      _ = try? Runner.run(tool, ["bootout", name], seconds: 10)
    }
  }

  // Which apps are known to leave a file with exactly this identifier, from Homebrew's list.
  static func index(_ casks: [String: [String]]) -> [String: Set<String>] {
    var index: [String: Set<String>] = [:]
    for (app, paths) in casks {
      for path in paths {
        var name = (path as NSString).lastPathComponent
        if name.hasPrefix("*.") { name.removeFirst(2) }
        guard !name.contains(where: "*?[".contains), let id = Identity.read(name)?.id,
          !id.hasPrefix("com.apple.")
        else { continue }
        index[id, default: []].insert(app)
      }
    }
    return index
  }

  static func find(
    _ policy: FilePolicy, _ here: Present, casks: [String: [String]] = Casks.all,
    report: ReportPace = { _ in }
  ) throws -> [Leftovers] {
    let fm = FileManager.default
    func names(_ folder: URL) -> [String] {
      ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }
    }
    let index = index(casks)
    let makers = here.makers
    let innerMakers = Set(here.inner.compactMap(Identity.maker))
    let words = here.words
    var items: [Item] = []
    for (root, shared, areas) in [
      (policy.home.appendingPathComponent("Library"), false, FilePolicy.ownAreas),
      (policy.library, true, FilePolicy.sharedAreas),
    ] {
      for area in areas.sorted() {
        let folder = root.appendingPathComponent(area)
        for name in names(folder) {
          let read = Identity.read(name)
          items.append(
            Item(
              path: folder.path + "/" + name, area: area, shared: shared, id: read?.id,
              team: read?.team))
        }
      }
    }
    try Task.checkCancellation()

    // 1. Files that carry an identifier.
    var groups: [String: Group] = [:]
    var alive: Set<String> = []
    for item in items {
      guard let id = item.id, let maker = Identity.maker(id) else { continue }
      let word = Identity.word(maker)
      guard !Identity.common.contains(word), !id.hasPrefix("com.apple."),
        item.team.map(here.teams.contains) != true,
        !Present.near(id, here.inner.union(here.ids))
          || !makers.contains(maker) && !here.inner.contains(id)
      else { continue }
      var key = maker
      var single = false
      let gone = (index[id] ?? []).filter { !here.files.contains($0) }
      let certain = !gone.isEmpty && gone.count == index[id]?.count
      if makers.contains(maker) || words.contains(Identity.plain(word)) {
        // The maker still has an app here. Only what belongs to one removed app is offered.
        guard certain, !Present.near(id, here.ids),
          !gone.contains(where: { here.mayHold($0, maker: word) })
        else { continue }
        key = id
        single = true
      }
      var group = groups[key] ?? Group()
      group.items.append(item)
      group.word = word
      group.single = single
      if certain {
        group.known = true
        group.apps.formUnion(gone)
      }
      // 2. Something that starts by itself says whether its program is still here.
      if item.area.hasPrefix("Launch") {
        switch start(item.path, word, policy) {
        case .alive: alive.insert(key)
        case .gone: group.known = true
        case .unknown: break
        }
      }
      groups[key] = group
    }
    for key in alive { groups[key] = nil }
    // When an app here brings a piece from this maker, a name alone is not enough.
    for (key, group) in groups where !group.known && innerMakers.contains(key) {
      groups[key] = nil
    }
    // One app may use several identifiers. It is still one app.
    var seen: [Set<String>: String] = [:]
    for (key, group) in groups.sorted(by: {
      ($0.value.single ? 1 : 0, $0.key) < ($1.value.single ? 1 : 0, $1.key)
    })
    where !group.apps.isEmpty {
      if let first = seen[group.apps] {
        groups[first]?.items += group.items
        groups[key] = nil
      } else {
        seen[group.apps] = key
      }
    }

    // 3. Files with only a name. They join a group and never start one.
    let places = [
      (policy.shared, "Shared"), (policy.appRoots[0].appendingPathComponent("Utilities"), "Apps"),
    ]
    let named =
      items.filter { $0.id == nil }
      + places.flatMap { folder, area in
        names(folder).map {
          Item(path: folder.path + "/" + $0, area: area, shared: true, id: nil, team: nil)
        }
      }
    for item in named where !words.contains(Identity.plain(item.name)) {
      let tilde = "~" + item.path.dropFirst(policy.home.path.count)
      for (key, group) in groups {
        let listed =
          !item.shared
          && group.apps.contains { app in
            (casks[app] ?? []).contains {
              fnmatch($0, tilde, FNM_PATHNAME | FNM_CASEFOLD) == 0
            }
          }
        if listed || !group.single && Identity.starts(item.name, group.word) {
          groups[key]?.items.append(item)
          break
        }
      }
    }

    // 4. Folders in Applications with no app in them.
    for root in policy.appRoots {
      for name in names(root) where !name.hasSuffix(".app") && name != "Utilities" {
        let path = root.path + "/" + name
        let title = name.replacingOccurrences(of: ".localized", with: "")
        guard !words.contains(Identity.plain(title)), policy.isEmptyOfApps(path) else { continue }
        let item = Item(path: path, area: "Apps", shared: true, id: nil, team: nil)
        if let key = groups.first(where: {
          !$0.value.single && Identity.starts(name, $0.value.word)
        })?.key {
          groups[key]?.items.append(item)
        } else {
          groups["folder " + path] = Group(items: [item], word: title, single: true)
        }
      }
    }

    // 5. Each file passes the policy on its own, and only then counts.
    var result: [Leftovers] = []
    for (n, (key, group)) in groups.sorted(by: { $0.key < $1.key }).enumerated() {
      try Task.checkCancellation()
      let name = title(group)
      let app = InstalledApp(
        gone: name, bundle: key, in: policy.appRoots[0])
      guard TrashBin.item(app.url.path) == nil else { continue }
      let files = group.items.compactMap { item -> Candidate? in
        let size = InstalledApp.quiet(item.path, policy.home.path)
        return policy.inspect(
          Suggestion(path: item.path, group: part(item, group).rawValue, bytes: size),
          kind: .leftover, scope: app.url)
      }
      report(Pace(phase: .sizing, done: n + 1, total: groups.count))
      guard !files.isEmpty else { continue }
      result.append(
        Leftovers(
          app: app, known: group.known, guarded: reaches(group),
          files: files.sorted { ($1.bytes, $0.url.path) < ($0.bytes, $1.url.path) }))
    }
    return result.sorted {
      ($0.known ? 0 : 1, $1.bytes, $0.app.name) < ($1.known ? 0 : 1, $0.bytes, $1.app.name)
    }
  }

  private static func part(_ item: Item, _ group: Group) -> AppPart {
    guard group.known else { return .check }
    let name = item.path.lowercased()
    if Identity.secret.contains(where: name.contains) { return .data }
    let exact = item.id != nil || group.single
    if !exact, item.name.lowercased() != group.word { return .check }
    if item.shared { return ["Apps", "Shared"].contains(item.area) ? .check : .sure }
    switch item.area {
    case "Application Support", "Containers", "Group Containers", "WebKit": return .data
    default: return .sure
    }
  }
  private static func title(_ group: Group) -> String {
    func words(_ text: String) -> String {
      text.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }
        .joined(separator: " ")
    }
    // One app keeps its own name. Several go by the name of their maker.
    if group.apps.count == 1 || group.single, let app = group.apps.min(by: { $0.count < $1.count })
    {
      return words(String(app.dropLast(4)))
    }
    return words(group.word).replacingOccurrences(of: "/", with: "-")
  }

  enum Start { case alive, gone, unknown }
  // A program that is still there, outside the folders of the removed app, is in use.
  static func start(_ plist: String, _ word: String, _ policy: FilePolicy) -> Start {
    guard let info = NSDictionary(contentsOfFile: plist),
      let program = info["Program"] as? String
        ?? (info["ProgramArguments"] as? [String])?.first, program.hasPrefix("/")
    else { return .unknown }
    guard TrashBin.item(program) != nil else { return .gone }
    let parts = program.split(separator: "/").map { $0.lowercased() }
    let own =
      parts.contains("library") && parts.contains { $0.hasPrefix(word) || $0.contains("." + word) }
    return own ? .unknown : .alive
  }
}

extension Candidate {
  var starts: Bool { url.deletingLastPathComponent().lastPathComponent.hasPrefix("Launch") }
  // Installed for everyone who uses this Mac.
  var forAll: Bool { scope != nil && !url.path.hasPrefix(Model.home.path + "/Library/") }
}

extension InstalledApp {
  init(gone name: String, bundle: String, in folder: URL) {
    url = folder.appendingPathComponent(name + ".app", isDirectory: true)
    self.name = name
    self.bundle = bundle
    version = ""
    bytes = 0
    used = nil
    shared = false
    special = false
    leftover = true
  }
}

extension FilePolicy {
  static let ownAreas: Set = [
    "Caches", "Logs", "Preferences", "Saved Application State", "HTTPStorages", "Cookies",
    "Application Scripts", "LaunchAgents", "Application Support", "Containers",
    "Group Containers", "WebKit",
  ]
  static let sharedAreas: Set = [
    "Application Support", "Caches", "Logs", "Preferences", "LaunchAgents", "LaunchDaemons",
    "PrivilegedHelperTools",
  ]
  var real: Bool { home.path == NSHomeDirectory() }
  // The sample copy and the tests have these places inside their own home.
  var library: URL { real ? URL(fileURLWithPath: "/Library") : home.appendingPathComponent("All") }
  var shared: URL {
    real ? URL(fileURLWithPath: "/Users/Shared") : home.appendingPathComponent("Shared")
  }
  // Files for all users go only when their app is gone, one whole item at a time, and only from
  // these few places. Nothing of macOS is in reach.
  func allowsShared(_ path: String, of app: URL?) -> Bool {
    guard let app, TrashBin.item(app.path) == nil else { return false }
    let url = URL(fileURLWithPath: path)
    let folder = url.deletingLastPathComponent().path
    let name = url.lastPathComponent.lowercased()
    let system: Set = [
      "apple", "crashreporter", "diagnosticreports", "systemconfiguration", "desktop pictures",
      "localized", "relocated items",
    ]
    guard !name.hasPrefix("."), !name.hasPrefix("com.apple"), !name.hasPrefix("group.com.apple"),
      !system.contains(name)
    else { return false }
    if Self.sharedAreas.contains(where: { library.path + "/" + $0 == folder }) { return true }
    if folder == shared.path { return true }
    return appRoots.contains {
      folder == $0.path && name != "utilities" || folder == $0.path + "/Utilities"
    } && !name.hasSuffix(".app") && isEmptyOfApps(path)
  }
  // No app, and no program for Windows that someone may still open another way.
  func isEmptyOfApps(_ path: String) -> Bool {
    guard let s = TrashBin.item(path), s.st_mode & S_IFMT == S_IFDIR,
      let walker = FileManager.default.enumerator(atPath: path)
    else { return false }
    var seen = 0
    for case let item as String in walker {
      seen += 1
      if seen > 20_000 { return false }
      let type = walker.fileAttributes?[.type] as? FileAttributeType
      let end = (item as NSString).pathExtension.lowercased()
      if end == "exe" || end == "app" && type == .typeDirectory { return false }
      if type == .typeRegular, end.isEmpty,
        ((walker.fileAttributes?[.posixPermissions] as? Int) ?? 0) & 0o111 != 0,
        item.contains("bin/")
      {
        return false
      }
    }
    return true
  }
}

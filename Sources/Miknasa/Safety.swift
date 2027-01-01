import Foundation

struct Candidate: Identifiable, Hashable, Codable, Sendable {
  enum Kind: String, Codable, Sendable, CaseIterable {
    case cache, log, installer
    // Suggested by an engine.
    case cleanup, duplicate, similar, large, emptyFolder, broken
    static let quick: Set<Kind> = [.cache, .log, .installer]
    var keepsOne: Bool { self == .duplicate || self == .similar }
  }
  let url: URL
  let kind: Kind
  let device, inode, bytes: UInt64
  let modified: Date
  let changed: Int64
  var isFolder = false
  var group = ""
  var scope: URL?
  var id: URL { url }
  // Opening or previewing a file makes macOS note the time on it, which moves `changed` and
  // nothing else. The file itself is still the one that was reviewed.
  func sameFile(as other: Candidate) -> Bool {
    !isFolder && !other.isFolder && url == other.url && device == other.device
      && inode == other.inode && bytes == other.bytes && modified == other.modified
  }
}

struct Scan: Codable, Sendable {
  enum Source: Sendable, Equatable {
    case quick
    case engine(Tool, URL?)
  }
  // Only the running app needs the source, so it is not saved.
  enum CodingKeys: CodingKey { case date, files, skipped, issues, basic }
  var date = Date()
  var source = Source.quick
  var files = [Candidate]()
  // Suggestions the safety policy refused. They are counted, never offered.
  var skipped = 0
  // Software projects whose copies were left out. Not saved, like the source.
  var projects = 0
  struct Issue: Hashable, Codable, Sendable {
    enum Reason: String, Codable, Sendable { case permission, link, limit, read }
    let root: Candidate.Kind
    let path: String
    let reason: Reason
  }
  var issues: [Issue] = []
  // Why Mole did not take part, when it did not.
  enum Basic: String, Codable, Sendable { case off, failed, offline }
  var basic: Basic?
  var incomplete: Bool { !issues.isEmpty }
  var total: UInt64 { files.reduce(0) { $0 + $1.bytes } }
}

struct FilePolicy: Sendable {
  let home: URL
  let excluded: [URL]
  var roots: [(Candidate.Kind, URL)] {
    [
      (.cache, home.appendingPathComponent("Library/Caches")),
      (.log, home.appendingPathComponent("Library/Logs")),
      (.installer, home.appendingPathComponent("Downloads")),
    ]
  }

  func inspect(_ url: URL, kind: Candidate.Kind) -> Candidate? {
    guard
      ["dmg", "pkg", "log", "ips", "cache", "tmp", "temp"].contains(url.pathExtension.lowercased())
    else { return nil }
    let url = url.standardizedFileURL
    let path = url.path
    guard let root = roots.first(where: { $0.0 == kind })?.1,
      path.hasPrefix(root.path + "/"),
      url.resolvingSymlinksInPath().path == path,
      !excluded.contains(where: {
        url.pathComponents.starts(with: $0.standardizedFileURL.pathComponents)
      }),
      !url.pathComponents.contains(where: {
        $0.hasPrefix(".") || ["node_modules", "Mobile Documents", "Backups.backupdb"].contains($0)
      }),
      !path.unicodeScalars.contains(where: {
        CharacterSet.controlCharacters.contains($0) || (0x202a...0x202e).contains($0.value)
      })
    else { return nil }
    let ext = url.pathExtension.lowercased()
    if kind == .installer
      && (url.deletingLastPathComponent().path != root.path || !["dmg", "pkg"].contains(ext))
    {
      return nil
    }
    if kind == .log && !["log", "ips"].contains(ext) { return nil }
    if kind == .cache && !["cache", "tmp", "temp"].contains(ext) { return nil }
    var s = stat()
    guard lstat(path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_nlink == 1,
      s.st_uid == getuid(), s.st_size > 0,
      s.st_flags & UInt32(UF_IMMUTABLE | UF_APPEND | UF_HIDDEN) == 0,
      Date().timeIntervalSince1970 - Double(s.st_mtimespec.tv_sec) > (kind == .installer ? 30 : 14)
        * 86400
    else { return nil }
    return Candidate(
      url: url, kind: kind, device: UInt64(bitPattern: Int64(s.st_dev)), inode: s.st_ino,
      bytes: UInt64(s.st_size),
      modified: Date(
        timeIntervalSince1970: Double(s.st_mtimespec.tv_sec) + Double(s.st_mtimespec.tv_nsec) / 1e9),
      changed: Int64(s.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(s.st_ctimespec.tv_nsec))
  }

  // The path exactly as stored on disk, or nil if it is missing.
  static func canonical(_ path: String) -> String? {
    guard let pointer = realpath(path, nil) else { return nil }
    defer { free(pointer) }
    return String(cString: pointer)
  }
  func overlapsExclusion(_ path: String) -> Bool {
    excluded.contains {
      let other = Self.canonical($0.path) ?? $0.standardizedFileURL.path
      return path == other || path.hasPrefix(other + "/") || other.hasPrefix(path + "/")
    }
  }
  func allowsScope(_ path: String) -> Bool {
    let library = home.path + "/Library"
    return (path == home.path || path.hasPrefix(home.path + "/") || path.hasPrefix("/Volumes/"))
      && path != library && !path.hasPrefix(library + "/")
  }

  // Mole may suggest anything. Only disposable areas inside the home folder are accepted,
  // and never a whole top-level area such as all of Caches.
  func allowsCleanup(_ path: String) -> Bool {
    guard path.hasPrefix(home.path + "/") else { return false }
    let parts = path.dropFirst(home.path.count + 1).split(separator: "/").map(String.init)
    guard let first = parts.first else { return false }
    if first == "Library" {
      guard parts.count >= 3 else { return false }
      switch parts[1] {
      case "Caches", "Logs", "Saved Application State", "HTTPStorages": return true
      case "Application Support", "Developer": return parts.count >= 4
      case "Containers", "Group Containers":
        return parts.count >= 5
          && !Set(parts.dropFirst(3).dropLast()).isDisjoint(with: ["Caches", "Logs", "tmp"])
      default: return false
      }
    }
    let secrets: Set = [
      ".ssh", ".gnupg", ".aws", ".azure", ".kube", ".docker", ".config", ".password-store",
      ".Trash", ".claude", ".codex",
    ]
    guard first.hasPrefix("."), !secrets.contains(first) else { return false }
    return parts.count >= (first == ".local" ? 4 : 2)
  }
  private func allowsFound(_ path: String, in scope: URL) -> Bool {
    guard path.hasPrefix(scope.path + "/"), allowsScope(path) else { return false }
    let packages: Set = [
      "app", "photoslibrary", "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle",
      "framework", "bundle", "xcodeproj", "xcworkspace", "sparsebundle", "backupbundle", "plugin",
    ]
    return !path.dropFirst(scope.path.count + 1).split(separator: "/").contains {
      $0.hasPrefix(".") || ["node_modules", "Mobile Documents", "Backups.backupdb"].contains($0)
        || packages.contains((String($0) as NSString).pathExtension.lowercased())
    }
  }
  private func isEmptyTree(_ path: String) -> Bool {
    guard let walker = FileManager.default.enumerator(atPath: path) else { return false }
    for case let item as String in walker {
      guard
        walker.fileAttributes?[.type] as? FileAttributeType == .typeDirectory
          || (item as NSString).lastPathComponent == ".DS_Store"
      else { return false }
    }
    return true
  }

  func inspect(_ item: Suggestion, kind: Candidate.Kind, scope: URL?) -> Candidate? {
    let path = item.path
    // Equal to its canonical form means no link anywhere along the path.
    guard path.hasPrefix("/"), Self.canonical(path) == path, !overlapsExclusion(path),
      !path.unicodeScalars.contains(where: {
        CharacterSet.controlCharacters.contains($0) && ![0x200c, 0x200d].contains($0.value)
          || (0x202a...0x202e).contains($0.value) || (0x2066...0x2069).contains($0.value)
      })
    else { return nil }
    if kind == .cleanup {
      guard allowsCleanup(path) else { return nil }
    } else {
      guard let scope, allowsFound(path, in: scope) else { return nil }
    }
    var s = stat()
    guard lstat(path, &s) == 0, s.st_uid == getuid(),
      s.st_flags & UInt32(UF_IMMUTABLE | UF_APPEND) == 0
    else { return nil }
    let folder = s.st_mode & S_IFMT == S_IFDIR
    if folder {
      guard kind == .cleanup || kind == .emptyFolder && isEmptyTree(path) else { return nil }
    } else {
      guard s.st_mode & S_IFMT == S_IFREG, s.st_nlink == 1, kind != .emptyFolder else { return nil }
    }
    return Candidate(
      url: URL(fileURLWithPath: path, isDirectory: folder), kind: kind,
      device: UInt64(bitPattern: Int64(s.st_dev)), inode: s.st_ino,
      bytes: folder ? item.bytes : UInt64(s.st_size),
      modified: Date(
        timeIntervalSince1970: Double(s.st_mtimespec.tv_sec) + Double(s.st_mtimespec.tv_nsec) / 1e9),
      changed: Int64(s.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(s.st_ctimespec.tv_nsec),
      isFolder: folder, group: item.group, scope: scope)
  }

  func review(_ suggestions: [Suggestion], kind: Candidate.Kind, scope: URL?) throws -> Scan {
    var scan = Scan()
    var found: [String: Candidate] = [:]
    for item in suggestions {
      try Task.checkCancellation()
      if let file = inspect(item, kind: kind, scope: scope) {
        found[file.url.path] = file
      } else {
        scan.skipped += 1
      }
    }
    scan.files = found.values.filter { file in
      // A folder already covers what is inside it. Listing both would count twice.
      var parent = (file.url.path as NSString).deletingLastPathComponent
      while parent.count > 1 {
        if found[parent]?.isFolder == true { return false }
        parent = (parent as NSString).deletingLastPathComponent
      }
      return true
    }
    if kind.keepsOne {
      if let scope {
        var projects = Projects(scope: scope, home: home)
        let groups = Dictionary(grouping: scan.files, by: \.group)
        scan.files.removeAll { groups[$0.group]!.count > 1 && projects.hold($0.url) }
        scan.projects = projects.found.count
      }
      let groups = Dictionary(grouping: scan.files, by: \.group)
      scan.files.removeAll { groups[$0.group]!.count < 2 }
    }
    scan.files.sort { ($1.bytes, $0.url.path) < ($0.bytes, $1.url.path) }
    return scan
  }

  // The same item as seen now, for comparison with what was reviewed.
  func current(_ file: Candidate) -> Candidate? {
    Candidate.Kind.quick.contains(file.kind)
      ? inspect(file.url, kind: file.kind)
      : inspect(
        Suggestion(path: file.url.path, group: file.group, bytes: file.bytes), kind: file.kind,
        scope: file.scope)
  }

  func scan(
    only: Set<Candidate.Kind> = Candidate.Kind.quick, limit: Int = 10000,
    progress: @Sendable (Candidate.Kind, Int) -> Void = { _, _ in }
  ) throws -> Scan {
    var visited = 0
    var report = Scan()
    for (kind, root) in roots
    where only.contains(kind) && FileManager.default.fileExists(atPath: root.path) {
      progress(kind, visited)
      guard root.resolvingSymlinksInPath().path == root.path else {
        report.issues.append(.init(root: kind, path: root.path, reason: .link))
        continue
      }
      var opts: FileManager.DirectoryEnumerationOptions = [
        .skipsHiddenFiles, .skipsPackageDescendants,
      ]
      if kind == .installer { opts.insert(.skipsSubdirectoryDescendants) }
      var errors: [Scan.Issue] = []
      guard
        let entries = FileManager.default.enumerator(
          at: root, includingPropertiesForKeys: [.isDirectoryKey], options: opts,
          errorHandler: { url, error in
            let e = error as NSError
            let denied =
              (e.domain == NSCocoaErrorDomain && e.code == NSFileReadNoPermissionError)
              || (e.domain == NSPOSIXErrorDomain && [1, 13].contains(e.code))
            if errors.count < 40 {
              errors.append(.init(root: kind, path: url.path, reason: denied ? .permission : .read))
            }
            return true
          })
      else {
        report.issues.append(.init(root: kind, path: root.path, reason: .read))
        continue
      }
      for case let url as URL in entries {
        try Task.checkCancellation()
        visited += 1
        if visited % 512 == 0 { progress(kind, visited) }
        // Looking inside Apple's own caches makes macOS ask about music and other private data.
        // They are not ours to clean, and the full scan covers the safe ones.
        if kind == .cache, url.lastPathComponent.hasPrefix("com.apple."),
          url.deletingLastPathComponent().lastPathComponent == "Caches"
        {
          entries.skipDescendants()
          continue
        }
        if excluded.contains(where: { $0.path == url.path }) {
          entries.skipDescendants()
          continue
        }
        if let file = inspect(url, kind: kind) { report.files.append(file) }
        if report.files.count >= limit {
          report.issues.append(.init(root: kind, path: root.path, reason: .limit))
          break
        }
      }
      report.issues += errors
    }
    report.files.sort { $0.bytes > $1.bytes }
    return report
  }

  struct Outcome: Sendable {
    enum Reason: Sendable, Equatable {
      case changed, permission
      case other(String)
    }
    struct Failed: Sendable {
      let file: Candidate
      let reason: Reason
    }
    var moved: [Candidate] = []
    var failed: [Failed] = []
  }

  // `listed` is everything shown in the review, used to guarantee that one copy stays.
  // Nothing moves if any reviewed file changed. After that each file stands alone:
  // one failure is reported and the remaining approved files still move.
  func apply(
    _ plan: [Candidate], listed: [Candidate] = [], move: (URL) throws -> Void
  ) throws -> Outcome {
    guard Set(plan.map(\.id)).count == plan.count else { throw Failure.verification }
    let planned = Set(plan.map(\.id))
    let kept = Dictionary(
      grouping: listed.filter { $0.kind.keepsOne && !planned.contains($0.id) }, by: \.group)
    for file in plan where file.kind.keepsOne {
      guard kept[file.group]?.contains(where: { current($0)?.sameFile(as: $0) == true }) == true
      else {
        throw Failure.lastCopy(file.url.lastPathComponent)
      }
    }
    let changed = plan.filter { current($0) != $0 }
    guard changed.isEmpty else { throw Failure.changed(changed.map(\.url.lastPathComponent)) }
    var outcome = Outcome()
    for file in plan {
      guard current(file) == file else {
        outcome.failed.append(.init(file: file, reason: .changed))
        continue
      }
      // Exact duplicates are compared byte by byte with a copy that stays.
      if file.kind == .duplicate,
        kept[file.group]?.contains(where: {
          current($0)?.sameFile(as: $0) == true
            && FileManager.default.contentsEqual(atPath: $0.url.path, andPath: file.url.path)
        }) != true
      {
        outcome.failed.append(.init(file: file, reason: .changed))
        continue
      }
      do {
        try move(file.url)
        outcome.moved.append(file)
      } catch {
        let code = (error as? CocoaError)?.code
        let denied = code == .fileWriteNoPermission || code == .fileReadNoPermission
        outcome.failed.append(
          .init(file: file, reason: denied ? .permission : .other(error.localizedDescription)))
      }
    }
    return outcome
  }
}

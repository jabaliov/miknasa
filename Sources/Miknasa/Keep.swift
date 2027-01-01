import AppKit

// What Miknasa keeps between two openings: the last scan, and which files it moved to the
// Trash. Both hold file names, so they stay in a private folder on this Mac.
enum Keep {
  static let soon: TimeInterval = 86_400
  static let limit: TimeInterval = 7 * 86_400
  static var folder: URL {
    #if DEBUG
      // Tests must never leave their sample files in the real app's list.
      if NSClassFromString("XCTestCase") != nil {
        return FileManager.default.temporaryDirectory.appendingPathComponent("MiknasaTests")
      }
    #endif
    return Engine.mole.root.deletingLastPathComponent()
  }
  static func read<T: Decodable>(_ type: T.Type, _ name: String, in folder: URL) -> T? {
    guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }
  // The app and an assistant session may change the same file at the same moment.
  static func locked<T>(_ folder: URL, _ work: () -> T) -> T {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let lock = open(
      folder.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    if lock >= 0 { flock(lock, LOCK_EX) }
    defer { if lock >= 0 { close(lock) } }
    return work()
  }
  static func write(_ value: some Encodable, _ name: String, in folder: URL) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    let file = folder.appendingPathComponent(name)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? data.write(to: file, options: .atomic)
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }
}

// How much was cleaned: the full size of items deleted from the Trash for good. Copies that
// share storage on the disk count in full, so the words say cleaned, not saved.
// Two numbers, with no names, dates or places.
struct Saved: Codable, Equatable, Sendable {
  var bytes: UInt64 = 0
  var count = 0
  static let name = "Saved.json"
  // Small amounts are not worth a place on the page.
  var worthShowing: Bool { bytes >= 1_000_000 }
  static func load(in folder: URL = Keep.folder) -> Saved {
    Keep.read(Saved.self, name, in: folder) ?? Saved()
  }
  static func forget(in folder: URL = Keep.folder) {
    try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
  }
  // The round number the last clean up went past, if any.
  func passed(adding last: UInt64) -> UInt64? {
    [1000, 500, 250, 100, 50, 10].map { $0 * 1_000_000_000 }
      .first { bytes >= $0 && bytes - min(last, bytes) < $0 }
  }
}

// The last clean up scan. A saved list is never permission: every item is checked again
// before it is confirmed, and once more before it moves.
enum LastScan {
  static let name = "LastScan.json"
  static func save(_ scan: Scan?, in folder: URL = Keep.folder) {
    if let scan, !scan.files.isEmpty {
      Keep.write(scan, name, in: folder)
    } else {
      try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }
  }
  static func load(in folder: URL = Keep.folder, now: Date = Date()) -> Scan? {
    guard var scan = Keep.read(Scan.self, name, in: folder) else { return nil }
    let age = now.timeIntervalSince(scan.date)
    guard age < Keep.limit, age > -60 else {
      save(nil, in: folder)
      return nil
    }
    scan.files.removeAll { $0.kind != .cleanup && !Candidate.Kind.quick.contains($0.kind) }
    return scan.files.isEmpty ? nil : scan
  }
}

// What is still in the Trash. macOS lets an app read inside the Trash only with Full Disk
// Access. Without it, the number of items and the files Miknasa moved itself are still known.
struct TrashBin: Equatable, Sendable {
  struct Moved: Codable, Equatable, Sendable {
    let path: String
    let inode, bytes: UInt64
  }
  var count = 0
  var bytes: UInt64 = 0
  // False when `bytes` covers only what Miknasa moved.
  var whole = false
  var ours: UInt64 = 0

  static let name = "Trashed.json"
  static var folder: URL {
    #if DEBUG
      if let sandbox = Sandbox.folder { return sandbox.appendingPathComponent("Trash") }
    #endif
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
  }
  static func item(_ path: String) -> stat? {
    var s = stat()
    return lstat(path, &s) == 0 ? s : nil
  }

  // Worth a reminder: a size that matters, many items, or any item on a nearly full disk.
  func matters(full: Bool) -> Bool {
    bytes >= 1_000_000 || !whole && count >= (full ? 1 : 20)
  }

  // Moves one item and says where it went, so its space can be followed until it is returned.
  static func move(_ url: URL) throws -> URL? {
    #if DEBUG
      if Sandbox.folder != nil {
        if Sandbox.denies(url.path) { throw CocoaError(.fileWriteNoPermission) }
        let place = folder.appendingPathComponent(UUID().uuidString + " " + url.lastPathComponent)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: place)
        return place
      }
    #endif
    // Installed for all users. Only Finder can ask for the password that moves it.
    if let owner = item(url.path)?.st_uid, owner != getuid() {
      throw CocoaError(.fileWriteNoPermission)
    }
    var place: NSURL?
    try FileManager.default.trashItem(at: url, resultingItemURL: &place)
    return place as URL?
  }
  // Samples never reach the real Finder.
  static func ask(_ urls: [URL]) -> Finder.Reply {
    #if DEBUG
      if Sandbox.folder != nil { return Sandbox.denies("finder") ? .refused : .asked }
    #endif
    return Finder.trash(urls)
  }
  static func remember(_ places: [(URL, UInt64)], in folder: URL = Keep.folder) {
    let new = places.compactMap { url, bytes in
      item(url.path).map { Moved(path: url.path, inode: $0.st_ino, bytes: bytes) }
    }
    guard !new.isEmpty else { return }
    Keep.locked(folder) {
      Keep.write((Keep.read([Moved].self, name, in: folder) ?? []) + new, name, in: folder)
    }
  }
  enum Fate { case here, gone, elsewhere, unknown }
  // Leaving the Trash is not enough: a file that was put back keeps its number on the disk, and
  // macOS still finds it by that number. Only a number that no longer exists was deleted.
  static func fate(_ moved: Moved) -> Fate {
    if item(moved.path)?.st_ino == moved.inode { return .here }
    var place = URL(fileURLWithPath: moved.path).deletingLastPathComponent()
    while item(place.path) == nil, place.path != "/" { place.deleteLastPathComponent() }
    // The disk it was on is not connected now.
    guard place.path != "/Volumes", let disk = item(place.path) else { return .unknown }
    // Some disks cannot find files by number. Nothing is counted there.
    guard item("/.vol/\(disk.st_dev)/\(disk.st_ino)") != nil else { return .elsewhere }
    if item("/.vol/\(disk.st_dev)/\(moved.inode)") != nil { return .elsewhere }
    return errno == ENOENT ? .gone : .elsewhere
  }
  // Counts what was deleted for good, once, and returns what is still in the Trash.
  static func settle(in folder: URL = Keep.folder) -> [Moved] {
    Keep.locked(folder) {
      let all = Keep.read([Moved].self, name, in: folder) ?? []
      let known = all.map { ($0, fate($0)) }
      let kept = known.filter { $0.1 == .here || $0.1 == .unknown }.map(\.0)
      if kept.isEmpty {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
      } else if kept.count != all.count {
        Keep.write(kept, name, in: folder)
      }
      let gone = known.filter { $0.1 == .gone }
      if !gone.isEmpty {
        var saved = Saved.load(in: folder)
        saved.count += gone.count
        saved.bytes += gone.reduce(0) { $0 + $1.0.bytes }
        Keep.write(saved, Saved.name, in: folder)
      }
      return known.filter { $0.1 == .here }.map(\.0)
    }
  }
  static func look(_ trash: URL = TrashBin.folder, kept: URL = Keep.folder) -> TrashBin {
    var bin = TrashBin()
    bin.ours = settle(in: kept).reduce(0) { $0 + $1.bytes }
    bin.bytes = bin.ours
    // A folder has one link for itself, one for its parent and, on APFS, one for each item.
    if let s = item(trash.path) {
      let hidden = item(trash.path + "/.DS_Store") == nil ? 0 : 1
      bin.count = max(0, Int(s.st_nlink) - 2 - hidden)
    }
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: trash.path) else {
      return bin
    }
    bin.whole = true
    bin.count = names.count { $0 != ".DS_Store" }
    var size: UInt64 = 0
    let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
    let walker = FileManager.default.enumerator(
      at: trash, includingPropertiesForKeys: Array(keys), options: [],
      errorHandler: { _, _ in true }
    )
    while let url = walker?.nextObject() as? URL {
      if Task.isCancelled { break }
      size += UInt64((try? url.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
    }
    // Files from another disk sit in that disk's own Trash.
    bin.bytes = max(size, bin.ours)
    return bin
  }
}

extension FilePolicy {
  // Brings a list from an earlier scan up to date before it is shown for approval. Caches and
  // logs change all the time, so they are listed as they are now. Anything else that changed,
  // and anything gone or no longer allowed, is left out.
  func ready(_ plan: [Candidate]) -> [Candidate] {
    plan.compactMap { file in
      guard let now = current(file) else { return nil }
      return now == file || now.sameFile(as: file)
        // An app's own folders change while it runs. They are still the folders that were shown.
        || [.app, .leftover].contains(file.kind) && now.inode == file.inode
          && now.device == file.device
        || file.scope == nil && file.bucket.recommended && now.isFolder == file.isFolder ? now : nil
    }
  }
  // The same for copies of one file. The copies that stay are looked at too: when none of them
  // is left, that group waits for a new search and the others can still go.
  func ready(_ plan: [Candidate], listed: [Candidate]) -> (plan: [Candidate], stays: [Candidate]) {
    let planned = Set(plan.map(\.id))
    let groups = Set(plan.filter(\.kind.keepsOne).map(\.group))
    let stays = ready(
      listed.filter {
        $0.kind.keepsOne && groups.contains($0.group) && !planned.contains($0.id)
      })
    let safe = Set(stays.map(\.group))
    return (ready(plan).filter { !$0.kind.keepsOne || safe.contains($0.group) }, stays)
  }
}

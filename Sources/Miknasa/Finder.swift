import AppKit

// For items macOS does not let Miknasa move. Finder makes the same move to the Trash as by hand,
// and macOS asks for an administrator's password if one is needed. Miknasa never sees it.
enum Finder {
  enum Reply: Sendable, Equatable {
    case asked
    // The person did not let Miknasa use Finder.
    case refused
  }

  // Waits while macOS shows its questions, so never call it on the main thread.
  // Finder's own answer is not trusted. The caller looks at each item afterwards.
  static func trash(_ urls: [URL]) -> Reply {
    let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
    let allowed = AEDeterminePermissionToAutomateTarget(
      finder.aeDesc, typeWildCard, typeWildCard, true)
    guard allowed != OSStatus(errAEEventNotPermitted) else { return .refused }
    let event = NSAppleEventDescriptor(
      eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEDelete),
      targetDescriptor: finder, returnID: -1,
      transactionID: 0)
    // Files travel as values, never as text in a script.
    let list = NSAppleEventDescriptor.list()
    for url in urls { list.insert(NSAppleEventDescriptor(fileURL: url), at: 0) }
    event.setParam(list, forKeyword: keyDirectObject)
    // Long enough to type a password.
    _ = try? event.sendEvent(options: [.waitForReply, .canInteract], timeout: 300)
    return .asked
  }

  // Where a file is now, found by its number on the disk.
  static func place(_ file: stat) -> URL? {
    var disk = statfs()
    guard statfs(TrashBin.folder.path, &disk) == 0, disk.f_fsid.val.0 == file.st_dev else {
      return nil
    }
    var path = [CChar](repeating: 0, count: Int(PATH_MAX))
    guard fsgetpath(&path, path.count, &disk.f_fsid, file.st_ino) > 0 else { return nil }
    return URL(fileURLWithPath: String(cString: path))
  }
}

// Files of a removed app that macOS kept in place. They are remembered, because the permission
// that frees them takes effect only after Miknasa is opened again.
struct Unfinished: Codable, Equatable, Sendable {
  let app: InstalledApp
  var files: [Candidate]
  static let name = "Unfinished.json"
  // Set while the person is away in System Settings.
  static let back = "finishAfterReopen"
  var bytes: UInt64 { files.reduce(0) { $0 + $1.bytes } }
  static func save(_ all: [Unfinished], in folder: URL = Keep.folder) {
    let left = all.filter { !$0.files.isEmpty }
    if left.isEmpty {
      try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    } else {
      Keep.write(left, name, in: folder)
    }
  }
  // A saved list is never permission: each file passes the policy again, and nothing is offered
  // once the app is back.
  static func load(_ policy: FilePolicy, in folder: URL = Keep.folder) -> [Unfinished] {
    (Keep.read([Unfinished].self, name, in: folder) ?? []).compactMap { saved in
      guard TrashBin.item(saved.app.url.path) == nil else { return nil }
      var left = saved
      left.files = saved.files.compactMap { old in
        guard old.kind == .leftover, old.scope == saved.app.url, let now = policy.current(old),
          now.inode == old.inode, now.device == old.device
        else { return nil }
        return now
      }
      return left.files.isEmpty ? nil : left
    }
  }
}

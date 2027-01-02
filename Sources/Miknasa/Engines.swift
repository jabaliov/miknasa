import CryptoKit
import Foundation

enum Failure: Error {
  case verification, missing, command, unsupported
  case timeout(folder: Bool)
  case changed([String])
  case lastCopy(String)
  case protectedFolder, busy, network, spotlight
  case denied(URL)
}

// A helper plus everything it started. Engines are shell scripts with many children,
// so stopping only the parent would leave scans running.
struct ProcessTree {
  private struct Member: Hashable {
    let pid: pid_t
    let started: UInt64
  }
  let root: pid_t

  private static func member(_ pid: pid_t) -> Member? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
    return Member(
      pid: pid, started: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec)
  }
  private static func list(_ type: UInt32, _ id: pid_t) -> [pid_t] {
    var pids = [pid_t](repeating: 0, count: 4096)
    let bytes = proc_listpids(
      type, UInt32(id), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    return pids.prefix(max(0, Int(bytes)) / MemoryLayout<pid_t>.size).filter { $0 > 1 }
  }
  private func members() -> Set<Member> {
    var seen: Set<pid_t> = [root]
    // The group also finds children whose parent already exited. Never our own group.
    if getpgid(root) == root { seen.formUnion(Self.list(UInt32(PROC_PGRP_ONLY), root)) }
    var queue = Array(seen)
    while let pid = queue.popLast() {
      for child in Self.list(UInt32(PROC_PPID_ONLY), pid) where seen.insert(child).inserted {
        queue.append(child)
      }
    }
    seen.remove(getpid())
    return Set(seen.compactMap(Self.member))
  }
  func stop(grace: TimeInterval = 2) {
    var targets = members()
    for target in targets { kill(target.pid, SIGTERM) }
    let deadline = Date().addingTimeInterval(grace)
    while Date() < deadline {
      targets.formUnion(members())
      if !targets.contains(where: { Self.member($0.pid) == $0 }) { return }
      Thread.sleep(forTimeInterval: 0.05)
    }
    // The start time guards against a reused process number.
    for target in targets where Self.member(target.pid) == target { kill(target.pid, SIGKILL) }
  }
}

struct Runner {
  // Helpers still working, so that quitting the app does not leave a scan behind.
  private static let lock = NSLock()
  nonisolated(unsafe) private static var active: Set<pid_t> = []
  static func stopAll() {
    let roots = lock.withLock { active }
    for root in roots { ProcessTree(root: root).stop(grace: 0.5) }
  }

  // No shell. A private, bounded capture avoids blocking on a full output pipe.
  static func run(
    _ exe: URL, _ args: [String], codes: Set<Int32> = [0], seconds: TimeInterval = 180,
    home: URL? = nil, watch: ((String) -> Void)? = nil
  ) throws -> String {
    try Task.checkCancellation()
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(
      at: tmp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: tmp) }
    let url = tmp.appendingPathComponent("output")
    try Data().write(to: url)
    let fd = try FileHandle(forWritingTo: url)
    defer { try? fd.close() }
    let p = Process()
    p.executableURL = exe
    p.arguments = args
    p.currentDirectoryURL = tmp
    p.environment = [
      "HOME": (home ?? fm.homeDirectoryForCurrentUser).path,
      "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
      "LANG": "en_US.UTF-8", "TMPDIR": tmp.path + "/", "NO_COLOR": "1", "MO_NO_AUTO_UPDATE": "1",
      "MOLE_NO_AUTO_UPDATE": "1", "TERM": "dumb", "USER": NSUserName(),
    ]
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = fd
    let terminal = watch == nil ? nil : Terminal()
    if terminal != nil { p.environment?["TERM"] = "xterm-256color" }
    p.standardError = terminal?.inside ?? FileHandle.nullDevice
    try p.run()
    let pid = p.processIdentifier
    lock.withLock { _ = active.insert(pid) }
    defer { lock.withLock { _ = active.remove(pid) } }
    let start = Date()
    while p.isRunning {
      if Task.isCancelled || Date().timeIntervalSince(start) > seconds
        || fd.offsetInFile > 8_000_000
      {
        ProcessTree(root: pid).stop()
        throw Task.isCancelled ? CancellationError() as Error : Failure.timeout(folder: false)
      }
      if let terminal {
        let text = terminal.read()
        if !text.isEmpty {
          watch?(text)
          // Comes back as soon as there is more, so the tool never waits for room.
          terminal.wait()
          continue
        }
      }
      Thread.sleep(forTimeInterval: 0.06)
    }
    guard codes.contains(p.terminationStatus) else { throw Failure.command }
    return String(decoding: try Data(contentsOf: url).prefix(8_000_000), as: UTF8.self)
  }
}

enum Engine: String, CaseIterable, Identifiable, Sendable {
  case mole = "Mole"
  case cz = "Czkawka"
  var id: String { rawValue }
  var binary: String { self == .mole ? "mole" : "czkawka_cli" }
  var project: String { self == .mole ? "tw93/Mole" : "qarmin/czkawka" }
  var root: URL {
    #if DEBUG
      if let sandbox = Sandbox.folder { return sandbox.appendingPathComponent("Engines") }
    #endif
    return URL.applicationSupportDirectory.appendingPathComponent("Miknasa/Engines")
  }
  var local: URL { root.appendingPathComponent(rawValue).appendingPathComponent(binary) }
  var executable: URL? {
    let fm = FileManager.default
    if fm.isExecutableFile(atPath: local.path), local.resolvingSymlinksInPath().path == local.path {
      return local
    }
    #if DEBUG
      // Lets the sample copy behave like a Mac where nothing is installed yet.
      if let sandbox = Sandbox.folder,
        fm.fileExists(atPath: sandbox.appendingPathComponent("NoHomebrew").path)
      {
        return nil
      }
    #endif
    for base in ["/opt/homebrew", "/usr/local"] {
      let path = URL(fileURLWithPath: base + "/bin/" + binary).resolvingSymlinksInPath()
      if path.path.hasPrefix(base + "/Cellar/" + (self == .mole ? "mole/" : "czkawka/")),
        fm.isExecutableFile(atPath: path.path)
      {
        return path
      }
    }
    return nil
  }
  func installedVersion() throws -> String {
    guard let exe = executable else { throw Failure.missing }
    if exe == local { try Receipt.validate(exe.deletingLastPathComponent()) }
    return try Self.version(of: exe)
  }
  static func version(of exe: URL) throws -> String {
    let words = try Runner.run(exe, ["--version"], seconds: 15).split(
      whereSeparator: \.isWhitespace)
    guard let found = words.lazy.compactMap({ Version(String($0)) }).first else {
      throw Failure.unsupported
    }
    return found.description
  }
  func verified() throws -> URL {
    guard let exe = executable else { throw Failure.missing }
    guard accepts(try installedVersion()) else { throw Failure.unsupported }
    return exe
  }
}

#if DEBUG
  // The QA bundle keeps sample files, engines and lists beside itself.
  enum Sandbox {
    static let folder: URL? =
      Bundle.main.bundleIdentifier?.hasPrefix("io.github.jabaliov.Miknasa.qa") == true
      ? Bundle.main.bundleURL.deletingLastPathComponent() : nil
    // Plays a refusal by macOS for sample paths that contain one of these words.
    static func denies(_ text: String) -> Bool {
      (ProcessInfo.processInfo.environment["MIKNASA_DENY"] ?? "").split(separator: ",")
        .contains { text.contains($0) }
    }
  }
#endif

struct Installer: Sendable {
  let root: URL
  static func check(_ file: URL, _ sum: String) throws {
    let digest = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe))
    guard digest.map({ String(format: "%02x", $0) }).joined() == sum else {
      throw Failure.verification
    }
  }
  // Downloads, checks and tries a release in a private folder before touching the working copy.
  func install(_ engine: Engine, release: Release? = nil, fixture: URL? = nil) async throws {
    let release = release ?? engine.pinned
    #if !arch(arm64)
      throw Failure.unsupported
    #else
      let fm = FileManager.default
      try fm.createDirectory(at: root, withIntermediateDirectories: true)
      guard root.resolvingSymlinksInPath().path == root.path else { throw Failure.verification }
      let stage = root.appendingPathComponent(UUID().uuidString)
      try fm.createDirectory(
        at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      defer { try? fm.removeItem(at: stage) }
      func fetch(_ item: Release.Asset) async throws -> URL {
        let name = item.name
        let file = stage.appendingPathComponent(name)
        if let fixture {
          try fm.copyItem(at: fixture.appendingPathComponent(name), to: file)
        } else {
          let (tmp, response) = try await URLSession.shared.download(
            from: URL(string: item.address)!)
          guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https"
          else { throw Failure.verification }
          try fm.moveItem(at: tmp, to: file)
        }
        try Self.check(file, item.sha)
        try Task.checkCancellation()
        return file
      }
      let folder = stage.appendingPathComponent("package")
      try fm.createDirectory(at: folder, withIntermediateDirectories: false)
      let exe = folder.appendingPathComponent(engine.binary)
      if engine == .cz {
        let file = try await fetch(release.assets[0])
        try fm.moveItem(at: file, to: exe)
      } else {
        let src = try await fetch(release.assets[0])
        let bins = try await fetch(release.assets[1])
        let tar = URL(fileURLWithPath: "/usr/bin/tar")
        let source = "Mole-\(release.version)/"
        // Only unpack these reviewed entries from exact pinned archives, never an install script.
        _ = try Runner.run(
          tar,
          [
            "-xzf", src.path, "-C", folder.path, "--strip-components", "1", source + "mole",
            source + "bin", source + "lib", source + "LICENSE",
          ])
        for part in ["analyze", "status"] {
          let name = part + "-darwin-arm64"
          _ = try Runner.run(tar, ["-xzf", bins.path, "-C", stage.path, name])
          let target = folder.appendingPathComponent("bin/" + part + "-go")
          try fm.moveItem(at: stage.appendingPathComponent(name), to: target)
          try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
        }
      }
      try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)
      guard try Engine.version(of: exe) == release.version else { throw Failure.verification }
      try Self.tryOut(engine, exe, in: stage)
      try Task.checkCancellation()
      let receipt = try Receipt.inventory(folder)
      try JSONEncoder().encode(receipt).write(to: folder.appendingPathComponent(".receipt.json"))
      try EngineLock.exclusive(root) { try activate(engine, folder) }
    #endif
  }

  // A new release must still speak the formats this app reads.
  static func tryOut(_ engine: Engine, _ exe: URL, in stage: URL) throws {
    let fm = FileManager.default
    let sample = stage.appendingPathComponent("sample")
    try fm.createDirectory(at: sample, withIntermediateDirectories: false)
    for name in ["one.txt", "two.txt"] {
      try Data(repeating: 42, count: 20_000).write(to: sample.appendingPathComponent(name))
    }
    do {
      if engine == .mole {
        let report = try Report.decode(
          .analyze, sample, Runner.run(exe, ["analyze", "--json", sample.path], seconds: 60))
        guard case .disk(let disk) = report.content, disk.entries.count == 2 else {
          throw Failure.unsupported
        }
        _ = try Report.decode(.status, nil, Runner.run(exe, ["status", "--json"], seconds: 60))
      } else {
        let output = stage.appendingPathComponent("sample.json")
        _ = try Runner.run(
          exe, ["dup", "-d", sample.path, "-N", "-M", "-W", "-H", "-C", output.path], seconds: 60)
        guard try CzkawkaList.parse(Data(contentsOf: output)).count == 2 else {
          throw Failure.unsupported
        }
      }
    } catch is CancellationError {
      throw CancellationError()
    } catch { throw Failure.unsupported }
  }

  func previous(_ engine: Engine) -> URL {
    root.appendingPathComponent(engine.rawValue + ".previous")
  }
  private func owned(_ folder: URL) -> Bool {
    FileManager.default.fileExists(atPath: folder.appendingPathComponent(".receipt.json").path)
      && folder.resolvingSymlinksInPath().path == folder.path
  }
  private func activate(_ engine: Engine, _ folder: URL) throws {
    let fm = FileManager.default
    let final = root.appendingPathComponent(engine.rawValue)
    let old = previous(engine)
    guard fm.fileExists(atPath: final.path) else { return try fm.moveItem(at: folder, to: final) }
    guard owned(final) else { throw Failure.verification }
    // A damaged copy is replaced but not kept as something to go back to.
    guard (try? Receipt.validate(final)) != nil else {
      _ = try fm.replaceItemAt(final, withItemAt: folder)
      return
    }
    if fm.fileExists(atPath: old.path) {
      guard owned(old) else { throw Failure.verification }
      try fm.removeItem(at: old)
    }
    try fm.moveItem(at: final, to: old)
    do { try fm.moveItem(at: folder, to: final) } catch {
      try? fm.moveItem(at: old, to: final)
      throw error
    }
  }
  // Swaps the current and previous copies, so going back can itself be undone.
  func goBack(_ engine: Engine) throws {
    try EngineLock.exclusive(root) {
      let fm = FileManager.default
      let final = root.appendingPathComponent(engine.rawValue)
      let old = previous(engine)
      guard owned(old), owned(final) else { throw Failure.verification }
      try Receipt.validate(old)
      let parked = root.appendingPathComponent(UUID().uuidString)
      try fm.moveItem(at: final, to: parked)
      do { try fm.moveItem(at: old, to: final) } catch {
        try? fm.moveItem(at: parked, to: final)
        throw error
      }
      try fm.moveItem(at: parked, to: old)
    }
  }
}

// Detect damaged installations before running any managed helper.
struct Receipt: Codable, Equatable {
  let files: [String: String]
  static func inventory(_ root: URL) throws -> Receipt {
    var entries: [String: String] = [:]
    guard
      let walker = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey])
    else { throw Failure.verification }
    for case let file as URL in walker {
      let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
      guard values.isSymbolicLink != true else { throw Failure.verification }
      let relative = String(
        file.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
      guard values.isRegularFile == true, relative != ".receipt.json", relative != ".DS_Store"
      else { continue }
      let hash = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe))
      entries[relative] = Data(hash).base64EncodedString()
    }
    return Receipt(files: entries)
  }
  static func validate(_ root: URL) throws {
    let old = try JSONDecoder().decode(
      Receipt.self, from: Data(contentsOf: root.appendingPathComponent(".receipt.json")))
    guard try old == inventory(root) else { throw Failure.verification }
  }
}

import Foundation

struct Version: Comparable, CustomStringConvertible, Sendable {
  let parts: [Int]
  init?(_ text: String) {
    let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
    let numbers = pieces.compactMap { $0.count <= 6 && $0.allSatisfy(\.isASCII) ? Int($0) : nil }
    guard pieces.count == 3, numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }) else { return nil }
    parts = numbers
  }
  var description: String { parts.map(String.init).joined(separator: ".") }
  static func < (a: Version, b: Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
  // Tested release or newer within the same major version.
  func supports(_ tested: Version) -> Bool { parts[0] == tested.parts[0] && self >= tested }
}

struct Release: Sendable, Equatable {
  struct Asset: Sendable, Equatable {
    let name: String
    let address: String
    let sha: String
  }
  let engine: Engine
  let version: String
  let assets: [Asset]

  // Addresses are built here. Nothing from a server response is ever used as a location.
  static func make(_ engine: Engine, _ version: String, sums: [String]) -> Release {
    let base = "https://github.com/" + engine.project
    let assets: [Asset] =
      switch engine {
      case .mole:
        [
          Asset(
            name: "mole.tgz", address: base + "/archive/refs/tags/V\(version).tar.gz", sha: sums[0]),
          Asset(
            name: "bin.tgz",
            address: base + "/releases/download/V\(version)/binaries-darwin-arm64.tar.gz",
            sha: sums[1]),
        ]
      case .cz:
        [
          Asset(
            name: "cz", address: base + "/releases/download/\(version)/mac_czkawka_cli_arm64",
            sha: sums[0])
        ]
      }
    return Release(engine: engine, version: version, assets: assets)
  }
}

extension Engine {
  // Shipped with the app and covered by its tests.
  var pinned: Release {
    switch self {
    case .mole:
      .make(
        self, "1.78.0",
        sums: [
          "8dbf6321e74842f24182c0e9d161e84a2790640a0a7e27caa0860b30c9c50351",
          "fcabd3f133f516fb58df8cc2eb1f680952e9c8455dd89ef73a91450d2b2ccb0a",
        ])
    case .cz:
      .make(
        self, "12.0.2", sums: ["3362df5776b209b6365482768bc960e5a853f1b554787954c4a4c64e90bc2c75"])
    }
  }
  func accepts(_ version: String?) -> Bool {
    guard let found = version.flatMap(Version.init), let tested = Version(pinned.version) else {
      return false
    }
    return found.supports(tested)
  }
}

enum EngineUpdates {
  static func sha(_ text: String?) -> String? {
    guard let text = text?.lowercased(), text.count == 64, text.allSatisfy(\.isHexDigit) else {
      return nil
    }
    return text
  }

  // Returns nil when the release cannot be verified yet or needs a newer Miknasa.
  // Mole has no published digest for its scripts, so Homebrew's independent one is required.
  static func release(_ engine: Engine, github: Data, homebrew: Data?) throws -> Release? {
    struct Latest: Decodable {
      struct Asset: Decodable {
        let name: String
        let digest: String?
      }
      let tag: String
      let draft: Bool
      let prerelease: Bool
      let assets: [Asset]
      enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case draft, prerelease, assets
      }
    }
    struct Formula: Decodable {
      struct Versions: Decodable { let stable: String? }
      struct Source: Decodable {
        let url: String
        let checksum: String?
      }
      let versions: Versions
      let urls: [String: Source]
    }
    let latest = try JSONDecoder().decode(Latest.self, from: github)
    let tag =
      engine == .mole && latest.tag.hasPrefix("V")
      ? String(latest.tag.dropFirst()) : latest.tag
    guard !latest.draft, !latest.prerelease, let version = Version(tag),
      engine.accepts(version.description)
    else { return nil }
    let wanted = engine == .mole ? "binaries-darwin-arm64.tar.gz" : "mac_czkawka_cli_arm64"
    guard let digest = latest.assets.first(where: { $0.name == wanted })?.digest,
      digest.hasPrefix("sha256:"), let sum = sha(String(digest.dropFirst(7)))
    else { return nil }
    guard engine == .mole else { return .make(engine, version.description, sums: [sum]) }
    guard let homebrew else { return nil }
    let formula = try JSONDecoder().decode(Formula.self, from: homebrew)
    guard formula.versions.stable == version.description, let source = formula.urls["stable"],
      let sourceSum = sha(source.checksum)
    else { return nil }
    let release = Release.make(engine, version.description, sums: [sourceSum, sum])
    return source.url == release.assets[0].address ? release : nil
  }

  static func latest(_ engine: Engine) async throws -> Release? {
    func fetch(_ address: String) async throws -> Data {
      var request = URLRequest(url: URL(string: address)!, timeoutInterval: 20)
      request.setValue("Miknasa", forHTTPHeaderField: "User-Agent")
      let (data, response) = try await URLSession.shared.data(for: request)
      guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 8_000_000 else {
        throw Failure.network
      }
      return data
    }
    let github = try await fetch(
      "https://api.github.com/repos/" + engine.project + "/releases/latest")
    let homebrew =
      engine == .mole ? try await fetch("https://formulae.brew.sh/api/formula/mole.json") : nil
    return try release(engine, github: github, homebrew: homebrew)
  }
}

// Engine files must not be swapped while the app or an MCP session is running them.
enum EngineLock {
  private static func open(_ root: URL) throws -> Int32 {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let fd = Darwin.open(
      root.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw Failure.busy }
    return fd
  }
  static func shared<T>(_ root: URL, _ work: () throws -> T) throws -> T {
    try locked(root, LOCK_SH, work)
  }
  static func exclusive<T>(_ root: URL, _ work: () throws -> T) throws -> T {
    try locked(root, LOCK_EX, work)
  }
  private static func locked<T>(_ root: URL, _ mode: Int32, _ work: () throws -> T) throws -> T {
    let fd = try open(root)
    defer { close(fd) }
    let deadline = Date().addingTimeInterval(5)
    while flock(fd, mode | LOCK_NB) != 0 {
      try Task.checkCancellation()
      guard Date() < deadline else { throw Failure.busy }
      Thread.sleep(forTimeInterval: 0.1)
    }
    return try work()
  }
}

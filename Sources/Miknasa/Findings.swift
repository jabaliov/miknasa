import Foundation

// Engines only suggest. Everything here turns their structured output into candidates
// that still have to pass FilePolicy, be selected by the user and be confirmed.

struct Suggestion: Equatable, Sendable {
  let path: String
  let group: String
  var bytes: UInt64 = 0
}

enum MoleList {
  static let header = "# Mole Cleanup Preview"
  // Lines look like `/path/to/item  # 1.2MB, counted under /parent` below `=== Section ===`.
  static func parse(_ text: String) throws -> [Suggestion] {
    let lines = text.components(separatedBy: "\n")
    // The summary is written last, so its absence means an interrupted preview.
    guard lines.first?.hasPrefix(header) == true, lines.contains("# Summary") else {
      throw Failure.unsupported
    }
    var group = ""
    var result: [Suggestion] = []
    for line in lines {
      if line.hasPrefix("=== "), line.hasSuffix(" ==="), line.count > 8 {
        group = String(line.dropFirst(4).dropLast(4))
      } else if line.hasPrefix("/") {
        guard let mark = line.range(of: "  # ", options: .backwards) else { continue }
        result.append(
          Suggestion(
            path: String(line[..<mark.lowerBound]), group: group,
            bytes: size(String(line[mark.upperBound...]))))
      }
    }
    return result
  }
  static func size(_ note: String) -> UInt64 {
    let text = note.prefix { $0 != "," }
    let number = text.prefix { $0.isNumber || $0 == "." }
    guard let value = Double(number), value.isFinite, value < 1e9 else { return 0 }
    let scale: Double =
      switch text.dropFirst(number.count).trimmingCharacters(in: .whitespaces) {
      case "TB": 1e12
      case "GB": 1e9
      case "MB": 1e6
      case "KB": 1e3
      default: 1
      }
    return UInt64((value * scale).rounded())
  }
}

enum CzkawkaList {
  // dup: {size: [[item]]}, image and video: [[item]], big and broken: [item], empty: [path]
  static func parse(_ data: Data) throws -> [Suggestion] {
    var result: [Suggestion] = []
    var groups = 0
    func item(_ value: Any, _ group: String) throws -> Suggestion {
      if let path = value as? String { return Suggestion(path: path, group: group) }
      guard let object = value as? [String: Any], let path = object["path"] as? String else {
        throw Failure.unsupported
      }
      return Suggestion(
        path: path, group: group, bytes: (object["size"] as? NSNumber)?.uint64Value ?? 0)
    }
    func read(_ list: [Any]) throws {
      for value in list {
        if let members = value as? [Any] {
          groups += 1
          for member in members { result.append(try item(member, String(groups))) }
        } else {
          result.append(try item(value, ""))
        }
      }
    }
    switch try JSONSerialization.jsonObject(with: data) {
    case let list as [Any]: try read(list)
    case let table as [String: Any]:
      for key in table.keys.sorted(by: { (UInt64($0) ?? 0) > (UInt64($1) ?? 0) }) {
        guard let list = table[key] as? [Any] else { throw Failure.unsupported }
        try read(list)
      }
    default: throw Failure.unsupported
    }
    return result
  }
}

extension Tool {
  var finds: Candidate.Kind? {
    switch self {
    case .clean: .cleanup
    case .dup: .duplicate
    case .image, .video: .similar
    case .big: .large
    case .empty: .emptyFolder
    case .broken: .broken
    default: nil
    }
  }

  func review(
    _ folder: URL?, policy: FilePolicy, report: @escaping ReportPace = { _ in }
  ) throws -> Scan {
    guard let kind = finds else { throw Failure.unsupported }
    return try EngineLock.shared(engine.root) {
      let exe = try engine.verified()
      let suggestions: [Suggestion]
      var scope: URL?
      do {
        if engine == .mole {
          let list = policy.home.appendingPathComponent(".config/mole/clean-list.txt")
          let started = Date()
          _ = try Runner.run(exe, arguments(nil), seconds: limit, home: policy.home)
          let written =
            try FileManager.default.attributesOfItem(atPath: list.path)[.modificationDate] as? Date
          // Never review a list left behind by an earlier run.
          guard let written, written >= started.addingTimeInterval(-1) else {
            throw Failure.command
          }
          suggestions = try MoleList.parse(String(contentsOf: list, encoding: .utf8))
        } else {
          guard let folder, let real = FilePolicy.canonical(folder.path) else {
            throw Failure.missing
          }
          guard policy.allowsScope(real) else { throw Failure.protectedFolder }
          scope = URL(fileURLWithPath: real)
          let output = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString + ".json")
          defer { try? FileManager.default.removeItem(at: output) }
          _ = try Runner.run(
            exe,
            [rawValue, "-d", real, "-T", "3", "-X", "-N", "-M", "-W", "-C", output.path]
              + policy.excluded.flatMap { ["-e", $0.path] }, seconds: limit,
            watch: { if let pace = Pace.czkawka($0) { report(pace) } })
          suggestions = try CzkawkaList.parse(Data(contentsOf: output))
        }
      } catch Failure.timeout { throw Failure.timeout(folder: folder != nil) }
      var scan = try policy.review(suggestions, kind: kind, scope: scope)
      if self == .broken { scan.files = try Damage.confirmed(scan.files, report: report) }
      scan.source = .engine(self, scope)
      return scan
    }
  }
}

import Foundation

enum Tool: String, CaseIterable, Identifiable, Sendable {
  case clean, uninstall, optimize, purge, installer, slim, analyze, status, history, dup, image,
    big, broken
  case empty = "empty-folders"
  case video, touchid, completion
  var id: String { rawValue }
  var engine: Engine {
    switch self {
    case .dup, .image, .big, .broken, .empty, .video: return .cz
    default: return .mole
    }
  }
  var folder: Bool { engine == .cz || self == .analyze }
  // Whole-Mac previews took up to 171 s on an M1. They can be cancelled at any time.
  var limit: TimeInterval { folder ? 180 : 900 }
  var title: (String, String) {
    switch self {
    case .clean: ("Deep Scan", "الفحص الشامل")
    case .uninstall: ("What an app leaves behind", "ما يتركه تطبيق بعد حذفه")
    case .optimize: ("Maintenance", "الصيانة")
    case .purge: ("Project build files", "ملفات بناء المشاريع")
    case .installer: ("Old installers", "ملفات التثبيت")
    case .slim: ("Intel parts of apps", "أجزاء إنتل في التطبيقات")
    case .analyze: ("Analyze folder", "تحليل مجلد")
    case .status: ("Mac status", "حالة الجهاز")
    case .history: ("Mole history", "سجل Mole")
    case .dup: ("Identical files", "ملفات متطابقة")
    case .image: ("Similar photos", "صور متشابهة")
    case .big: ("Large files", "ملفات كبيرة")
    case .broken: ("Broken files", "ملفات تالفة")
    case .empty: ("Empty folders", "مجلدات فارغة")
    case .video: ("Similar videos · FFmpeg", "فيديوهات متشابهة · FFmpeg")
    case .touchid: ("Touch ID help", "دليل بصمة الإصبع")
    case .completion: ("Shell completion help", "دليل الإكمال التلقائي")
    }
  }
  func arguments(_ url: URL?) throws -> [String] {
    if folder && url == nil { throw Failure.missing }
    switch self {
    case .touchid, .completion: return [rawValue, "--help"]
    case .analyze: return [rawValue, "--json", url!.path]
    case .status, .history: return [rawValue, "--json"]
    case .uninstall:
      guard let url, url.pathExtension == "app" else { throw Failure.missing }
      return [rawValue, "--dry-run", url.path]
    default:
      if engine == .cz { return [rawValue, "-d", url!.path, "-T", "3", "-X"] }
      return [rawValue, "--dry-run"]
    }
  }
  func fetch(_ url: URL?) throws -> Report {
    try EngineLock.shared(engine.root) {
      let exe = try engine.verified()
      do {
        let result = try Runner.run(
          exe, arguments(url), codes: engine == .cz ? [0, 11] : [0], seconds: limit)
        return try Report.decode(self, url, result)
      } catch Failure.timeout { throw Failure.timeout(folder: folder) }
    }
  }
}

struct DiskResult: Decodable, Sendable {
  struct Entry: Decodable, Sendable {
    let name: String
    let path: String
    let size: Int64?
    let isDir: Bool?
    let scanStatus: String?
  }
  let scanStatus: String
  let totalSize: UInt64?
  let entries: [Entry]
  var total: UInt64 { totalSize ?? entries.reduce(0) { $0 + UInt64(max(0, $1.size ?? 0)) } }
}
struct Snapshot: Decodable, Sendable {
  struct Hardware: Decodable, Sendable {
    let model: String?
    let cpuModel: String?
    let totalRam: String?
  }
  struct CPU: Decodable, Sendable { let usage: Double? }
  struct Memory: Decodable, Sendable {
    let usedPercent: Double?
    let pressure: String?
  }
  struct Battery: Decodable, Sendable {
    let percent: Double?
    let capacity: Double?
    let cycleCount: Int?
  }
  let hardware: Hardware?
  let cpu: CPU?
  var memory: Memory?
  var batteries: [Battery]?
  let uptimeSeconds: Int?
  let healthScore: Int?
}
struct Timeline: Decodable, Sendable {
  struct Session: Decodable, Sendable {
    let command: String
    let startedAt: String?
    let items: Int?
    let size: String?
    let failedTasks: Int?
    let actions: [String: Int]?
  }
  struct Deletion: Decodable, Sendable {
    let timestamp: String?
    let status: String?
    let mode: String?
  }
  let sessions: [Session]
  let deletions: [Deletion]?
}
struct Report: Identifiable, Sendable {
  enum Content: Sendable {
    case disk(DiskResult)
    case health(Snapshot)
    case history(Timeline)
    case text(String, Bool)
  }
  let id = UUID()
  let date = Date()
  let tool: Tool
  let url: URL?
  let content: Content
  static func decode(_ tool: Tool, _ url: URL?, _ output: String) throws -> Report {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let data = Data(output.utf8)
    let content: Content
    switch tool {
    case .analyze: content = .disk(try decoder.decode(DiskResult.self, from: data))
    case .history: content = .history(try decoder.decode(Timeline.self, from: data))
    case .status: content = .health(try decoder.decode(Snapshot.self, from: data))
    default:
      let text = String(output.prefix(150000)).replacingOccurrences(
        of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
      content = .text(text, output.count > 150000)
    }
    return Report(tool: tool, url: url, content: content)
  }
}

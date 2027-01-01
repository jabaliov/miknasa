import Foundation

// How far a running task is. Every number is one that was really counted. A total appears only
// when it is known, and a part that cannot be counted shows its time instead.
struct Pace: Equatable, Sendable {
  enum Phase: Int, Sendable { case looking, comparing, known, deep, sizing }
  var phase: Phase
  var done = 0
  var total: Int?
  var found = 0

  // Czkawka draws its progress for a terminal: "Scanning 24156 file" and then
  // "Analyzed full hash of 831/858 files". Anything else is passed over.
  static func czkawka(_ text: String) -> Pace? {
    let plain = text.replacingOccurrences(
      of: "\u{1b}\\[[0-9;?]*[A-Za-z]|[\u{2066}-\u{2069}]", with: "", options: .regularExpression)
    for line in plain.split(whereSeparator: \.isNewline).reversed() {
      if line.contains("hard links") { continue }
      if let m = line.firstMatch(of: /(\d+)\/(\d+) [a-z]/), let done = Int(m.1),
        let total = Int(m.2), total > 0, done <= total
      {
        return Pace(phase: .comparing, done: done, total: total)
      }
      if let m = line.firstMatch(of: /^\s*Scanning [a-z ]*(\d+) [a-z]/), let done = Int(m.1),
        done > 0
      {
        return Pace(phase: .looking, done: done)
      }
    }
    return nil
  }
}
typealias ReportPace = @Sendable (Pace) -> Void

// A terminal nobody sees, because Czkawka shows its progress only to one.
final class Terminal {
  let inside: FileHandle
  private let outside: Int32
  init?() {
    var a: Int32 = -1
    var b: Int32 = -1
    var size = winsize(ws_row: 24, ws_col: 240, ws_xpixel: 0, ws_ypixel: 0)
    guard openpty(&a, &b, nil, nil, &size) == 0 else { return nil }
    _ = fcntl(a, F_SETFL, O_NONBLOCK)
    _ = fcntl(a, F_SETFD, FD_CLOEXEC)
    outside = a
    inside = FileHandle(fileDescriptor: b, closeOnDealloc: true)
  }
  deinit { close(outside) }
  func wait() {
    var item = pollfd(fd: outside, events: Int16(POLLIN), revents: 0)
    _ = poll(&item, 1, 60)
  }
  // Must be called often, or the tool would wait for room to write.
  func read() -> String {
    var all = Data()
    var part = [UInt8](repeating: 0, count: 16_384)
    while all.count < 1_000_000 {
      let n = Darwin.read(outside, &part, part.count)
      guard n > 0 else { break }
      all.append(contentsOf: part[0..<n])
    }
    return String(decoding: all, as: UTF8.self)
  }
}

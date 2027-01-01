import AVFAudio
import CoreText
import ImageIO
import PDFKit
import UniformTypeIdentifiers

// Czkawka lists every file that it could not read, and many of those are fine: a picture with
// the wrong ending, or a kind it does not know. A file is offered only when the Mac's own reader
// for that kind fails too. When there is no reader to ask, the file is left out.
enum Damage: String, Sendable {
  case empty, webPage, unreadable

  static func confirmed(
    _ files: [Candidate], report: ReportPace = { _ in }
  ) throws -> [Candidate] {
    try files.enumerated().compactMap { n, file in
      try Task.checkCancellation()
      report(Pace(phase: .comparing, done: n + 1, total: files.count))
      guard let damage = try autoreleasepool(invoking: { try find(file.url) }) else { return nil }
      var file = file
      // The group travels with the file through every later check.
      file.group = damage.rawValue
      return file
    }
  }

  static func find(_ url: URL) throws -> Damage? {
    guard let opens = reader(url), let handle = try? FileHandle(forReadingFrom: url) else {
      return nil
    }
    defer { try? handle.close() }
    guard let start = try? handle.read(upToCount: 512) ?? Data() else { return nil }
    if start.count < 512, start.allSatisfy({ [0, 9, 10, 13, 32].contains($0) }) { return .empty }
    let text = String(decoding: start, as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines.union(["\u{feff}"])).lowercased()
    if text.hasPrefix("<!doctype html") || text.hasPrefix("<html") { return .webPage }
    return try opens() ? nil : .unreadable
  }

  // The reader for this kind of file, or nil when macOS has none that can be trusted to judge.
  private static func reader(_ url: URL) -> (() throws -> Bool)? {
    let ending = url.pathExtension.lowercased()
    switch ending {
    case "pdf":
      return {
        guard let document = PDFDocument(url: url) else { return false }
        return document.isEncrypted || document.pageCount > 0
      }
    case "zip":
      // 82 means that it needs a password. Either tool is enough.
      return {
        try passes("unzip", ["-P", "", "-tqq", url.path], [0, 1, 81, 82])
          || passes("bsdtar", ["-cf", "/dev/null", "@" + url.path])
      }
    case "gz", "tgz": return { try passes("gzip", ["-t", url.path]) }
    case "bz2", "tbz", "tbz2": return { try passes("bzip2", ["-t", url.path]) }
    case "tar", "txz": return { try passes("bsdtar", ["-tf", url.path]) }
    case "xz" where url.deletingPathExtension().pathExtension.lowercased() == "tar":
      return { try passes("bsdtar", ["-tf", url.path]) }
    case "ttf", "otf", "ttc":
      return {
        (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [Any])?.isEmpty == false
      }
    case "mp3", "m4a", "aac", "wav", "aif", "aiff", "flac":
      return { ((try? AVAudioFile(forReading: url))?.length ?? 0) > 0 }
    default:
      guard let type = UTType(filenameExtension: ending), type.conforms(to: .image),
        !type.conforms(to: .rawImage),
        (CGImageSourceCopyTypeIdentifiers() as? [String])?.contains(type.identifier) == true
      else { return nil }
      return {
        // Making a small copy decodes the picture, whatever its name says it is.
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
        let options =
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
          ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options) != nil
      }
    }
  }

  // Only a clear refusal counts. A tool that is missing or too slow says nothing about the file.
  private static func passes(
    _ tool: String, _ arguments: [String], _ codes: Set<Int32> = [0]
  ) throws -> Bool {
    do {
      _ = try Runner.run(
        URL(fileURLWithPath: "/usr/bin/" + tool), arguments, codes: codes, seconds: 30)
      return true
    } catch Failure.command {
      return false
    } catch let error as CancellationError {
      throw error
    } catch {
      return true
    }
  }
}

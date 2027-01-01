import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest

@testable import Miknasa

final class DamageTests: XCTestCase {
  var root: URL!
  override func setUpWithError() throws {
    root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    root = URL(fileURLWithPath: try XCTUnwrap(FilePolicy.canonical(root.path)))
  }
  override func tearDown() { try? FileManager.default.removeItem(at: root) }

  @discardableResult func write(_ name: String, _ data: Data) throws -> URL {
    let url = root.appendingPathComponent(name)
    try data.write(to: url)
    return url
  }
  func find(_ name: String, _ data: Data) throws -> Damage? { try Damage.find(write(name, data)) }
  func picture(_ type: UTType) throws -> Data {
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(red: 1, green: 0.4, blue: 0, alpha: 1))
    context.fill(CGRect(x: 20, y: 20, width: 90, height: 120))
    let data = NSMutableData()
    let target = try XCTUnwrap(
      CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(target, try XCTUnwrap(context.makeImage()), nil)
    XCTAssertTrue(CGImageDestinationFinalize(target))
    return data as Data
  }

  func testPictures() throws {
    let png = try picture(.png)
    XCTAssertNil(try find("good.png", png))
    // A wrong ending does not make a picture damaged.
    XCTAssertNil(try find("really png.jpeg", png))
    XCTAssertNil(try find("scan.tiff", picture(.tiff)))
    XCTAssertEqual(try find("noise.png", Data(repeating: 7, count: 900)), .unreadable)
    XCTAssertEqual(try find("zero.JPG", Data()), .empty)
    XCTAssertEqual(try find("line.gif", Data([10])), .empty)
    XCTAssertEqual(try find("page.png", Data("\n<!DOCTYPE HTML><p>404".utf8)), .webPage)
  }

  func testDocuments() throws {
    let document = PDFDocument()
    document.insert(PDFPage(), at: 0)
    let pdf = try XCTUnwrap(document.dataRepresentation())
    XCTAssertNil(try find("تقرير.pdf", pdf))
    // Extra bytes at the end, which some scanners and websites add.
    XCTAssertNil(try find("extra.pdf", pdf + Data(repeating: 0, count: 3000)))
    let locked = root.appendingPathComponent("locked.pdf")
    XCTAssertTrue(
      document.write(
        to: locked, withOptions: [.userPasswordOption: "a", .ownerPasswordOption: "b"]))
    XCTAssertNil(try Damage.find(locked))
    XCTAssertEqual(try find("text.pdf", Data("Authentication failed".utf8)), .unreadable)
    XCTAssertEqual(try find("page.pdf", Data("<html><body>".utf8)), .webPage)
  }

  func testArchives() throws {
    let source = try write(
      "data.bin", Data((0..<200_000).map { _ in UInt8.random(in: 0...255) }))
    func pack(_ tool: String, _ arguments: [String], _ name: String) throws -> Data {
      let url = root.appendingPathComponent(name)
      _ = try Runner.run(
        URL(fileURLWithPath: "/usr/bin/" + tool), arguments + [url.path, source.path])
      XCTAssertNil(try Damage.find(url), name)
      return try Data(contentsOf: url)
    }
    let zip = try pack("zip", ["-qj"], "ملف [1].zip")
    _ = try pack("zip", ["-qj", "-P", "secret"], "locked.zip")
    let gz = try pack("bsdtar", ["-czPf"], "a.tar.gz")
    let xz = try pack("bsdtar", ["-cJPf"], "a.tar.xz")
    XCTAssertEqual(try find("cut.zip", zip.prefix(90_000)), .unreadable)
    XCTAssertEqual(try find("cut.tgz", gz.prefix(90_000)), .unreadable)
    XCTAssertEqual(try find("cut.tar.xz", xz.prefix(90_000)), .unreadable)
  }

  func testUnknownKindsAreLeftOut() throws {
    for name in ["rows.json", "drawing.svg", "photo.cr2", "box.7z", "none"] {
      XCTAssertNil(try find(name, Data("{}\n{}".utf8)), name)
      XCTAssertNil(try find(name, Data()), name)
    }
    XCTAssertEqual(try find("font.ttf", Data("nothing".utf8)), .unreadable)
    XCTAssertNil(try Damage.find(URL(fileURLWithPath: "/System/Library/Fonts/Geneva.ttf")))
    XCTAssertEqual(try find("song.mp3", Data("nothing".utf8)), .unreadable)
  }

  // The reason stays on the file, and the file can still be moved.
  func testReasonSurvivesTheLastCheck() throws {
    let bad = try write("bad.png", Data(repeating: 7, count: 900))
    let good = try write("good.png", picture(.png))
    let policy = FilePolicy(home: root, excluded: [])
    let scan = try policy.review(
      [bad, good].map { Suggestion(path: $0.path, group: "") }, kind: .broken, scope: root)
    XCTAssertEqual(scan.files.count, 2)
    let left = try Damage.confirmed(scan.files)
    XCTAssertEqual(left.map(\.url.lastPathComponent), ["bad.png"])
    XCTAssertEqual(left.first?.group, "unreadable")
    XCTAssertEqual(try policy.apply(left, listed: left) { _ in }.moved, left)
  }
}

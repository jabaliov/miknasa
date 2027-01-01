import XCTest

@testable import Miknasa

final class DesignTests: XCTestCase {
  func testTreemapAreasMatchValuesAndStayInside() {
    let bounds = CGRect(x: 0, y: 0, width: 600, height: 300)
    let values: [Double] = [50, 20, 10, 10, 5, 3, 2]
    let rects = TreemapLayout.rects(values, in: bounds)
    XCTAssertEqual(rects.count, values.count)
    for (value, rect) in zip(values, rects) {
      XCTAssertEqual(rect.width * rect.height, value / 100 * 180_000, accuracy: 1)
      XCTAssertTrue(bounds.insetBy(dx: -0.01, dy: -0.01).contains(rect))
    }
    for i in rects.indices {
      for j in rects.indices where j > i {
        let shared = rects[i].intersection(rects[j])
        XCTAssertLessThan(shared.isNull ? 0 : shared.width * shared.height, 0.1)
      }
    }
    XCTAssertEqual(TreemapLayout.rects([0, 0], in: bounds), [.zero, .zero])
    XCTAssertTrue(TreemapLayout.rects([], in: bounds).isEmpty)
  }

  func testBarWidthsFillTheRoomAndKeepSmallPartsVisible() {
    let widths = PartsBar.widths([0.97, 0.029, 0.001], room: 500)
    XCTAssertEqual(widths.reduce(0, +), 500, accuracy: 0.01)
    XCTAssertGreaterThanOrEqual(widths.min() ?? 0, 5)
    XCTAssertEqual(PartsBar.widths([0.5, 0.5], room: 4), [2, 2])
  }

  func testCategoriesKeepTheirPlace() {
    func file(_ path: String, _ bytes: UInt64) -> Candidate {
      Candidate(
        url: URL(fileURLWithPath: path), kind: .cleanup, device: 0, inode: 0, bytes: bytes,
        modified: .distantPast, changed: 0)
    }
    let groups = Scan.groups([
      file("/Users/a/Library/Logs/x.log", 900), file("/Users/a/Library/Caches/com.a.b/x", 1),
    ])
    XCTAssertEqual(groups.map(\.bucket), [.apps, .logs])
  }

  func testOwnerFolder() {
    func owner(_ path: String) -> String? { AppNames.owner(of: URL(fileURLWithPath: path)) }
    XCTAssertEqual(owner("/Users/a/Library/Caches/Firefox/Profiles"), "Firefox")
    XCTAssertEqual(owner("/Users/a/Library/Caches/com.spotify.client"), "com.spotify.client")
    XCTAssertNil(owner("/Users/a/Library/Caches"))
    XCTAssertNil(owner("/Users/a/Downloads/x.dmg"))
  }
}

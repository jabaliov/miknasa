import XCTest

@testable import Miknasa

@MainActor final class UpdateTests: XCTestCase {
  static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

  func testACopyWithoutAFeedNeverLooks() {
    XCTAssertTrue(!AppUpdates.configured(nil))
    XCTAssertTrue(!AppUpdates.configured(["SUPublicEDKey": "x"]))
    XCTAssertTrue(!AppUpdates.configured(["SUFeedURL": "https://example.com"]))
    XCTAssertTrue(
      AppUpdates.configured(["SUFeedURL": "https://example.com", "SUPublicEDKey": "x"]))
  }

  func testAnUpdateWaitsForTheTask() async {
    let updates = AppUpdates()
    var left = 3
    updates.busy = {
      left -= 1
      return left > 0
    }
    await updates.whenIdle(every: .milliseconds(1))
    XCTAssertTrue(left == 0)
  }

  // Each of these, if lost, would let an unsigned or foreign update in, or stop updates for all.
  func testReleaseSettingsAreStrict() throws {
    let data = try Data(contentsOf: Self.root.appendingPathComponent("Scripts/Info.plist"))
    let info = try XCTUnwrap(
      PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    XCTAssertTrue(AppUpdates.configured(info))
    let feed = info["SUFeedURL"] as? String ?? ""
    XCTAssertTrue(feed.hasPrefix("https://github.com/jabaliov/miknasa/"))
    XCTAssertTrue(Data(base64Encoded: info["SUPublicEDKey"] as? String ?? "")?.count == 32)
    for key in [
      "SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed", "SURequireFeedBundleIdentifier",
      "SUEnableAutomaticChecks",
    ] { XCTAssertTrue(info[key] as? Bool == true, "\(key)") }
    XCTAssertTrue(info["SUAutomaticallyUpdate"] as? Bool != true)
    XCTAssertTrue(info["SUEnableSystemProfiling"] as? Bool != true)
  }
}

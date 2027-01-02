import AppKit
import XCTest

@testable import Miknasa

@MainActor final class KeyTests: XCTestCase {
  func event(
    _ text: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], again: Bool = false
  ) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
        context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: again,
        keyCode: code))
  }

  func testArrowsStayInsideTheList() {
    let ids = ["a", "b", "c"]
    XCTAssertEqual(RowKeys.next(nil, in: ids, by: 1), "a")
    XCTAssertEqual(RowKeys.next(nil, in: ids, by: -1), "c")
    XCTAssertEqual(RowKeys.next("a", in: ids, by: 1), "b")
    XCTAssertEqual(RowKeys.next("a", in: ids, by: -1), "a")
    XCTAssertEqual(RowKeys.next("b", in: ids, by: 100_000), "c")
    XCTAssertEqual(RowKeys.next("gone", in: ids, by: 1), "a")
    XCTAssertNil(RowKeys.next("a", in: [String](), by: 1))
  }

  // Holding a key down must not tick and untick, or open page after page.
  func testRowKeys() throws {
    typealias Holder = RowHolder.Holder
    XCTAssertEqual(Holder.key(try event("\u{F701}", 125)), .move(1))
    XCTAssertEqual(Holder.key(try event("\u{F700}", 126, again: true)), .move(-1))
    XCTAssertEqual(Holder.key(try event(" ", 49)), .tick)
    XCTAssertEqual(Holder.key(try event("\r", 36)), .open)
    XCTAssertNil(Holder.key(try event(" ", 49, again: true)))
    XCTAssertNil(Holder.key(try event("\r", 36, again: true)))
    XCTAssertNil(Holder.key(try event(" ", 49, .command)))
    XCTAssertNil(Holder.key(try event("x", 7)))
  }

  // The first key of the middle row types Q on a French keyboard, and ⌘Q quits.
  func testSelectAllGoesByItsLetter() throws {
    XCTAssertTrue(Keyboard.isSelectAll(try event("a", 0, .command)))
    XCTAssertTrue(Keyboard.isSelectAll(try event("a", 12, .command)))
    XCTAssertTrue(Keyboard.isSelectAll(try event("\u{634}", 0, .command)))
    XCTAssertFalse(Keyboard.isSelectAll(try event("q", 0, .command)))
    XCTAssertFalse(Keyboard.isSelectAll(try event("a", 0)))
    XCTAssertFalse(Keyboard.isSelectAll(try event("a", 0, [.command, .shift])))
  }

  func testGoingToPagesAndBack() {
    let m = Model()
    m.page = .clean
    XCTAssertFalse(m.canGoBack)
    m.go(.apps)
    XCTAssertEqual(m.page, .apps)
    m.path = [.leftovers, .app]
    m.goBack()
    XCTAssertEqual(m.path, [.leftovers])
    m.go(.apps)
    XCTAssertEqual(m.path, [])
    m.path = [.leftovers]
    m.keys.covered = true
    m.go(.find)
    m.goBack()
    XCTAssertEqual(m.page, .apps, "An open question holds the page behind it")
    XCTAssertEqual(m.path, [.leftovers])
  }

  // ⌘⌫ only asks. With nothing to move, a question open or nothing chosen it does nothing.
  func testMoveToTrashNeedsSomethingToMove() {
    let m = Model()
    m.page = .history
    for command in [KeyState.Command.trash, .deselect, .again, .look] {
      XCTAssertFalse(m.can(command))
    }
    XCTAssertTrue(m.can(.info))
    m.press(.trash)
    XCTAssertNil(m.keys.ask)
    m.page = .apps
    m.path = [.leftovers]
    XCTAssertFalse(m.can(.trash))
    XCTAssertTrue(m.can(.again))
    m.keys.covered = true
    for command in KeyState.Command.allCases where command != .all {
      XCTAssertFalse(m.can(command))
    }
  }
}

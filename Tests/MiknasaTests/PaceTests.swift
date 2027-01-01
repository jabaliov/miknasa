import XCTest

@testable import Miknasa

final class PaceTests: XCTestCase {
  func testReadsCzkawka() {
    func read(_ text: String) -> Pace? { Pace.czkawka(text) }
    XCTAssertEqual(
      read("\r\u{1b}[2KScanning \u{2068}24156\u{2069} file \u{1b}[34m▸▹▹\u{1b}[0m"),
      Pace(phase: .looking, done: 24156))
    XCTAssertEqual(
      read("Scanning size of \u{2068}12\u{2069} file ▸"), Pace(phase: .looking, done: 12))
    XCTAssertEqual(
      read(
        "Analyzed full hash of \u{2068}831/858\u{2069} files (\u{2068}6.50 MiB / 6.70 MiB\u{2069}) [==>]"
      ),
      Pace(phase: .comparing, done: 831, total: 858))
    // The latest whole line counts, and a number cut in the middle does not.
    XCTAssertEqual(
      read("Checked 3/160 file (1 B)\rChecked 9/160 file (2 B)\rChecked 1"),
      Pace(phase: .comparing, done: 9, total: 160))
    for text in [
      "", "▸▹▹", "Scanning 0 file", "Hiding hard links 4/5282 [  ]", "Loading hash cache ▸",
      "Checked 0/0 file", "Checked 9/3 file", "Scanning 241",
    ] { XCTAssertNil(read(text), text) }
  }

  // The hidden terminal is a real one to the tool, never blocks it and never mixes with its output.
  func testHiddenTerminal() throws {
    var seen = ""
    let script = """
      test -t 2 || exit 3
      i=0; while [ $i -lt 9000 ]; do echo "Scanning $i file" >&2; i=$((i+1)); done
      sleep 0.3; echo result
      """
    let output = try Runner.run(
      URL(fileURLWithPath: "/bin/sh"), ["-c", script], seconds: 20, watch: { seen += $0 })
    XCTAssertEqual(output, "result\n")
    XCTAssertEqual(Pace.czkawka(seen), Pace(phase: .looking, done: 8999))
    // Nobody watching means no terminal.
    XCTAssertThrowsError(
      try Runner.run(URL(fileURLWithPath: "/bin/sh"), ["-c", "test -t 2"], seconds: 5))
  }

  @MainActor func testOldReportsDoNotGoBack() {
    let m = Model()
    let id = UUID()
    m.token = id
    m.busy = true
    m.keep(id, Pace(phase: .known, done: 12, total: 20, found: 2))
    m.keep(id, Pace(phase: .deep, found: 3))
    m.keep(id, Pace(phase: .known, done: 20, total: 20, found: 3))
    XCTAssertEqual(m.pace, Pace(phase: .deep, found: 3))
    XCTAssertEqual(m.places, 20)
    m.keep(UUID(), Pace(phase: .sizing, done: 1, total: 2))
    XCTAssertEqual(m.pace?.phase, .deep)
    m.pace = nil
    m.keep(id, Pace(phase: .comparing, done: 9, total: 10))
    m.keep(id, Pace(phase: .comparing, done: 8, total: 10))
    XCTAssertEqual(m.pace?.done, 9)
    m.keep(id, Pace(phase: .comparing, done: 0, total: 4))
    XCTAssertEqual(m.pace?.total, 4)
  }
}

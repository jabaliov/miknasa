import CoreImage.CIFilterBuiltins
import SwiftUI

// How much was cleaned with Miknasa, and the quickest ways to tell someone about it.
// Everything is made on this Mac. Only the person sends it.
enum Sharing {
  static let link = URL(string: "https://github.com/jabaliov/miknasa")!
  static func copy(_ message: String, to board: NSPasteboard = .general) -> Bool {
    board.clearContents()
    return board.setString(message + "\n" + link.absoluteString, forType: .string)
  }
  // One point for each square. The view enlarges it without blur.
  static func code(_ text: String) -> CGImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(text.utf8)
    filter.correctionLevel = "M"
    guard let image = filter.outputImage else { return nil }
    return CIContext().createCGImage(image, from: image.extent)
  }
}

extension Model {
  // Keeps a size together when it sits inside Arabic text.
  var savedSize: String { "\u{2068}" + bytes(saved.bytes) + "\u{2069}" }
  func invitation(withSize: Bool) -> String {
    withSize && saved.worthShowing
      ? l(
        "I cleaned \(savedSize) from my Mac with Miknasa, a free app.",
        "نظّفت \(savedSize) من جهاز الماك بتطبيق مجاني اسمه مِكْنسَة.")
      : l(
        "Miknasa is a free app that cleans your Mac and shows you everything first.",
        "مِكْنسَة تطبيق مجاني ينظّف جهاز الماك ويعرض لك كل شيء أولًا.")
  }
}

// Takes the place of the Trash step once the Trash is empty.
struct SavedRow: View {
  let m: Model
  let last: UInt64
  var title: String {
    if let mark = m.saved.passed(adding: last) {
      let size = "\u{2068}" + m.bytes(mark) + "\u{2069}"
      return m.l("You passed \(size)", "تجاوزت \(size)")
    }
    return m.l("\(m.savedSize) cleaned with Miknasa", "نظّفت \(m.savedSize) مع مِكْنسَة")
  }
  var detail: String {
    let items = m.items(m.saved.count)
    return m.saved.passed(adding: last) == nil
      ? m.l("\(items) in total", "المجموع: \(items)")
      : m.l(
        "\(m.savedSize) cleaned with Miknasa · \(items)", "نظّفت \(m.savedSize) مع مِكْنسَة · \(items)")
  }
  var body: some View {
    HStack(spacing: 12) {
      Tile(symbol: "sparkles", color: .green6)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.item)
        Text(detail).font(.detail).foregroundStyle(.secondary)
      }.fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
      Spacer(minLength: 12)
      ShareMiknasa(m: m)
    }
  }
}

// The same total at the top of History.
struct SavedTotal: View {
  let m: Model
  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(m.bytes(m.saved.bytes)).font(.hero)
        Text(
          m.l("cleaned with Miknasa · ", "نظّفتها مع مِكْنسَة · ") + m.items(m.saved.count)
        ).font(.lead).foregroundStyle(.secondary)
      }.accessibilityElement(children: .combine)
      Spacer(minLength: 12)
      ShareMiknasa(m: m)
    }
  }
}

struct ShareMiknasa: View {
  let m: Model
  var body: some View {
    Button {
      m.sharing = true
    } label: {
      Label(m.l("Share Miknasa…", "شارك مِكْنسَة…"), systemImage: "square.and.arrow.up")
    }.secondaryAction()
  }
}

struct ShareSheet: View {
  let m: Model
  @Environment(\.dismiss) private var dismiss
  @State private var withSize = true
  @State private var copied = false
  var message: String { m.invitation(withSize: withSize) }
  var body: some View {
    VStack(spacing: 20) {
      VStack(spacing: 6) {
        Text(m.l("Share Miknasa", "شارك مِكْنسَة")).font(.page)
        Text(
          m.l("Someone beside you can scan this with a phone.", "يمكن لمن بجانبك تصويره بالجوال.")
        )
        .font(.lead).foregroundStyle(.secondary)
      }.multilineTextAlignment(.center)
      if let code = Sharing.code(Sharing.link.absoluteString) {
        // Always dark on white, because cameras read that best.
        Image(decorative: code, scale: 1).interpolation(.none).resizable()
          .frame(width: 184, height: 184).padding(20)
          .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
          .accessibilityElement()
          .accessibilityLabel(
            m.l("QR code that opens the Miknasa page", "رمز QR يفتح صفحة مِكْنسَة"))
      }
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text(message).fixedSize(horizontal: false, vertical: true)
          Text(verbatim: Sharing.link.absoluteString).foregroundStyle(.secondary)
            .environment(\.layoutDirection, .leftToRight)
        }.textSelection(.enabled)
        if m.saved.worthShowing {
          Divider()
          Toggle(m.l("Say how much I cleaned", "اذكر كم نظّفت"), isOn: $withSize)
        }
      }.card()
      HStack(spacing: 10) {
        Button(m.l("Done", "تم")) { dismiss() }.secondaryAction()
          .keyboardShortcut(.cancelAction)
        Spacer()
        Button {
          copied = Sharing.copy(message)
        } label: {
          Label(
            copied ? m.l("Copied", "نُسخت") : m.l("Copy Message", "نسخ الرسالة"),
            systemImage: copied ? "checkmark" : "doc.on.doc")
        }.secondaryAction()
        ShareLink(item: Sharing.link, message: Text(message)) {
          Label(m.l("Share…", "مشاركة…"), systemImage: "square.and.arrow.up")
        }.primaryAction()
      }
    }.padding(24).frame(width: 460)
      .onChange(of: withSize) { copied = false }
  }
}

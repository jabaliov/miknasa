import SwiftUI

// One place for type, spacing, color, buttons and the small pieces every page shares.

extension Font {
  static let hero = Font.system(size: 46, weight: .semibold)
  static let page = Font.system(size: 26, weight: .semibold)
  static let lead = Font.system(size: 15)
  static let item = Font.system(size: 14, weight: .medium)
  static let detail = Font.system(size: 12)
}

extension Color {
  // Different steps for light and dark. Checked for color blindness in this order.
  init(light: UInt32, dark: UInt32) {
    self.init(
      nsColor: NSColor(name: nil) { look in
        let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        return NSColor(
          srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
          blue: CGFloat(hex & 255) / 255, alpha: 1)
      })
  }
  static let blue1 = Color(light: 0x257de0, dark: 0x338ced)
  static let orange2 = Color(light: 0xf47230, dark: 0xe76624)
  static let aqua3 = Color(light: 0x00b894, dark: 0x00a888)
  static let yellow4 = Color(light: 0xf2a600, dark: 0xd28e05)
  static let magenta5 = Color(light: 0xee7fac, dark: 0xe24d8b)
  static let green6 = Color(light: 0x008a17, dark: 0x0aac23)
  static let neutral = Color(light: 0x8a8f98, dark: 0x7c818a)
}

extension Bucket {
  // The color belongs to the category, never to its rank in the list.
  var color: Color {
    switch self {
    case .apps: .blue1
    case .browsers: .orange2
    case .logs: .aqua3
    case .developer: .yellow4
    case .installers: .magenta5
    case .leftovers: .green6
    case .other: .neutral
    }
  }
}

extension View {
  // Buttons that sit side by side always share one size and shape.
  func primaryAction(hero: Bool = false) -> some View {
    buttonStyle(Keyed(.borderedProminent)).buttonBorderShape(.capsule)
      .controlSize(hero ? .extraLarge : .large)
  }
  func secondaryAction() -> some View {
    buttonStyle(Keyed(.bordered)).buttonBorderShape(.capsule).controlSize(.large)
  }
  func card(_ padding: CGFloat = 16) -> some View {
    self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
      .background(
        Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}

// A white symbol on a colored tile, as in System Settings.
struct Tile: View {
  let symbol: String
  var color = Color.blue1
  var size: CGFloat = 32
  var body: some View {
    Image(systemName: symbol).font(.system(size: size * 0.5, weight: .medium))
      .foregroundStyle(.white).frame(width: size, height: size)
      .background(
        color.gradient, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
      ).accessibilityHidden(true)
  }
}

// An explanation that stays out of the way until someone asks for it.
struct Explanation {
  struct Line: Identifiable {
    let symbol: String
    let title: String
    let text: String
    var id: String { title }
  }
  let title: String
  let lines: [Line]
}
struct Info: View {
  let m: Model
  let about: Explanation
  var symbol = "info.circle"
  // The explanation of the whole page, which the Help menu opens too.
  var page = false
  @State private var open = false
  var body: some View {
    Button {
      open.toggle()
    } label: {
      Label(m.l("About ", "شرح ") + about.title, systemImage: symbol).labelStyle(.iconOnly)
        .frame(width: 26, height: 26).contentShape(Rectangle())
    }.buttonStyle(Keyed(.plain)).foregroundStyle(open ? Color.accentColor : .secondary)
      .help(m.l("What is this?", "ما هذا؟"))
      .answers(m, .info) { if page { open.toggle() } }
      .popover(isPresented: $open, arrowEdge: .bottom) {
        VStack(alignment: .leading, spacing: 14) {
          Text(about.title).font(.system(size: 15, weight: .semibold))
          ForEach(about.lines) { line in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
              Image(systemName: line.symbol).foregroundStyle(.tint).frame(width: 18)
                .accessibilityHidden(true)
              VStack(alignment: .leading, spacing: 2) {
                Text(line.title).font(.item)
                Text(line.text).foregroundStyle(.secondary)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
          }
        }.padding(18).frame(width: 320, alignment: .leading)
          .environment(\.layoutDirection, m.ar ? .rightToLeft : .leftToRight)
      }
  }
}

// One whole split into parts. Pointing at a part names it below.
struct PartsBar: View {
  struct Part: Identifiable {
    let id: String
    let title: String
    let bytes: UInt64
    let color: Color
    var faded = false
  }
  let m: Model
  let parts: [Part]
  var legend = true
  // A list beside the bar can point at a part too.
  var pointed: String?
  var point: (String?) -> Void = { _ in }
  @State private var inside: String?
  var hovered: String? { inside ?? pointed }
  func hover(_ part: Part, _ on: Bool) {
    if on { inside = part.id } else if inside == part.id { inside = nil }
    point(inside)
  }
  @Environment(\.accessibilityReduceMotion) private var still
  var total: Double { max(1, parts.reduce(0) { $0 + Double($1.bytes) }) }
  func share(_ part: Part) -> String {
    (Double(part.bytes) / total).formatted(
      .percent.precision(.fractionLength(0)).locale(m.locale))
  }
  var body: some View {
    let shown = parts.filter { $0.bytes > 0 }
    VStack(alignment: .leading, spacing: 12) {
      GeometryReader { area in
        let room = area.size.width - CGFloat(max(0, shown.count - 1)) * 2
        // Very small parts keep a sliver that can still be seen and pointed at.
        let widths = Self.widths(shown.map { Double($0.bytes) / total }, room: room)
        HStack(spacing: 2) {
          ForEach(Array(shown.enumerated()), id: \.element.id) { i, part in
            piece(part, width: widths[i])
          }
        }.animation(still ? nil : .smooth(duration: 0.35), value: shown.map(\.bytes))
          .animation(still ? nil : .smooth(duration: 0.25), value: shown.map(\.faded))
      }.frame(height: 24)
      if legend {
        Flow(spacing: 16) {
          ForEach(shown) { part in
            name(part)
          }
        }.accessibilityHidden(true)
      }
    }
  }
  // Small functions: Xcode 26 cannot check the whole bar as one expression.
  private func piece(_ part: Part, width: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
    let size = m.bytes(part.bytes)
    let portion = share(part)
    return shape.fill(part.color).opacity(part.faded ? 0.28 : 1)
      .overlay { if hovered == part.id { shape.fill(.white.opacity(0.18)) } }
      .frame(width: width)
      .onHover { hover(part, $0) }
      .help(String("\(part.title) · \(size) · \(portion)"))
      .accessibilityElement()
      .accessibilityLabel(String("\(part.title), \(size), \(portion)"))
  }
  private func name(_ part: Part) -> some View {
    let pointed = hovered == part.id
    return HStack(spacing: 6) {
      RoundedRectangle(cornerRadius: 3).fill(part.color).opacity(part.faded ? 0.28 : 1)
        .frame(width: 10, height: 10)
      Text(part.title).foregroundStyle(pointed ? .primary : .secondary)
      Text(m.bytes(part.bytes)).foregroundStyle(.primary)
    }.font(.detail).opacity(hovered == nil || pointed ? 1 : 0.45)
      .onHover { hover(part, $0) }
  }
  nonisolated static func widths(_ shares: [Double], room: CGFloat, least: CGFloat = 5) -> [CGFloat]
  {
    guard room > least * CGFloat(shares.count) else {
      return shares.map { _ in max(0, room / CGFloat(max(1, shares.count))) }
    }
    let small = shares.map { CGFloat($0) * room < least }
    let left = room - least * CGFloat(small.count { $0 })
    let sum = zip(shares, small).reduce(0) { $0 + ($1.1 ? 0 : $1.0) }
    return zip(shares, small).map { $1 ? least : CGFloat($0 / max(sum, .ulpOfOne)) * left }
  }
}

// Places items on as many lines as they need, in the reading direction.
struct Flow: Layout {
  var spacing: CGFloat = 12
  func arrange(_ width: CGFloat, _ views: Subviews) -> ([CGPoint], CGSize) {
    var points: [CGPoint] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    var line: CGFloat = 0
    var widest: CGFloat = 0
    for view in views {
      let size = view.sizeThatFits(.unspecified)
      if x > 0, x + size.width > width {
        x = 0
        y += line + 8
        line = 0
      }
      points.append(CGPoint(x: x, y: y))
      x += size.width + spacing
      widest = max(widest, x - spacing)
      line = max(line, size.height)
    }
    return (points, CGSize(width: widest, height: y + line))
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    arrange(proposal.width ?? .infinity, subviews).1
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (view, point) in zip(subviews, arrange(bounds.width, subviews).0) {
      view.place(
        at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
    }
  }
}

// How full the disk is. The color warns only together with words.
struct DiskMeter: View {
  let m: Model
  // Space that emptying the Trash would return.
  var returning: UInt64 = 0
  var total: UInt64 { m.space.first ?? 0 }
  var free: UInt64 { m.space.count == 2 ? m.space[1] : 0 }
  var body: some View {
    let used = total > free ? total - free : 0
    let back = min(returning, used)
    PartsBar(
      m: m,
      parts: [
        .init(id: "used", title: m.l("Used", "مستخدم"), bytes: used - back, color: .neutral),
        .init(
          id: "back", title: m.l("In the Trash", "في السلة"), bytes: back,
          color: .green6),
        .init(
          id: "free", title: m.l("Free", "متاح"), bytes: free, color: .blue1),
      ])
  }
}

// Where the person is in the one task that matters most.
struct Steps: View {
  let m: Model
  let now: Int
  var body: some View {
    let names = [
      m.l("Scan", "الفحص"), m.l("Choose", "الاختيار"), m.l("Clean", "التنظيف"),
    ]
    HStack(spacing: 10) {
      ForEach(0..<3, id: \.self) { i in
        if i > 0 {
          Capsule().fill(i <= now ? Color.accentColor : Color.primary.opacity(0.12))
            .frame(width: 36, height: 2)
        }
        HStack(spacing: 6) {
          ZStack {
            Circle().fill(i <= now ? Color.accentColor : Color.primary.opacity(0.1))
            if i < now {
              Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
            } else {
              Text(m.number(i + 1)).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(i == now ? Color.white : .secondary)
            }
          }.frame(width: 20, height: 20)
          Text(names[i]).font(.system(size: 12, weight: i == now ? .semibold : .regular))
            .foregroundStyle(i == now ? .primary : .secondary)
        }
      }
    }.padding(.vertical, 12).frame(maxWidth: .infinity)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        m.l("Step ", "الخطوة ") + m.number(min(now, 2) + 1) + m.l(" of 3", " من ٣") + ", "
          + names[min(now, 2)])
  }
}

// An empty page that says what it is for and what to press.
struct Welcome<Actions: View>: View {
  let symbol: String
  var color = Color.blue1
  let title: String
  let text: String
  @ViewBuilder let actions: Actions
  var body: some View {
    // Measured from the page outwards. Text that sets its own height here would make the
    // whole window content taller than the window and push the sidebar out of sight.
    GeometryReader { area in
      ScrollView {
        VStack(spacing: 20) {
          Tile(symbol: symbol, color: color, size: 64)
          VStack(spacing: 8) {
            Text(title).font(.page)
            Text(text).font(.lead).foregroundStyle(.secondary).frame(maxWidth: 420)
          }.multilineTextAlignment(.center)
          HStack(spacing: 12) { actions }.padding(.top, 4)
        }.padding(40).frame(maxWidth: .infinity, minHeight: area.size.height)
      }
    }
  }
}

// A card that is one large button, with its explanation at the end when it has one.
struct CardButton: View {
  let symbol: String
  let color: Color
  let title: String
  let text: String
  var info: Info?
  let action: () -> Void
  @State private var over = false
  @Environment(\.isEnabled) private var enabled
  var body: some View {
    HStack(spacing: 8) {
      Button(action: action) {
        HStack(spacing: 14) {
          Tile(symbol: symbol, color: color, size: 40)
          VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.item)
            Text(text).font(.detail).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }.multilineTextAlignment(.leading)
          Spacer(minLength: 0)
        }.padding(.vertical, 14).padding(.leading, 14).contentShape(Rectangle())
      }.buttonStyle(Keyed(.plain)).environment(\.ringRadius, 16)
      info
      Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.tertiary).accessibilityHidden(true)
    }.padding(.trailing, 16)
      .background(
        Color.primary.opacity(over && enabled ? 0.08 : 0.045),
        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
      ).opacity(enabled ? 1 : 0.5).onHover { over = $0 }
  }
}

// Turns a cache such as com.spotify.client into the app's own name and icon.
@MainActor enum AppNames {
  private static var known: [String: URL?] = [:]
  static func app(for file: URL) -> URL? {
    guard let folder = owner(of: file) else { return nil }
    if let saved = known[folder] { return saved }
    let named = URL(fileURLWithPath: "/Applications/\(folder).app")
    let found =
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: folder)
      ?? (FileManager.default.fileExists(atPath: named.path) ? named : nil)
    known[folder] = .some(found)
    return found
  }
  static func name(_ app: URL) -> String {
    FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
  }
  // The folder an app keeps for itself, one level inside one of the shared Library folders.
  nonisolated static func owner(of file: URL) -> String? {
    let parts = file.pathComponents
    let shared = ["Caches", "Application Support", "Containers", "Logs", "Group Containers"]
    guard let library = parts.firstIndex(of: "Library"), parts.count > library + 2,
      shared.contains(parts[library + 1])
    else { return nil }
    return parts[library + 2]
  }
}

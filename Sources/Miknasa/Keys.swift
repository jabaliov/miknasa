import SwiftUI

// Everything here works without the mouse. macOS lets Tab reach buttons and checkboxes only after
// a setting is turned on, so Miknasa makes its own controls reachable whether it is on or off.

// Any button style, with Tab to reach it and Space or Return to press it.
struct Keyed<Style: PrimitiveButtonStyle>: PrimitiveButtonStyle {
  let style: Style
  init(_ style: Style) { self.style = style }
  @Environment(\.isEnabled) private var enabled
  @Environment(\.quietKeys) private var quiet
  @Environment(\.ringRadius) private var radius
  @ViewBuilder func makeBody(configuration: Configuration) -> some View {
    // With the system setting on, the button is already reachable.
    if quiet || NSApp.isFullKeyboardAccessEnabled {
      Button(configuration).buttonStyle(style)
    } else {
      button(configuration).focusable(enabled)
        .onKeyPress(keys: [.space, .return], phases: .down) { _ in
          configuration.trigger()
          return .handled
        }
    }
  }
}

extension Keyed {
  // Bordered buttons bring the shape of their ring. The others get round corners.
  @ViewBuilder fileprivate func button(_ configuration: Configuration) -> some View {
    let plain = Button(configuration).buttonStyle(style)
    if Style.self != BorderedButtonStyle.self, Style.self != BorderedProminentButtonStyle.self,
      Style.self != DefaultButtonStyle.self
    {
      plain.contentShape(
        .focusEffect, RoundedRectangle(cornerRadius: radius, style: .continuous))
    } else {
      plain
    }
  }
}

struct KeyedToggle<Style: ToggleStyle>: ToggleStyle {
  let style: Style
  init(_ style: Style) { self.style = style }
  @Environment(\.isEnabled) private var enabled
  @Environment(\.quietKeys) private var quiet
  @ViewBuilder func makeBody(configuration: Configuration) -> some View {
    if quiet || NSApp.isFullKeyboardAccessEnabled {
      Toggle(configuration).toggleStyle(style)
    } else {
      Toggle(configuration).toggleStyle(style).focusable(enabled)
        .onKeyPress(keys: [.space], phases: .down) { _ in
          configuration.$isOn.wrappedValue.toggle()
          return .handled
        }
    }
  }
}

extension EnvironmentValues {
  // Controls inside a list of rows. The arrows reach the row, and its keys do their work.
  @Entry var quietKeys = false
  @Entry var ringRadius: CGFloat = 7
  // The row the arrows are on, while its list has the focus.
  @Entry var keyRow: AnyHashable? = nil
}

// What the keyboard is doing, shared by the menus and the pages.
@MainActor @Observable final class KeyState {
  enum Command: CaseIterable { case trash, all, deselect, again, folder, clear, info, look }
  struct Ask: Equatable {
    let command: Command
    let id = UUID()
  }
  #if DEBUG
    static weak var last: KeyState?
    init() { Self.last = self }
  #endif
  var ask: Ask?
  // Raised to bring the focus from the sidebar into the page.
  var landing = 0
  // The file or app the arrows are on.
  var pointed: URL?
  // True from the first arrow, Tab or shortcut until the next click. Someone with a mouse sees no
  // ring and nothing chosen ahead.
  var using = false
  var onRow: Bool { inRows && using }
  // A list has the focus, so Return belongs to its row and not to the main button.
  var inRows = false
  // A sheet or a question is open.
  var covered = false
  var tips = false
  // Where the arrows were in each list, for coming back to it.
  var spots: [String: AnyHashable] = [:]
  func send(_ command: Command) { ask = Ask(command: command) }
}

extension Model {
  var depth: Route? { path.last }
  private var idle: Bool { !keys.covered && !busy }

  func can(_ command: KeyState.Command) -> Bool {
    guard idle else { return false }
    switch command {
    case .trash:
      switch depth {
      case .found:
        return find.finished == nil
          && (!find.selection.isEmpty || find.scan?.files.first?.kind == .duplicate)
      case .app:
        guard apps.finished == nil, !appReview.official, let scan = apps.scan else { return false }
        return app?.leftover == true ? !apps.selection.isEmpty : !scan.files.isEmpty
      case .bucket, .leftovers: return false
      case nil:
        return page == .clean && clean.finished == nil
          && (!clean.selection.isEmpty || clean.groups.contains { $0.bucket.recommended })
      }
    case .all: return keys.inRows
    case .deselect:
      return current.map { !$0.selection.isEmpty && $0.finished == nil } ?? false
    case .again: return depth == .leftovers
    case .folder:
      guard depth == nil else { return false }
      return page == .find || page == .disk && (moleReady || needsDownload)
    case .clear: return page == .history && !(history.isEmpty && legacy.isEmpty)
    case .info: return depth == nil
    case .look:
      switch depth {
      case .found, .bucket: return keys.pointed != nil
      default: return false
      }
    }
  }
  // The list whose choice the person sees.
  var current: Results? {
    switch (page, depth) {
    case (.clean, _): clean
    case (.find, .found): find
    case (.apps, .app): apps
    default: nil
    }
  }
  var canGoBack: Bool { !keys.covered && (!path.isEmpty || page == .disk && !disk.isEmpty) }
  func goBack() {
    guard canGoBack else { return }
    Keyboard.release()
    if !path.isEmpty { path.removeLast() } else { disk.removeLast() }
    keys.landing += 1
  }
  func go(_ page: Page) {
    guard !keys.covered else { return }
    Keyboard.main?.makeKeyAndOrderFront(nil)
    Keyboard.release()
    // Its own page again means the top of that page.
    if self.page == page { path = [] } else { self.page = page }
    keys.landing += 1
  }
  func press(_ command: KeyState.Command) {
    // While typing, these keys keep the meaning they have in every text field.
    if command == .trash, Keyboard.typing {
      NSApp.sendAction(#selector(NSResponder.deleteToBeginningOfLine(_:)), to: nil, from: nil)
      return
    }
    // Settings may be in front of the page.
    guard can(command), NSApplication.shared.keyWindow == nil || Keyboard.main?.isKeyWindow == true
    else {
      return NSSound.beep()
    }
    if command == .deselect, let current {
      current.selection = []
    } else {
      keys.send(command)
    }
  }
}

@MainActor enum Keyboard {
  static var main: NSWindow? {
    let app = NSApplication.shared
    return app.windows.first { $0.identifier?.rawValue == "main" } ?? app.mainWindow
  }
  static var typing: Bool { NSApplication.shared.keyWindow?.firstResponder is NSText }
  // Someone moving through the sidebar with the arrows keeps the focus there.
  static var inSidebar: Bool {
    (main?.firstResponder as? NSTableView)?.effectiveStyle == .sourceList
  }
  private static var watch: NSKeyValueObservation?
  // Brings the button that Tab reached into sight.
  static func follow(_ m: Model) {
    guard watch == nil, let main else { return }
    // A list that selects one row at a time leaves Select All unavailable. Here it means ticking.
    NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
      let moves =
        event.type == .keyDown
        && (event.modifierFlags.contains(.command)
          || [48, 115, 116, 119, 121, 123, 124, 125, 126].contains(event.keyCode))
      if moves || event.type == .leftMouseDown {
        MainActor.assumeIsolated { if m.keys.using != moves { m.keys.using = moves } }
      }
      guard event.type == .keyDown else { return event }
      let all = isSelectAll(event)
      let wanted = MainActor.assumeIsolated {
        all && m.keys.inRows && main.isKeyWindow && main.firstResponder is NSTableView
      }
      guard wanted else { return event }
      MainActor.assumeIsolated { m.press(.all) }
      return nil
    }
    watch = main.observe(\.firstResponder) { window, _ in
      MainActor.assumeIsolated {
        guard let view = window.firstResponder as? NSView, !(view is NSTableView),
          view.enclosingScrollView != nil, view.bounds.height < 200
        else { return }
        view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -70))
      }
    }
  }
  // By its letter, because another letter sits in that place on some keyboards: Q on a French one.
  // The place counts only where the key types no Latin letter.
  nonisolated static func isSelectAll(_ event: NSEvent) -> Bool {
    let held = event.modifierFlags.intersection([.command, .shift, .option, .control])
    guard held == .command, let letter = event.characters?.lowercased().first else { return false }
    return letter == "a" || event.keyCode == 0 && !letter.isASCII
  }
  // SwiftUI brings a menu up to date when it is opened. Its keys work without opening it, so they
  // would follow an earlier page.
  static func refreshMenus() {
    Task {
      // Twice, because the app may pass the new state on just after the page has it.
      for pause in [0, 150] {
        try? await Task.sleep(for: .milliseconds(pause))
        for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
          menu.delegate?.menuNeedsUpdate?(menu)
        }
      }
    }
  }
  static func release() { main?.makeFirstResponder(nil) }
  static var searchField: NSSearchToolbarItem? {
    main?.toolbar?.items.lazy.compactMap { $0 as? NSSearchToolbarItem }.first
  }
  static func search() { searchField?.beginSearchInteraction() }
}

// The first thing to press on a page. The focus lands here when the page opens.
private struct Landing: ViewModifier {
  let m: Model
  @FocusState private var focused: Bool
  func body(content: Content) -> some View {
    content.focused($focused)
      .onAppear { land() }
      .onChange(of: m.keys.landing) { land() }
  }
  func land() {
    Task { if m.keys.using, !Keyboard.inSidebar, !Keyboard.typing { focused = true } }
  }
}

// What the keys do on a row.
struct RowKeys<ID: Hashable & Sendable> {
  let name: String
  let ids: [ID]
  // Where the arrows begin, when that is not the first row.
  var start: ID?
  var url: (ID) -> URL? = { _ in nil }
  var tick: ((ID) -> Void)?
  var open: ((ID) -> Void)?
  var all: (() -> Void)?
  // The row after moving from another one. Nothing chosen yet starts at the top.
  static func next(_ at: ID?, in ids: [ID], by step: Int) -> ID? {
    guard !ids.isEmpty else { return nil }
    guard let at, let now = ids.firstIndex(of: at) else { return step < 0 ? ids.last : ids.first }
    return ids[min(ids.count - 1, max(0, now + step))]
  }
}

// Shared by lists and by rows drawn on cards.
private struct RowActions<ID: Hashable & Sendable>: ViewModifier {
  let m: Model
  let rows: RowKeys<ID>
  @FocusState private var focused: Bool
  private var at: ID? { m.keys.spots[rows.name] as? ID }
  func body(content: Content) -> some View {
    content.focused($focused)
      .onKeyPress(keys: [.space], phases: .down) { _ in act(rows.tick) }
      .onKeyPress(keys: [.return], phases: .down) { _ in act(rows.open) }
      .answers(m, .all) { if focused { rows.all?() } }
      .onAppear { land() }
      .onChange(of: m.keys.landing) { land() }
      .onChange(of: focused) { point() }
      .onChange(of: at) { point() }
      .onDisappear {
        m.keys.inRows = false
        m.keys.pointed = nil
      }
  }
  func act(_ action: ((ID) -> Void)?) -> KeyPress.Result {
    guard focused, let at, rows.ids.contains(at), let action else { return .ignored }
    action(at)
    return .handled
  }
  func point() {
    m.keys.inRows = focused
    m.keys.pointed = focused ? at.flatMap(rows.url) : nil
  }
  func land() {
    if m.keys.using, at.map({ !rows.ids.contains($0) }) ?? true {
      m.keys.spots[rows.name] = (rows.start ?? rows.ids.first).map(AnyHashable.init)
    }
    Task {
      if !Keyboard.inSidebar, !Keyboard.typing { focused = true }
    }
  }
}

// Gives rows drawn on cards the keys a list has. A page with buttons inside cannot hold the focus
// itself, so a small place at its top holds it for the rows.
private struct CardRows<ID: Hashable & Sendable>: ViewModifier {
  let m: Model
  let rows: RowKeys<ID>
  private var at: ID? { m.keys.spots[rows.name] as? ID }
  func body(content: Content) -> some View {
    ScrollViewReader { page in
      content
        .environment(\.keyRow, m.keys.onRow ? m.keys.spots[rows.name] : nil)
        .background(alignment: .top) {
          RowHolder(landing: m.keys.landing, enabled: !rows.ids.isEmpty) { key in
            press(key, page)
          } focus: { on in
            if on, m.keys.using, at.map({ !rows.ids.contains($0) }) ?? true {
              m.keys.spots[rows.name] = (rows.start ?? rows.ids.first).map(AnyHashable.init)
            }
            m.keys.inRows = on
            m.keys.pointed = on ? at.flatMap(rows.url) : nil
          }.frame(height: 1).accessibilityHidden(true)
        }
    }
  }
  func press(_ key: RowHolder.Key, _ page: ScrollViewProxy) -> Bool {
    switch key {
    case .move(let step):
      guard let next = RowKeys.next(at, in: rows.ids, by: step) else { return false }
      m.keys.spots[rows.name] = AnyHashable(next)
      m.keys.pointed = rows.url(next)
      page.scrollTo(next)
    case .tick:
      guard let at, rows.ids.contains(at), let tick = rows.tick else { return false }
      tick(at)
    case .open:
      guard let at, rows.ids.contains(at), let open = rows.open else { return false }
      open(at)
    case .all:
      guard let all = rows.all else { return false }
      all()
    }
    return true
  }
}

struct RowHolder: NSViewRepresentable {
  enum Key: Equatable {
    case move(Int)
    case tick, open, all
  }
  let landing: Int
  let enabled: Bool
  let press: (Key) -> Bool
  let focus: (Bool) -> Void
  func makeNSView(context: Context) -> Holder { Holder() }
  func updateNSView(_ view: Holder, context: Context) {
    view.press = press
    view.focus = focus
    view.enabled = enabled
    if view.landing != landing {
      view.landing = landing
      view.land()
    }
  }
  static func dismantleNSView(_ view: Holder, coordinator: ()) { view.focus(false) }

  final class Holder: NSView {
    var press: (Key) -> Bool = { _ in false }
    var focus: (Bool) -> Void = { _ in }
    var enabled = true
    var landing = -1
    override var acceptsFirstResponder: Bool { enabled }
    override var canBecomeKeyView: Bool { enabled && window != nil }
    func land() {
      // After the page is in place, and never taken from someone who is in the sidebar or typing.
      Task { @MainActor [weak self] in
        guard let self, self.enabled, let window = self.window, !Keyboard.inSidebar,
          !Keyboard.typing
        else { return }
        window.makeFirstResponder(self)
      }
    }
    override func becomeFirstResponder() -> Bool {
      tell(true)
      return true
    }
    override func resignFirstResponder() -> Bool {
      tell(false)
      return true
    }
    // SwiftUI may be in the middle of drawing.
    private func tell(_ on: Bool) { Task { @MainActor [weak self] in self?.focus(on) } }
    static func key(_ event: NSEvent) -> Key? {
      guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return nil }
      switch event.specialKey {
      case .upArrow: return .move(-1)
      case .downArrow: return .move(1)
      case .pageUp: return .move(-8)
      case .pageDown: return .move(8)
      case .home: return .move(-100_000)
      case .end: return .move(100_000)
      case .carriageReturn, .enter: return event.isARepeat ? nil : .open
      default: return event.characters == " " && !event.isARepeat ? .tick : nil
      }
    }
    // A page with nothing to choose only moves up and down.
    func scroll(_ step: Int) -> Bool {
      guard let view = enclosingScrollView, let page = view.documentView else { return false }
      let clip = view.contentView
      let whole = abs(step) == 8 ? clip.bounds.height - 60 : 60
      var place = clip.bounds
      let way = CGFloat(page.isFlipped ? step.signum() : -step.signum())
      place.origin.y += way * (abs(step) > 8 ? page.bounds.height : whole)
      clip.scroll(to: clip.constrainBoundsRect(place).origin)
      view.reflectScrolledClipView(clip)
      return true
    }
    override func keyDown(with event: NSEvent) {
      if let key = Self.key(event) {
        if press(key) { return }
        if case .move(let step) = key, scroll(step) { return }
      }
      super.keyDown(with: event)
    }
    override func selectAll(_ sender: Any?) { if !press(.all) { NSSound.beep() } }
  }
}

// A ring around the row the arrows are on, as macOS draws around a control.
private struct RowRing<ID: Hashable>: ViewModifier {
  let id: ID
  let quiet: Bool
  @Environment(\.keyRow) private var row
  func body(content: Content) -> some View {
    content.environment(\.quietKeys, quiet)
      .overlay {
        if row == AnyHashable(id) {
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)
            .allowsHitTesting(false)
        }
      }.id(id)
  }
}

// Carries out a menu command on the page that shows it.
private struct Answer: ViewModifier {
  let m: Model
  let command: KeyState.Command
  let action: () -> Void
  func body(content: Content) -> some View {
    content.onChange(of: m.keys.ask) {
      if m.keys.ask?.command == command { action() }
    }
  }
}

// A pop-up menu that the arrows change in place.
private struct ChoiceKeys<Value: Hashable & Sendable>: ViewModifier {
  @Binding var value: Value
  let all: [Value]
  func body(content: Content) -> some View {
    if NSApp.isFullKeyboardAccessEnabled {
      content
    } else {
      content.focusable().onKeyPress(keys: [.upArrow, .downArrow], phases: .down) { press in
        let next = RowKeys.next(value, in: all, by: press.key == .upArrow ? -1 : 1)
        if let next, next != value { value = next }
        return .handled
      }
    }
  }
}

extension View {
  func choiceKeys<Value: Hashable & Sendable>(_ value: Binding<Value>, _ all: [Value]) -> some View
  {
    modifier(ChoiceKeys(value: value, all: all))
  }
  func lands(_ m: Model) -> some View { modifier(Landing(m: m)) }
  func rowKeys<ID: Hashable & Sendable>(_ m: Model, _ rows: RowKeys<ID>) -> some View {
    modifier(CardRows(m: m, rows: rows))
  }
  // For a page that is only read. The arrows scroll it.
  func scrollKeys(_ m: Model) -> some View {
    background(alignment: .top) {
      RowHolder(landing: m.keys.landing, enabled: true) { _ in
        false
      } focus: { _ in
      }.frame(height: 1).accessibilityHidden(true)
    }
  }
  // For a List, which already moves its own selection with the arrows.
  func listKeys<ID: Hashable & Sendable>(_ m: Model, _ rows: RowKeys<ID>) -> some View {
    modifier(RowActions(m: m, rows: rows))
  }
  func keyRow<ID: Hashable>(_ id: ID, quiet: Bool = true) -> some View {
    modifier(RowRing(id: id, quiet: quiet))
  }
  // A row of a List. Its own controls are reached with the keys of the row.
  func listRow<ID: Hashable>(_ id: ID) -> some View { environment(\.quietKeys, true).tag(id) }
  func answers(_ m: Model, _ command: KeyState.Command, _ action: @escaping () -> Void)
    -> some View
  {
    modifier(Answer(m: m, command: command, action: action))
  }
  // For forms and sheets, where buttons have no style of their own.
  func keyed() -> some View {
    buttonStyle(Keyed(.automatic)).toggleStyle(KeyedToggle(.automatic))
  }
}

extension Model {
  // The selected row of a list, kept for coming back to it.
  func spot<ID: Hashable & Sendable>(_ name: String) -> Binding<ID?> {
    Binding(
      get: { self.keys.spots[name] as? ID },
      set: { self.keys.spots[name] = $0.map(AnyHashable.init) })
  }
}

// Every command has a place in the menus, where people look for its keys.
struct KeyMenus: Commands {
  let m: Model
  let now: MenuState
  var body: some Commands {
    CommandGroup(after: .appInfo) {
      Button(m.l("Check for Updates…", "البحث عن تحديثات…")) { AppUpdates.shared.check() }
    }
    CommandGroup(after: .newItem) { KeyMenu(m: m, now: now, part: .file) }
    CommandGroup(after: .pasteboard) { KeyMenu(m: m, now: now, part: .edit) }
    SidebarCommands()
    CommandGroup(before: .sidebar) { KeyMenu(m: m, now: now, part: .sort) }
    CommandMenu(m.l("Go", "انتقال")) { KeyMenu(m: m, now: now, part: .go) }
    CommandGroup(replacing: .help) { KeyMenu(m: m, now: now, part: .help) }
  }
}

@MainActor struct MenuState: Equatable {
  let can: Set<KeyState.Command>
  let back, busy, covered, pointed: Bool
  let page: Page?
  let depth: Model.Route?
  init(_ m: Model) {
    can = Set(KeyState.Command.allCases.filter(m.can))
    back = m.canGoBack
    busy = m.busy
    covered = m.keys.covered
    pointed = m.keys.pointed != nil
    page = m.page
    depth = m.depth
  }
}

struct KeyMenu: View {
  enum Part { case file, edit, sort, go, help }
  @Bindable var m: Model
  let now: MenuState
  let part: Part
  static let pages: [Page] = [.clean, .find, .apps, .disk, .history, .tools]
  var body: some View {
    switch part {
    case .file: file
    case .edit: edit
    case .sort: sort
    case .go: go
    case .help: help
    }
  }
  @ViewBuilder var file: some View {
    Button(m.l("Scan My Mac", "افحص جهازي")) {
      Keyboard.main?.makeKeyAndOrderFront(nil)
      Keyboard.release()
      m.scanMac()
    }.keyboardShortcut("r").disabled(now.busy || now.covered)
    Button(m.l("Choose a Folder…", "اختيار مجلد…")) { m.press(.folder) }
      .keyboardShortcut("o").disabled(!now.can.contains(.folder))
    Divider()
    Button(m.l("Quick Look", "نظرة سريعة")) { m.press(.look) }
      .keyboardShortcut("y").disabled(!now.can.contains(.look))
    Button(m.l("Show in Finder", "عرض في فايندر")) {
      if let url = m.keys.pointed { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }.keyboardShortcut("r", modifiers: [.command, .shift])
      .disabled(!now.pointed || now.covered)
    Divider()
    // Only asks. Nothing moves before the question is answered.
    Button(m.l("Move to Trash…", "نقل إلى السلة…")) { m.press(.trash) }
      .keyboardShortcut(.delete).disabled(!now.can.contains(.trash))
    Button(m.l("Open Trash", "فتح السلة")) { m.openTrash() }
      .keyboardShortcut("t", modifiers: [.command, .shift])
  }
  @ViewBuilder var edit: some View {
    Button(m.l("Deselect All", "إلغاء تحديد الكل")) { m.press(.deselect) }
      .keyboardShortcut("a", modifiers: [.command, .shift]).disabled(!now.can.contains(.deselect))
    Divider()
    Button(m.l("Find", "بحث")) { Keyboard.search() }
      .keyboardShortcut("f").disabled(now.covered || now.busy)
  }
  @ViewBuilder var sort: some View {
    if now.page == .apps {
      Picker(m.l("Sort Apps", "ترتيب التطبيقات"), selection: $m.appOrder) {
        AppOrderNames(m: m)
      }
    } else if now.depth != nil, let results = m.current {
      Picker(
        m.l("Sort Files", "ترتيب الملفات"),
        selection: Binding(
          get: { results.filter.byName }, set: { results.filter.byName = $0 })
      ) {
        Text(m.l("By Size", "حسب الحجم")).tag(false)
        Text(m.l("By Name", "حسب الاسم")).tag(true)
      }
    }
    Divider()
  }
  @ViewBuilder var go: some View {
    Button(m.l("Back", "رجوع")) { m.goBack() }
      .keyboardShortcut("[").disabled(!now.back)
    Divider()
    ForEach(Array(Self.pages.enumerated()), id: \.element) { i, page in
      Button(page.name(m.ar)) { m.go(page) }
        .keyboardShortcut(KeyEquivalent(Character(String(i + 1)))).disabled(now.covered)
    }
    Divider()
    Button(m.l("Search Leftovers Again", "ابحث عن البقايا من جديد")) { m.press(.again) }
      .disabled(!now.can.contains(.again))
    Button(m.l("Clear History…", "مسح السجل…")) { m.press(.clear) }.disabled(
      !now.can.contains(.clear))
  }
  @ViewBuilder var help: some View {
    Button(m.l("About This Page", "شرح هذه الصفحة")) { m.press(.info) }
      .keyboardShortcut("i").disabled(!now.can.contains(.info))
    Button(m.l("Keyboard Shortcuts", "اختصارات الكيبورد")) { m.keys.tips = true }
      .keyboardShortcut("/").disabled(now.covered)
    Divider()
    Link(
      m.l("Miknasa on GitHub", "مِكْنسَة على GitHub"),
      destination: URL(string: "https://github.com/jabaliov/miknasa")!)
  }
}

// The keys that no menu can show, and the ones used most.
struct KeyTips: View {
  let m: Model
  @Environment(\.dismiss) private var dismiss
  var lines: [(String, String)] {
    [
      ("⇥", m.l("Next button or list", "الزر أو القائمة التالية")),
      ("↑ ↓", m.l("Move through a list", "التنقل في القائمة")),
      (m.l("Space", "مسافة"), m.l("Tick, or press a button", "تحديد العنصر أو ضغط الزر")),
      ("↩", m.l("Open the row, or press the main button", "فتح العنصر أو ضغط الزر الرئيسي")),
      ("⎋", m.l("Cancel", "إلغاء")),
      ("⌘1 – ⌘6", m.l("Go to a page", "الانتقال إلى صفحة")),
      (m.ar ? "⌘]" : "⌘[", m.l("Back", "رجوع")),
      ("⌘F", m.l("Find", "بحث")),
      ("⌃⇥", m.l("Next tab in Settings", "القسم التالي في الإعدادات")),
      ("⌘A", m.l("Select all in a list", "تحديد كل ما في القائمة")),
      ("⌘⌫", m.l("Move to Trash, after a question", "نقل إلى السلة بعد سؤالك")),
    ]
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(m.l("Keyboard Shortcuts", "اختصارات الكيبورد"))
        .font(.system(size: 20, weight: .semibold))
      Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
        ForEach(lines, id: \.1) { line in
          GridRow {
            Text("\u{2066}" + line.0 + "\u{2069}").font(.item).gridColumnAlignment(.leading)
              .environment(\.layoutDirection, .leftToRight)
            Text(line.1).foregroundStyle(.secondary)
          }.accessibilityElement(children: .combine)
        }
      }.card()
      HStack {
        Text(m.l("The menus show the rest.", "والباقي تجده في القوائم.")).font(.detail)
          .foregroundStyle(.secondary)
        Spacer()
        Button(m.l("Done", "تم")) { dismiss() }.primaryAction().keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 440)
  }
}

#if DEBUG
  // Presses real keys one after the other and says where the focus went. Only for the samples.
  @MainActor enum Keys {
    static let codes: [String: (UInt16, String)] = [
      "tab": (48, "\t"), "space": (49, " "), "return": (36, "\r"), "esc": (53, "\u{1B}"),
      "up": (126, "\u{F700}"), "down": (125, "\u{F701}"), "left": (123, "\u{F702}"),
      "right": (124, "\u{F703}"), "delete": (51, "\u{7F}"), "pagedown": (121, "\u{F72D}"),
      "a": (0, "a"), "r": (15, "r"), "f": (3, "f"), "i": (34, "i"), "t": (17, "t"), "y": (16, "y"),
      "o": (31, "o"), "w": (13, "w"),
      "[": (33, "["), "]": (30, "]"), ",": (43, ","), "/": (44, "/"), "1": (18, "1"),
      "2": (19, "2"), "3": (20, "3"), "4": (21, "4"), "5": (23, "5"), "6": (22, "6"),
      "end": (119, "\u{F72B}"), "home": (115, "\u{F729}"),
    ]
    // cacheDisplay leaves out system materials, so the window server takes the picture.
    // An app may always picture its own window.
    static func picture(_ path: String) {
      typealias Picture =
        @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
      // Settings when it is in front, and otherwise the page.
      let front = NSApp.keyWindow.flatMap { $0.sheetParent ?? $0 }
      let page = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }
      guard let window = front?.title.isEmpty == false ? front : page,
        let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")
      else { return }
      let take = unsafeBitCast(symbol, to: Picture.self)
      // The sheet when there is one, unless the system draws it somewhere else.
      let image = [window.attachedSheet, window].compactMap { $0 }.lazy.compactMap {
        take(.null, 1 << 3, UInt32($0.windowNumber), 1 << 0 | 1 << 3)?.takeRetainedValue()
      }.first
      try? image.flatMap {
        NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])
      }?.write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
    }
    static func press(_ line: String, busy: () -> Bool) async {
      guard Sandbox.folder != nil else { return }
      for _ in 0..<40 where NSApp.keyWindow == nil {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.isVisible && $0.canBecomeKey }?.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(100))
      }
      print("KEY app", type(of: NSApp!), NSApp.isFullKeyboardAccessEnabled, NSApp.isActive)
      for word in line.split(separator: " ") {
        var parts = word.split(separator: "+").map(String.init)
        let key = parts.removeLast()
        if word == "ready" {
          repeat { try? await Task.sleep(for: .milliseconds(300)) } while busy()
          try? await Task.sleep(for: .milliseconds(700))
          continue
        }
        if word == "menus" {
          for menu in NSApp.mainMenu?.items ?? [] {
            menu.submenu?.update()
            for item in menu.submenu?.items ?? [] where !item.isSeparatorItem {
              print(
                "MENU", menu.title, "|", item.title, "|", item.keyEquivalentModifierMask.rawValue,
                item.keyEquivalent.unicodeScalars.map { $0.value }, item.isEnabled)
            }
          }
          continue
        }
        if word == "leave" {
          NSApp.deactivate()
          try? await Task.sleep(for: .milliseconds(600))
          print("KEY leave active:", NSApp.isActive)
          continue
        }
        if word == "front" {
          NSApp.activate(ignoringOtherApps: true)
          NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.makeKeyAndOrderFront(nil)
          try? await Task.sleep(for: .milliseconds(400))
          continue
        }
        if parts == ["click"] {
          // Counted from the top left corner of the page.
          let at = key.split(separator: ",").compactMap { Double($0) }
          guard at.count == 2, let window = NSApp.windows.first(where: { $0.frame.width > 800 })
          else { continue }
          let point = NSPoint(x: at[0], y: window.frame.height - at[1])
          for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(
              with: type, location: point, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
              context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            {
              NSApp.postEvent(event, atStart: false)
            }
          }
          try? await Task.sleep(for: .milliseconds(500))
          print("KEY", word, "->", place())
          continue
        }
        if let seconds = Double(key), parts == ["wait"] {
          try? await Task.sleep(for: .seconds(seconds))
          continue
        }
        if parts == ["shot"] {
          let folder = ProcessInfo.processInfo.environment["MIKNASA_CAPTURE"] ?? ""
          picture(
            (folder as NSString).deletingPathExtension + "-" + key + ".png")
          continue
        }
        var flags: NSEvent.ModifierFlags = []
        if parts.contains("cmd") { flags.insert(.command) }
        if parts.contains("shift") { flags.insert(.shift) }
        if parts.contains("ctrl") { flags.insert(.control) }
        if parts.contains("alt") { flags.insert(.option) }
        let (code, text) = codes[key] ?? (0, key)
        if text.unicodeScalars.first.map({ (0xF700...0xF8FF).contains($0.value) }) == true {
          flags.formUnion([.function, .numericPad])
        }
        for down in [true, false] {
          if let event = event(code, shifted(text, flags), flags, down) {
            NSApp.postEvent(event, atStart: false)
          }
        }
        try? await Task.sleep(for: .milliseconds(220))
        print("KEY", word, "->", place())
      }
      fflush(stdout)
    }
    static func shifted(_ text: String, _ flags: NSEvent.ModifierFlags) -> String {
      flags.contains(.shift) && text.count == 1 ? text.uppercased() : text
    }
    // The keys that have a place of their own come from the keyboard layout, as real ones do.
    static func event(
      _ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags, _ down: Bool
    ) -> NSEvent? {
      let number = NSApp.keyWindow?.windowNumber ?? 0
      if code == 51 || flags.contains(.command) && text.first?.isLetter == true,
        let real = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
      {
        real.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
        return NSEvent(cgEvent: real)
      }
      return NSEvent.keyEvent(
        with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: flags,
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: number, context: nil,
        characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)
    }
    static func place() -> String {
      let window = NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeKey }
      var name = window?.attachedSheet == nil ? "" : "[sheet] "
      name += window?.sheetParent == nil ? "" : "[in sheet] "
      let first = window?.firstResponder
      let element = NSApp.accessibilityFocusedUIElement as? NSAccessibilityProtocol
      name += first.map { String(describing: type(of: $0)).prefix(50).description } ?? "none"
      if NSApp.keyWindow == nil { name = "(not in front) " + name }
      if let view = first as? NSView {
        let box = view.convert(view.bounds, to: nil)
        name += " \(Int(box.minX)),\(Int(box.minY)) \(Int(box.width))x\(Int(box.height))"
      }
      name +=
        " rows=\(KeyState.last?.inRows == true) at=\(KeyState.last?.pointed?.lastPathComponent ?? "-")"
      name += " | " + (element?.accessibilityRole()?.rawValue ?? "-")
      name += " | " + (element?.accessibilityLabel() ?? element?.accessibilityTitle() ?? "-")
      return name
    }
  }
#endif

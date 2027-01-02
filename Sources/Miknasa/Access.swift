import SwiftUI
import UniformTypeIdentifiers

// macOS guards some folders. An app can only find out by trying to open one, and the first
// try brings up the system question. So each folder is opened up front, never mid-scan.
enum Access {
  enum State: Sendable { case allowed, denied, missing }

  // Mole measures the caches of Apple Music, and macOS asks about that separately. The
  // question is moved to the start with the others. Refusing it costs almost nothing.
  static func music(home: URL) -> URL {
    home.appendingPathComponent("Library/Caches/com.apple.Music")
  }
  static func isMusic(_ folder: URL) -> Bool { folder.lastPathComponent == "com.apple.Music" }

  // Waits while macOS shows its question.
  static func check(_ folder: URL) -> State {
    if isMusic(folder) {
      let caches = folder.deletingLastPathComponent()
      let related = ["AMPLibraryAgent", "AMPDevicesAgent", "iTunes", "iTunesCloud"]
      let states =
        [open(folder)] + related.map { open(caches.appendingPathComponent("com.apple." + $0)) }
      return states.contains(.denied) ? .denied : .allowed
    }
    return open(folder)
  }
  private static func open(_ folder: URL) -> State {
    func refused() -> Bool { errno == EPERM || errno == EACCES }
    guard let handle = opendir(folder.path) else { return refused() ? .denied : .missing }
    defer { closedir(handle) }
    errno = 0
    return readdir(handle) == nil && refused() ? .denied : .allowed
  }

  // Only an app with Full Disk Access can open these. Trying never brings up a question.
  // macOS 27 no longer keeps the first one there, so a missing place says nothing and the next
  // one is tried.
  static var full: Bool {
    full(
      NSHomeDirectory(), ["Library/Application Support/com.apple.TCC/TCC.db", ".Trash"])
  }
  static func full(_ home: String, _ places: [String]) -> Bool {
    for place in places {
      let file = Darwin.open(home + "/" + place, O_RDONLY)
      if file >= 0 {
        close(file)
        return true
      }
      if errno != ENOENT { return false }
    }
    return false
  }

  static let names = ["Downloads", "Documents", "Desktop"]
  static func guarded(home: URL) -> [URL] { names.map { home.appendingPathComponent($0) } }

  // What macOS may ask about before this folder can be read completely.
  static func needed(for folder: URL, home: URL) -> [URL] {
    let places = guarded(home: home)
    if places.contains(where: { folder.path == $0.path || folder.path.hasPrefix($0.path + "/") }) {
      return places.filter { folder.path == $0.path || folder.path.hasPrefix($0.path + "/") }
    }
    let inside = places.filter { $0.path.hasPrefix(folder.path + "/") }
    return inside.isEmpty ? [folder] : inside
  }

  static func service(_ folder: URL, home: URL) -> String? {
    if isMusic(folder) { return "MediaLibrary" }
    if let place = guarded(home: home).first(where: {
      folder.path == $0.path || folder.path.hasPrefix($0.path + "/")
    }) {
      return "SystemPolicy" + place.lastPathComponent + "Folder"
    }
    return folder.path.hasPrefix("/Volumes/") ? "SystemPolicyRemovableVolumes" : nil
  }

  // Forgets only this app's own answer for one folder, so macOS can ask the person again.
  static func forget(_ folder: URL, home: URL) {
    guard let service = service(folder, home: home), let id = Bundle.main.bundleIdentifier else {
      return
    }
    _ = try? Runner.run(
      URL(fileURLWithPath: "/usr/bin/tccutil"), ["reset", service, id], seconds: 10)
  }

  enum Pane: String {
    case folders = "Privacy_FilesAndFolders"
    case disk = "Privacy_AllFiles"
    case automation = "Privacy_Automation"
  }
  @MainActor static func openSettings(_ pane: Pane) {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane.rawValue)!)
  }

  // macOS ties an answer to this requirement. Releases share one certificate, so the answer
  // survives an update. An ad hoc build has its own, so every new build is asked again.
  // Nothing is opened at launch unless an app with the same requirement asked before.
  static var copy: String {
    var code: SecStaticCode?
    var requirement: SecRequirement?
    var text: CFString?
    guard
      SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
      let code, SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess,
      let requirement, SecRequirementCopyString(requirement, [], &text) == errSecSuccess,
      let text
    else { return "" }
    return text as String
  }
}

// Shown once, before the system question, so it never comes as a surprise.
struct Introduction: Identifiable {
  let id = UUID()
  let folders: [URL]
  let cleaning: Bool
  let proceed: @MainActor () -> Void
}

extension Model {
  func introduce(_ folders: [URL], cleaning: Bool = false, _ work: @escaping @MainActor () -> Void)
  {
    let home = Self.home
    let new = folders.filter {
      Access.service($0, home: home) != nil && !asked.contains($0.path)
    }
    if new.isEmpty || Access.full {
      work()
    } else {
      introduction = .init(folders: new, cleaning: cleaning, proceed: work)
    }
  }

  // Opens each folder in turn. A reply that takes a moment means the question is on screen.
  nonisolated func ask(_ folders: [URL], _ id: UUID) async throws {
    for folder in folders {
      let question = Task {
        try await Task.sleep(for: .milliseconds(600))
        await self.waiting(id, folder)
      }
      let state = Access.check(folder)
      question.cancel()
      await self.answered(folder, state)
      try Task.checkCancellation()
    }
  }
  func waiting(_ id: UUID, _ folder: URL) {
    if token == id, busy, !Task.isCancelled { asking = folder }
  }
  func answered(_ folder: URL, _ state: Access.State) {
    asking = nil
    if !asked.contains(folder.path) { asked.append(folder.path) }
    blocked.removeAll { $0 == folder }
    if state == .denied, !Access.isMusic(folder) { blocked.append(folder) }
  }

  // Notices a change made in System Settings. Only folders already asked about are opened.
  func recheck(all: Bool = false) async {
    guard !busy, !rechecking else { return }
    rechecking = true
    defer { rechecking = false }
    let folders = all ? asked.map { URL(fileURLWithPath: $0) } : blocked
    for folder in folders {
      let state = await Task.detached { Access.check(folder) }.value
      answered(folder, state)
    }
  }
  func askAgain(_ folders: [URL]) async {
    guard !rechecking else { return }
    rechecking = true
    defer { rechecking = false }
    let home = Self.home
    for folder in folders {
      let state = await Task.detached {
        Access.forget(folder, home: home)
        return Access.check(folder)
      }.value
      answered(folder, state)
    }
  }
  func names(_ folders: [URL]) -> String {
    folders.map { ar ? "«" + folderName($0) + "»" : folderName($0) }
      .formatted(.list(type: .and).locale(locale))
  }
}

struct IntroductionSheet: View {
  let m: Model
  let about: Introduction
  func reason(_ folder: URL) -> String {
    if Access.isMusic(folder) {
      return m.l("Temporary files only. You can refuse", "الملفات المؤقتة فقط، ويمكنك الرفض")
    }
    guard about.cleaning else { return m.l("So we can look inside it", "لنتمكن من البحث فيه") }
    return folder.lastPathComponent == "Downloads"
      ? m.l("To find old installers", "للعثور على ملفات التثبيت القديمة")
      : m.l("To find temporary project files", "للعثور على ملفات المشاريع المؤقتة")
  }
  var body: some View {
    VStack(spacing: 22) {
      Tile(symbol: "hand.raised.fill", size: 56)
      VStack(spacing: 8) {
        Text(m.l("Your Mac will ask you first", "سيسألك جهازك أولًا")).font(.page)
        Text(
          m.l(
            "A small window from macOS appears for each one. Choose Allow.",
            "تظهر نافذة صغيرة من macOS لكل سؤال. اختر «السماح».")
        ).font(.lead).foregroundStyle(.secondary)
      }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
      VStack(spacing: 0) {
        ForEach(about.folders, id: \.self) { folder in
          if folder != about.folders.first { Divider().padding(.vertical, 10) }
          FolderLine(m: m, folder: folder, text: reason(folder)) { EmptyView() }
        }
      }.card()
      Label(
        m.l("Nothing moves until you approve it.", "لا يُنقل أي شيء قبل موافقتك."),
        systemImage: "checkmark.shield"
      ).font(.detail).foregroundStyle(.secondary)
      Button {
        m.introduction = nil
        about.proceed()
      } label: {
        Text(m.l("Continue", "متابعة")).frame(minWidth: 160)
      }.primaryAction().keyboardShortcut(.defaultAction)
    }.padding(28).frame(width: 440)
  }
}

struct FolderLine<Trailing: View>: View {
  let m: Model
  let folder: URL
  let text: String
  @ViewBuilder let trailing: Trailing
  var icon: NSImage {
    if Access.isMusic(folder),
      let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music")
    {
      return NSWorkspace.shared.icon(forFile: app.path)
    }
    return NSWorkspace.shared.icon(for: .folder)
  }
  var body: some View {
    HStack(spacing: 12) {
      // The folder's own icon is unreadable while macOS blocks it.
      Image(nsImage: icon).resizable()
        .frame(width: 32, height: 32).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(m.folderName(folder)).font(.item)
        Text(text).font(.detail).foregroundStyle(.secondary)
      }
      Spacer(minLength: 8)
      trailing
    }
  }
}

// Replaces the progress while macOS waits for an answer.
struct AskingView: View {
  let m: Model
  let folder: URL
  // No vertical fixedSize here: outside a scroll view it pushes the sidebar out of the window.
  var body: some View {
    VStack(spacing: 20) {
      Tile(symbol: "hand.raised.fill", size: 64)
      VStack(spacing: 8) {
        Text(m.l("Waiting for your answer", "ننتظر إجابتك")).font(.page)
        Text(
          m.l(
            "macOS is asking about \(m.names([folder])). Choose Allow in its window and the work continues.",
            "يسألك macOS عن \(m.names([folder])). اختر «السماح» في نافذته ويكمل العمل وحده.")
        ).font(.lead).foregroundStyle(.secondary)
        Text(
          Access.isMusic(folder)
            ? m.l(
              "Your music is not touched. Don’t Allow is fine too.",
              "لا نلمس موسيقاك، ولا يضر اختيار «عدم السماح».")
            : m.l(
              "If you choose Don’t Allow, this folder is left out.",
              "إذا اخترت «عدم السماح» نتجاوز هذا المجلد.")
        ).font(.detail).foregroundStyle(.secondary)
      }.multilineTextAlignment(.center)
    }.frame(maxWidth: 420)
  }
}

// Stays on every page that is affected until the folder can be opened.
struct AccessNotice: View {
  let m: Model
  var body: some View {
    if !m.blocked.isEmpty {
      HStack(spacing: 12) {
        Tile(symbol: "hand.raised.fill", color: .orange2)
        VStack(alignment: .leading, spacing: 2) {
          Text(
            m.l(
              "Miknasa can’t open \(m.names(m.blocked))",
              "لا تستطيع مِكْنسَة فتح \(m.names(m.blocked))")
          ).font(.item)
          Text(
            m.l(
              "macOS is blocking access, so files inside are not checked.",
              "يمنع macOS الوصول، لذلك لا نفحص الملفات بالداخل.")
          ).font(.detail).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 12)
        Button(m.l("Fix This…", "حل المشكلة…")) { m.helping = true }.secondaryAction()
      }.card()
    }
  }
}

// What is wrong, the shortest way to fix it, and proof that it worked.
struct AccessHelp: View {
  let m: Model
  // Everything that was blocked when this opened, so a fixed folder turns green here.
  @State var folders: [URL]
  @State private var refused = false
  @State private var opened = false
  @Environment(\.dismiss) private var dismiss
  var left: [URL] { folders.filter(m.blocked.contains) }
  var canAsk: Bool { left.allSatisfy { Access.service($0, home: Model.home) != nil } }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 14) {
        Tile(
          symbol: left.isEmpty ? "checkmark" : "hand.raised.fill",
          color: left.isEmpty ? .green6 : .orange2, size: 48)
        VStack(alignment: .leading, spacing: 4) {
          Text(
            left.isEmpty
              ? m.l("All set", "تم، كل شيء جاهز")
              : m.l("Let Miknasa open your files", "اسمح لمِكْنسَة بفتح ملفاتك")
          ).font(.page)
          Text(
            left.isEmpty
              ? m.l("Miknasa can look inside now.", "تستطيع مِكْنسَة البحث بداخلها الآن.")
              : m.l(
                "macOS is blocking the folders below. Everything else still works.",
                "يمنع macOS الوصول إلى ما يلي. بقية التطبيق يعمل كالمعتاد.")
          ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      VStack(spacing: 0) {
        ForEach(folders, id: \.self) { folder in
          let blocked = m.blocked.contains(folder)
          if folder != folders.first { Divider().padding(.vertical, 10) }
          FolderLine(
            m: m, folder: folder,
            text: blocked ? m.l("Not allowed", "غير مسموح") : m.l("Allowed", "مسموح")
          ) {
            Image(systemName: blocked ? "xmark.circle.fill" : "checkmark.circle.fill")
              .foregroundStyle(blocked ? Color.orange : .green).font(.system(size: 18))
              .accessibilityHidden(true)
          }
        }
      }.card()
      if left.isEmpty { success } else { fixes }
    }.padding(28).frame(width: 520)
      .task {
        // Turns green by itself when the switch is changed in System Settings.
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(1.5))
          if !left.isEmpty { await m.recheck() }
        }
      }
  }

  var success: some View {
    HStack {
      Spacer()
      if let again = m.again {
        Button(m.l("Close", "إغلاق")) { dismiss() }.secondaryAction()
        Button(m.l("Try Again Now", "أعد المحاولة الآن")) {
          dismiss()
          again()
        }.primaryAction().keyboardShortcut(.defaultAction).disabled(m.busy)
      } else {
        Button(m.l("Done", "تم")) { dismiss() }.primaryAction().keyboardShortcut(.defaultAction)
      }
    }
  }

  @ViewBuilder var fixes: some View {
    if canAsk {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(m.l("The quick way", "الطريقة السريعة")).font(.item)
          Text(
            refused
              ? m.l(
                "Still not allowed. Try again and choose Allow.",
                "ما زال غير مسموح. حاول مرة أخرى واختر «السماح».")
              : m.l(
                "macOS asks you once more. Choose Allow.", "يسألك macOS من جديد. اختر «السماح».")
          ).font(.detail).foregroundStyle(refused ? Color.orange : .secondary)
        }.fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 12)
        Button(m.l("Ask Me Again", "اسألني من جديد")) {
          Task {
            await m.askAgain(left)
            refused = !left.isEmpty
          }
        }.primaryAction().keyboardShortcut(.defaultAction).disabled(m.rechecking || m.busy)
      }
      Divider()
    }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(
          canAsk
            ? m.l("Or from System Settings", "أو من إعدادات النظام")
            : m.l("From System Settings", "من إعدادات النظام")
        ).font(.item)
        Spacer()
        Button(m.l("Open Settings", "فتح الإعدادات")) {
          opened = true
          Access.openSettings(canAsk ? .folders : .disk)
        }.secondaryAction()
      }
      line(
        1,
        canAsk
          ? m.l(
            "Open Settings at Files & Folders.",
            "افتح الإعدادات على صفحة «الملفات والمجلدات».")
          : m.l(
            "Open Settings at Full Disk Access.",
            "افتح الإعدادات على صفحة «الوصول الكامل إلى القرص»."))
      line(
        2,
        canAsk
          ? m.l(
            "Find Miknasa in the list and press the arrow beside it.",
            "ابحث عن مِكْنسَة في القائمة واضغط السهم بجانبها.")
          : m.l("Find Miknasa in the list.", "ابحث عن مِكْنسَة في القائمة."))
      line(
        3,
        canAsk
          ? m.l("Turn on \(m.names(left)).", "فعّل \(m.names(left)).")
          : m.l("Turn on its switch.", "فعّل المفتاح بجانبها."))
    }
    HStack {
      if opened {
        Button(m.l("Turned it on? Reopen Miknasa", "فعّلتها؟ أعد فتح مِكْنسَة")) {
          AppLanguage.restart {
            m.notice = m.l("Quit and reopen Miknasa.", "أغلق مِكْنسَة وافتحها من جديد.")
          }
        }.buttonStyle(Keyed(.link)).disabled(m.busy)
      } else {
        Text(m.l("This window updates by itself.", "تتحدّث هذه النافذة وحدها."))
          .font(.detail).foregroundStyle(.secondary)
      }
      Spacer()
      Button(m.l("Not Now", "ليس الآن")) { dismiss() }.secondaryAction()
        .keyboardShortcut(.cancelAction)
    }
  }
  func line(_ n: Int, _ text: String) -> some View {
    HStack(spacing: 10) {
      Text(m.number(n)).font(.system(size: 11, weight: .semibold)).frame(width: 20, height: 20)
        .background(Color.primary.opacity(0.1), in: Circle())
      Text(text).fixedSize(horizontal: false, vertical: true)
    }.accessibilityElement(children: .combine)
  }
}

// Settings › Permissions: what is allowed now, and one button for anything that is not.
struct AccessSettings: View {
  let m: Model
  @State private var full = Access.full
  @State private var helping = false
  var body: some View {
    Form {
      Section {
        ForEach(Access.guarded(home: Model.home), id: \.self) { folder in
          let asked = m.asked.contains(folder.path)
          let blocked = m.blocked.contains(folder)
          FolderLine(
            m: m, folder: folder,
            text: full || asked && !blocked
              ? m.l("Allowed", "مسموح")
              : blocked ? m.l("Not allowed", "غير مسموح") : m.l("Not asked yet", "لم نسأل بعد")
          ) {
            if full || asked && !blocked {
              Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                .accessibilityHidden(true)
            } else if blocked {
              Button(m.l("Fix This…", "حل المشكلة…")) { helping = true }
            } else {
              Button(m.l("Allow…", "السماح…")) {
                Task {
                  let state = await Task.detached { Access.check(folder) }.value
                  m.answered(folder, state)
                }
              }
            }
          }
        }
      } header: {
        Text(m.l("Folders", "المجلدات"))
      } footer: {
        Footer(
          text: m.l(
            "Access only lets Miknasa look. Moving files always needs your approval.",
            "السماح للاطلاع فقط. نقل الملفات يحتاج إلى موافقتك دائمًا."))
      }
      Section {
        LabeledContent {
          if full {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
              .accessibilityLabel(m.l("Allowed", "مسموح"))
          } else {
            Button(m.l("Open Settings", "فتح الإعدادات")) { Access.openSettings(.disk) }
          }
        } label: {
          Text(m.l("Full Disk Access", "الوصول الكامل إلى القرص"))
          Text(full ? m.l("Allowed", "مسموح") : m.l("Optional", "اختياري"))
        }
      } footer: {
        Footer(
          text: m.l(
            "One switch instead of a question for each folder, and it includes places macOS keeps private. Turn on Miknasa in the list, then let macOS reopen it.",
            "مفتاح واحد بدل سؤال لكل مجلد، ويشمل أماكن يخفيها macOS. فعّل مِكْنسَة في القائمة، ثم اسمح لـ macOS بإعادة فتحها."
          ))
      }
    }.formStyle(.grouped)
      .sheet(isPresented: $helping) { AccessHelp(m: m, folders: m.blocked) }
      .task {
        while !Task.isCancelled {
          full = Access.full
          if !helping { await m.recheck() }
          try? await Task.sleep(for: .seconds(2))
        }
      }
  }
}

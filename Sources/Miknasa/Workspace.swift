import SwiftUI

extension View {
  // Both windows need the chosen language, direction and messages.
  func localized(_ m: Model, settings: Bool = false) -> some View {
    alert(
      m.l("Miknasa", "مِكْنسَة"),
      isPresented: Binding(
        get: { m.notice != nil && m.noticeInSettings == settings },
        set: { if !$0 { m.notice = nil } })
    ) {
      Button(m.l("OK", "حسنًا")) { m.notice = nil }
    } message: {
      Text(m.notice ?? "")
    }
    .environment(\.locale, m.locale)
    .environment(\.layoutDirection, m.ar ? .rightToLeft : .leftToRight)
  }
}

// Section footers do not follow a right-to-left layout unless they fill the width.
struct Footer: View {
  let text: String
  var body: some View {
    Text(text).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct Workspace: View {
  @Bindable var m: Model
  var page: Page { m.page ?? .clean }
  var body: some View {
    @Bindable var keys = m.keys
    NavigationSplitView {
      List(selection: $m.page) {
        Section(m.l("Free up space", "وفّر مساحة")) {
          ForEach([Page.clean, .find, .apps, .disk]) { row($0) }
        }
        Section(m.l("More", "المزيد")) { ForEach([Page.history, .tools]) { row($0) } }
      }.safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter(m: m) }
        .navigationSplitViewColumnWidth(min: 236, ideal: 244, max: 300)
    } detail: {
      NavigationStack(path: $m.path) {
        Group {
          // Progress replaces only the page that started it, so the rest can still be read.
          if m.busy && m.jobPage == page {
            if page == .apps, let app = m.app, m.fraction == nil {
              AppLooking(m: m, app: app)
            } else {
              Working(m: m)
            }
          } else {
            content
          }
        }.navigationTitle(page.name(m.ar))
          .toolbar {
            ToolbarItem(placement: .primaryAction) {
              Info(m: m, about: page.guide(m), symbol: "questionmark", page: true)
            }
          }
          .navigationDestination(for: Model.Route.self) { route in
            switch route {
            case .bucket(let bucket): BucketFiles(m: m, bucket: bucket)
            case .found: FoundFiles(m: m)
            case .app: AppPage(m: m)
            case .leftovers: LeftoverList(m: m)
            }
          }
      }
    }
    .onAppear {
      m.restore()
      m.refresh()
      #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["MIKNASA_PAGE"], let n = Int(raw) {
          m.page = Page(rawValue: n)
        }
      #endif
      m.checkUpdates(manual: false)
      Task { Keyboard.follow(m) }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      m.refresh()
      Task { await m.recheck() }
    }
    .task {
      await m.recheck(all: true)
      await m.resumeFinishing()
    }
    .sheet(item: $m.introduction) {
      IntroductionSheet(m: m, about: $0)
    }
    .sheet(isPresented: $m.helping) { AccessHelp(m: m, folders: m.blocked) }
    .sheet(item: $m.finishing) { app in
      if let left = m.unfinished.first(where: { $0.app == app }) { FinishSheet(m: m, left: left) }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willBeginSheetNotification)) {
      _ in m.keys.covered = true
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { _ in
      m.keys.covered = false
    }
    .onChange(of: MenuState(m)) { Keyboard.refreshMenus() }
    .sheet(isPresented: $keys.tips) { KeyTips(m: m) }
    .sheet(isPresented: $m.sharing) { ShareSheet(m: m) }
    .sheet(item: $m.report) { ReportPanel(m: m, report: $0) }
    .keyed()
    .localized(m)
  }
  // What is waiting on a page shows beside its name, so nobody has to remember where it was.
  func waiting(_ item: Page) -> UInt64 {
    guard item == .clean, m.clean.finished == nil else { return 0 }
    return m.clean.groups.filter(\.bucket.recommended).reduce(0) { $0 + $1.bytes }
  }
  func row(_ item: Page) -> some View {
    HStack(spacing: 6) {
      Label(item.name(m.ar), systemImage: item.icon).lineLimit(1)
      Spacer(minLength: 0)
      if m.busy && m.jobPage == item && page != item {
        ProgressView().controlSize(.small).accessibilityLabel(m.taskTitle)
      } else if waiting(item) > 0 {
        Text(m.bytes(waiting(item))).font(.system(size: 11)).foregroundStyle(.secondary)
          .monospacedDigit()
      }
    }.padding(.vertical, 3).tag(item)
  }
  @ViewBuilder var content: some View {
    switch page {
    case .clean: CleanView(m: m)
    case .find: FindView(m: m)
    case .disk: DiskView(m: m)
    case .tools: ToolsView(m: m)
    case .history: HistoryView(m: m)
    case .apps: AppList(m: m)
    }
  }
}

// Settings and the other language, always in sight. The language is written in its own script,
// so a person who cannot read the current one still finds it.
struct SidebarFooter: View {
  let m: Model
  @State private var switching = false
  @AppStorage("language") private var language = "system"
  var body: some View {
    HStack(spacing: 8) {
      SettingsLink {
        Label(m.l("Settings", "الإعدادات"), systemImage: "gearshape")
          .padding(.vertical, 6).contentShape(Rectangle())
      }.help(m.l("Settings (⌘,)", "الإعدادات (⌘,)"))
      Spacer(minLength: 8)
      Button {
        switching = true
      } label: {
        Label(m.ar ? "English" : "العربية", systemImage: "globe")
          .padding(.vertical, 6).contentShape(Rectangle())
      }.disabled(m.busy).help(m.ar ? "Use Miknasa in English" : "استخدم مِكْنسَة بالعربية")
    }.buttonStyle(Keyed(.plain))
      .padding(.horizontal, 18).padding(.vertical, 8)
      .overlay(alignment: .top) { Divider() }
      .alert(
        m.ar ? "استخدام مِكْنسَة بالإنجليزية؟" : "Use Miknasa in Arabic?", isPresented: $switching
      ) {
        Button(m.ar ? "English" : "العربية") {
          language = m.ar ? "en" : "ar"
          m.reopen()
        }
        Button(m.l("Cancel", "إلغاء"), role: .cancel) {}
      } message: {
        // In the language being offered, for the person who is looking for it.
        Text(
          m.ar
            ? "Miknasa will close and reopen in English. Your last scan stays."
            : "ستُغلق مِكْنسَة وتُفتح من جديد بالعربية. يبقى آخر فحص كما هو.")
      }
  }
}

struct Working: View {
  let m: Model
  var body: some View {
    VStack(spacing: 0) {
      if m.stage != nil { Steps(m: m, now: 0) } else if m.moving { Steps(m: m, now: 2) }
      VStack(spacing: 24) {
        if let folder = m.asking {
          AskingView(m: m, folder: folder)
        } else if m.stage != nil {
          scan
        } else {
          simple
        }
        if m.cancellable && m.asking == nil {
          Button(m.l("Cancel", "إلغاء")) { m.job?.cancel() }.secondaryAction()
            .keyboardShortcut(.cancelAction)
        }
      }.padding(32).frame(maxWidth: 560).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
  var simple: some View {
    TimelineView(.periodic(from: m.started, by: 1)) { time in
      let passed = max(0, time.date.timeIntervalSince(m.started))
      VStack(spacing: 18) {
        if let fraction = m.fraction {
          Text(fraction.formatted(.percent.precision(.fractionLength(0)).locale(m.locale)))
            .font(.hero).monospacedDigit().contentTransition(.numericText())
          ProgressView(value: fraction).frame(width: 320)
        } else if let pace = m.pace {
          VStack(spacing: 4) {
            Text(pace.total.map { m.of(pace.done, $0) } ?? m.number(pace.done)).font(.hero)
              .monospacedDigit().contentTransition(.numericText())
              .animation(.smooth, value: pace.done)
            Text(
              pace.total == nil
                ? m.l("items checked", "عنصر فحصناه")
                : pace.phase == .looking
                  ? m.l("apps compared", "تطبيق قارنّاه")
                  : pace.phase == .sizing
                    ? m.l("removed apps measured", "تطبيق محذوف قسنا ملفاته")
                    : m.l("files checked", "ملف فحصناه")
            ).font(.lead).foregroundStyle(.secondary)
          }.accessibilityElement(children: .combine)
          if let total = pace.total {
            ProgressView(value: Double(pace.done), total: Double(total)).frame(width: 320)
          } else {
            ProgressView().progressViewStyle(.linear).frame(width: 320)
          }
        } else {
          ProgressView().controlSize(.large)
        }
        VStack(spacing: 6) {
          Text(m.taskTitle).font(.page).multilineTextAlignment(.center)
          // Kept in place while empty so the layout does not jump.
          Text(m.step.isEmpty ? " " : m.step).font(.lead).foregroundStyle(.secondary)
            .monospacedDigit()
          if m.fraction == nil {
            Text(m.clock(passed)).font(.detail).foregroundStyle(.secondary).monospacedDigit()
          }
        }
      }
    }
  }
  var scan: some View {
    TimelineView(.periodic(from: m.started, by: 1)) { time in
      let passed = max(0, time.date.timeIntervalSince(m.started))
      VStack(spacing: 24) {
        VStack(spacing: 4) {
          Text(m.seen > 0 ? m.number(m.seen) : m.l("Scanning", "نفحص جهازك")).font(.hero)
            .contentTransition(.numericText()).animation(.smooth, value: m.seen)
          Text(
            m.stage == .deep
              ? m.seen > 0
                ? m.l("items found so far", "عنصر وجدناه حتى الآن")
                : m.l("looking through apps and browsers", "نبحث في التطبيقات والمتصفحات")
              : m.stage == .download
                ? m.l("getting the scanning tool", "نجهّز أداة الفحص")
                : m.seen > 0
                  ? m.l("items checked", "عنصر فحصناه")
                  : m.l("looking through temporary files", "نبحث في الملفات المؤقتة")
          ).font(.lead).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
        VStack(spacing: 8) {
          // Only a real earlier scan can say how far this one is.
          if m.usualScan > 0 {
            ProgressView(value: min(0.97, passed / m.usualScan))
          } else {
            ProgressView().progressViewStyle(.linear)
          }
          HStack {
            Text(m.clock(passed)).monospacedDigit()
            Spacer()
            Text(left(passed))
          }.font(.detail).foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 14) {
          step(
            .basics,
            m.l("Temporary files, logs and installers", "الملفات المؤقتة والسجلات وملفات التثبيت"))
          if m.stage == .download || m.needsDownload {
            step(
              .download,
              m.l("Getting Mole, the free scanning tool", "تنزيل Mole، أداة الفحص المجانية"))
          }
          if m.moleReady || m.needsDownload {
            step(
              .deep,
              m.l("Apps, browsers and developer files", "التطبيقات والمتصفحات وملفات المطورين"))
          }
        }.card()
        Label(
          m.l(
            "You can keep using your Mac. Nothing is being moved.",
            "تابع استخدام جهازك. لا يُنقل أي شيء الآن."),
          systemImage: "checkmark.shield"
        ).font(.detail).foregroundStyle(.secondary)
        if !m.blocked.isEmpty {
          Label(
            m.l(
              "\(m.names(m.blocked)) was not allowed, so it is left out. You can fix this after the scan.",
              "لم يُسمح بفتح \(m.names(m.blocked))، لذلك لا نفحصها. يمكنك حل ذلك بعد الفحص."),
            systemImage: "hand.raised"
          ).font(.detail).foregroundStyle(.orange)
        }
      }
    }
  }
  func left(_ passed: Double) -> String {
    guard m.usualScan > 0 else {
      return m.l("Usually a few minutes", "يستغرق عادة بضع دقائق")
    }
    let rest = m.usualScan - passed
    if m.usualScan < 20, rest > 0 { return m.l("A few seconds", "بضع ثوانٍ") }
    if rest < -30 { return m.l("Taking longer than last time", "يأخذ وقتًا أطول من المرة السابقة") }
    if rest < 10 { return m.l("Almost done", "أوشك على الانتهاء") }
    if rest < 60 { return m.l("Less than a minute left", "بقي أقل من دقيقة") }
    return m.l("About ", "بقي نحو ") + m.minutes(Int((rest / 60).rounded(.up))) + m.l(" left", "")
  }
  func step(_ item: Model.Stage, _ title: String) -> some View {
    StepRow(
      m: m, title: title, detail: "", order: item.rawValue, now: (m.stage ?? .basics).rawValue)
  }
}

// One step of a longer task, with its own count when there is one.
struct StepRow: View {
  let m: Model
  let title: String
  let detail: String
  let order: Int
  let now: Int
  var body: some View {
    HStack(spacing: 12) {
      ZStack {
        if order < now {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        } else if order == now {
          ProgressView().controlSize(.small)
        } else {
          Image(systemName: "circle").foregroundStyle(.tertiary)
        }
      }.font(.system(size: 16)).frame(width: 20, height: 20)
      Text(title).font(.system(size: 13, weight: order == now ? .semibold : .regular))
        .foregroundStyle(order > now ? .secondary : .primary)
      Spacer(minLength: 0)
      if !detail.isEmpty {
        Text(detail).font(.detail).foregroundStyle(.secondary).monospacedDigit()
      }
    }.accessibilityElement(children: .combine)
      .accessibilityValue(
        order < now ? m.l("Done", "اكتمل") : order == now ? m.l("In progress", "جارٍ") : "")
  }
}

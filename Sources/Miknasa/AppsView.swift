import SwiftUI

extension Model {
  func loadApps() async {
    let policy = policy
    let found = await Task.detached(priority: .userInitiated) { InstalledApp.survey(policy) }.value
    let system = await Task.detached { StayingApp.builtIn() }.value
    let left = await Task.detached { Unfinished.load(policy) }.value
    guard !Task.isCancelled else { return }
    installed = found.apps
    staying = found.staying
    builtIn = system
    if !busy { unfinished = left }
  }
  // Opens where the person left off after Miknasa had to be opened again.
  func resumeFinishing() async {
    guard UserDefaults.standard.bool(forKey: Unfinished.back) else { return }
    UserDefaults.standard.removeObject(forKey: Unfinished.back)
    // Measuring every app takes a while, and this page does not need it.
    let policy = policy
    let saved = await Task.detached { Unfinished.load(policy) }.value
    guard let left = saved.first, !busy else { return }
    unfinished = saved
    page = .apps
    finishing = left.app
  }
  func keepUnfinished(_ outcome: FilePolicy.Outcome) {
    guard let app, TrashBin.item(app.url.path) == nil else { return }
    let files = outcome.failed.filter {
      // Full Disk Access does not open files for all users. Those take a password.
      $0.file.kind == .leftover && !$0.file.forAll && [.permission, .finder].contains($0.reason)
    }.map(\.file)
    unfinished.removeAll { $0.app.url == app.url }
    if !files.isEmpty { unfinished.append(.init(app: app, files: files)) }
    Unfinished.save(unfinished)
  }
  func forget(_ left: Unfinished) {
    finishing = nil
    unfinished.removeAll { $0 == left }
    Unfinished.save(unfinished)
  }
  func finish(_ left: Unfinished) {
    guard !busy else { return }
    finishing = nil
    app = left.app
    appReview = AppReview()
    var scan = Scan()
    scan.files = left.files
    apps.show(scan)
    path = [.app]
    prepare(left.files, from: apps) { self.remove(left.app, $0.files) }
  }
  // The same choice as before, checked again from the start.
  func tryAgain() {
    guard !busy, let app, let files = apps.scan?.files else { return }
    let ids = Set(wanted.map(\.id))
    let again = files.filter { ids.contains($0.id) }
    guard !again.isEmpty else { return }
    prepare(again, from: apps) { self.remove(app, $0.files) }
  }
  // Opens what was already found for a few minutes. After that Mole looks again.
  func look(into app: InstalledApp) {
    guard !busy else { return }
    if self.app == app, let scan = apps.scan, apps.finished == nil, !scan.files.isEmpty,
      Date().timeIntervalSince(scan.date) < 600
    {
      path = [.app]
      return
    }
    let copied = !copies(of: app).isEmpty
    guard copied || !disabled.contains(Engine.mole.rawValue) else {
      notice = l(
        "Turn on Mole in Settings › Scanning Tools first. It finds the files of each app.",
        "فعّل Mole أولًا من الإعدادات › أدوات الفحص، فهو يجد ملفات كل تطبيق.")
      return
    }
    self.app = app
    apps.show(nil)
    appReview = AppReview()
    // Nothing to search for when only the maker can remove it.
    if app.special {
      appReview.official = true
      path = [.app]
      return
    }
    let policy = policy
    let others = (installed ?? []).map(\.bundle)
    let release = updates[.mole] ?? Engine.mole.pinned
    let getting = l("Getting Mole, the free scanning tool", "تنزيل Mole، أداة الفحص المجانية")
    taskTitle = l("Finding files for \(app.name)", "نبحث عن ملفات \u{2068}\(app.name)\u{2069}")
    let id = UUID()
    token = id
    run(on: .apps) {
      var installed = false
      if !copied, Engine.mole.executable == nil {
        await self.say(id, getting)
        try await Installer(root: Engine.mole.root).install(.mole, release: release)
        installed = true
        await self.say(id, "")
      }
      return (
        try app.review(policy, others: others, copied: copied) { pace in
          Task { @MainActor in self.keep(id, pace) }
        }, installed
      )
    } done: { review, installed in
      if installed { self.installed(release) }
      if !installed, !copied {
        let passed = Date().timeIntervalSince(self.started)
        let usual = self.usualLook
        // The middle of this search and the earlier ones, since apps differ a lot.
        UserDefaults.standard.set(usual > 0 ? (usual + passed) / 2 : passed, forKey: "lookSeconds")
      }
      self.appReview = review
      self.apps.show(self.allowed(review.scan))
      if self.page == .apps { self.path = [.app] }
    }
  }
  // Finder, or the person, may have moved the app. Its files can still go.
  func forgetGoneApp() {
    guard !busy, let app, app.leftover != true, apps.scan != nil, TrashBin.item(app.url.path) == nil
    else { return }
    apps.scan?.files.removeAll { $0.kind == .app }
    if apps.finished?.count == 0 { apps.finished = nil }
    installed?.removeAll { $0 == app }
  }
  func leaveApp() {
    path = app?.leftover == true && leftovers != nil ? [.leftovers] : []
    app = nil
    apps.show(nil)
    appReview = AppReview()
  }
  func remove(_ app: InstalledApp, _ files: [Candidate]) {
    guard app.open.isEmpty else {
      notice = l(
        "Quit \(app.name) first, then try again.",
        "أغلق \u{2068}\(app.name)\u{2069} أولًا ثم حاول مرة أخرى.")
      return
    }
    // What starts by itself goes first, before the program it starts.
    let plan = files.filter(\.starts) + files.filter { !$0.starts }
    let policy = policy
    submit(plan, from: apps) {
      if app.leftover == true { try Self.stillLeft(app, plan, policy) }
    }
    taskTitle = l("Moving to Trash", "النقل إلى السلة")
  }
  var usualLook: Double { UserDefaults.standard.double(forKey: "lookSeconds") }
  func copies(of app: InstalledApp) -> [InstalledApp] {
    (installed ?? []).filter { $0.isCopy(of: app) && TrashBin.item($0.url.path) != nil }
  }
  func standing(_ app: InstalledApp) -> AppCopy? {
    let copies = copies(of: app)
    guard let first = copies.first else { return nil }
    let open = !app.open.isEmpty
    if let used = copies.first(where: {
      app.isSpare(beside: $0, open: open, otherOpen: !$0.open.isEmpty)
    }) {
      return .spare(used)
    }
    if let spare = copies.first(where: {
      $0.isSpare(beside: app, open: !$0.open.isEmpty, otherOpen: open)
    }) {
      return .used(spare)
    }
    return .unknown(first)
  }
  // The folder that holds the app, in words.
  func place(_ app: InstalledApp) -> String {
    let folder = app.url.deletingLastPathComponent()
    return switch folder.path {
    case "/Applications": l("the main Applications folder", "مجلد التطبيقات الرئيسي")
    case Self.home.path + "/Applications":
      l("Applications in your home folder", "مجلد التطبيقات داخل منزلك")
    default:
      l("the folder ", "مجلد ") + "\u{2068}" + folder.lastPathComponent + "\u{2069}"
    }
  }
  // Whole years and months that have passed. The system's own style counts from one calendar
  // year to the next, so an app opened 13 months ago would read as two years.
  func opened(_ date: Date) -> String {
    let calendar = Calendar.current
    let passed = calendar.dateComponents([.year, .month], from: date, to: Date())
    let days = calendar.dateComponents(
      [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date()))
    let format = RelativeDateTimeFormatter()
    format.locale = locale
    var back = DateComponents()
    if let years = passed.year, years > 0 {
      back.year = -years
    } else if let months = passed.month, months > 0 {
      back.month = -months
    } else {
      back.day = -max(0, days.day ?? 0)
      // Today and yesterday read better than numbers.
      format.dateTimeStyle = .named
    }
    return format.localizedString(from: back)
  }
  func name(_ file: Candidate) -> String {
    if file.kind == .app { return l("The app", "التطبيق") }
    if file.forAll { return shared(file) }
    let parts = file.url.path.dropFirst(Self.home.path.count + 1).split(separator: "/")
    guard parts.first == "Library", parts.count > 2 else {
      return l("Folder in your home", "مجلد في منزلك")
    }
    return switch parts[1] {
    case "Caches": l("Temporary files", "ملفات مؤقتة")
    case "Logs": l("Logs", "سجلات")
    case "Preferences": l("Settings", "الإعدادات")
    case "Saved Application State": l("Window positions", "مواضع النوافذ")
    case "HTTPStorages", "Cookies", "WebKit": l("Web data", "بيانات الويب")
    case "Application Scripts": l("Scripts", "نصوص برمجية")
    case "LaunchAgents": l("Starts by itself", "تشغيل تلقائي")
    case "Group Containers": l("Shared with related apps", "مشترك مع تطبيقات مرتبطة")
    default:
      file.group == "check"
        ? l("App folder", "مجلد تطبيق") : l("Saved work and accounts", "أعمالك وحساباتك المحفوظة")
    }
  }
}

extension Model {
  // Places outside the home folder. The path below the name shows that they are for everyone.
  func shared(_ file: Candidate) -> String {
    switch file.url.deletingLastPathComponent().lastPathComponent {
    case "Caches": l("Temporary files", "ملفات مؤقتة")
    case "Logs": l("Logs", "سجلات")
    case "Preferences": l("Settings for all users", "إعدادات لكل المستخدمين")
    case "LaunchAgents", "LaunchDaemons": l("Starts by itself", "تشغيل تلقائي")
    case "PrivilegedHelperTools": l("Helper program", "برنامج مساعد")
    case "Applications", "Utilities": l("Folder in Applications", "مجلد في التطبيقات")
    default: l("Files for all users", "ملفات لكل المستخدمين")
    }
  }
}

// What is known about an app that is on this Mac more than once.
enum AppCopy {
  case spare(InstalledApp)
  case used(InstalledApp)
  case unknown(InstalledApp)
}

struct AppIcon: View {
  let app: InstalledApp
  var size: CGFloat = 36
  var body: some View {
    if app.leftover == true {
      Tile(symbol: "app.dashed", color: .green6, size: size)
    } else {
      Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable()
        .frame(width: size, height: size).accessibilityHidden(true)
    }
  }
}

struct AppOrderNames: View {
  let m: Model
  var body: some View {
    Text(m.l("By Size", "حسب الحجم")).tag(AppList.Order.size)
    Text(m.l("Least Recently Opened", "الأقدم فتحًا")).tag(AppList.Order.used)
    Text(m.l("By Name", "حسب الاسم")).tag(AppList.Order.name)
  }
}

struct AppList: View {
  @Bindable var m: Model
  enum Order: String, CaseIterable { case size, used, name }
  @State private var query = ""
  var order: Order { m.appOrder }
  @State private var onlyOld = false
  var all: [InstalledApp] { m.installed ?? [] }
  var shown: [InstalledApp] {
    let found = all.filter {
      (!onlyOld || $0.old()) && (query.isEmpty || $0.name.localizedStandardContains(query))
    }
    func named(_ a: InstalledApp, _ b: InstalledApp) -> Bool {
      a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
    let sorted =
      switch order {
      case .size: found.sorted { $0.bytes == $1.bytes ? named($0, $1) : $0.bytes > $1.bytes }
      // Apps with no known date come last. Not knowing is no reason to remove one.
      case .used: found.sorted { ($0.used ?? .distantFuture) < ($1.used ?? .distantFuture) }
      case .name: found.sorted(by: named)
      }
    return InstalledApp.together(sorted)
  }
  // Searching for an app that is not offered finds it too, with the reason.
  var staying: [StayingApp] {
    guard !onlyOld else { return [] }
    let found =
      query.isEmpty
      ? m.staying
      : (m.staying + m.builtIn).filter {
        $0.name.localizedStandardContains(query)
          || $0.url.deletingPathExtension().lastPathComponent.localizedStandardContains(query)
      }
    return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  var body: some View {
    Group {
      if m.installed == nil {
        ProgressView().controlSize(.large)
          .accessibilityLabel(m.l("Reading your apps", "نقرأ تطبيقاتك"))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if all.isEmpty, m.staying.isEmpty {
        Welcome(
          symbol: Page.apps.icon, color: .neutral,
          title: m.l("No apps to remove", "لا توجد تطبيقات لإزالتها"),
          text: m.l(
            "Apps that come with macOS are not listed.", "لا تظهر هنا التطبيقات التي تأتي مع macOS."
          )
        ) { EmptyView() }
      } else if shown.isEmpty, staying.isEmpty {
        ContentUnavailableView.search(text: query)
      } else {
        list
      }
    }.searchable(text: $query, prompt: m.l("Search apps", "البحث في التطبيقات"))
      .toolbar {
        Picker(m.l("Sort", "الترتيب"), selection: $m.appOrder) { AppOrderNames(m: m) }
          .pickerStyle(.menu)
      }
      .onSubmit(of: .search) {
        m.keys.spots["apps"] = shown.first.map { AnyHashable($0.id) }
        Keyboard.release()
        m.keys.landing += 1
      }
      .task { await m.loadApps() }
      #if DEBUG
        .onAppear { query = ProcessInfo.processInfo.environment["MIKNASA_QUERY"] ?? "" }
      #endif
  }
  var list: some View {
    let most = Double(max(1, all.map(\.bytes).max() ?? 1))
    return List(selection: m.spot("apps") as Binding<URL?>) {
      if query.isEmpty {
        ForEach(m.unfinished, id: \.app) { UnfinishedNotice(m: m, left: $0).card() }
        LeftoversCard(m: m).card().listRowSeparator(.hidden).listRow(Self.leftovers)
        old
      }
      ForEach(shown) { app in
        Button {
          m.look(into: app)
        } label: {
          AppRow(m: m, app: app, share: Double(app.bytes) / most)
        }.buttonStyle(Keyed(.plain)).listRow(app.id)
          .contextMenu {
            Button(m.l("Show in Finder", "عرض في فايندر")) {
              NSWorkspace.shared.activateFileViewerSelecting([app.url])
            }
          }
      }
      if !staying.isEmpty || query.isEmpty && !onlyOld && !m.builtIn.isEmpty {
        Section {
          ForEach(staying) { StayingRow(m: m, app: $0).listRow($0.url) }
          if query.isEmpty, !m.builtIn.isEmpty { BuiltInRow(m: m) }
        } header: {
          Text(m.l("Not removed from here", "تطبيقات لا تُزال من هنا"))
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
            .padding(.top, 14).padding(.bottom, 4)
        }
      }
    }.listStyle(.inset).disabled(m.busy).listKeys(m, rows)
  }
  // The two cards above the apps are rows too, so the arrows reach them.
  static let leftovers = URL(string: "card:leftovers")!
  static let unused = URL(string: "card:unused")!
  var rows: RowKeys<URL> {
    let apps = shown
    let cards =
      query.isEmpty ? [Self.leftovers] + (all.contains { $0.old() } ? [Self.unused] : []) : []
    return RowKeys(
      name: "apps", ids: cards + apps.map(\.id) + staying.map(\.url),
      start: apps.first?.id, url: { $0.isFileURL ? $0 : nil },
      open: { id in
        if id == Self.leftovers {
          m.findLeftovers()
        } else if id == Self.unused {
          onlyOld.toggle()
        } else if let app = apps.first(where: { $0.id == id }) {
          m.look(into: app)
        } else {
          NSWorkspace.shared.activateFileViewerSelecting([id])
        }
      })
  }
  @ViewBuilder var old: some View {
    let unused = all.filter { $0.old() }
    if !unused.isEmpty {
      HStack(spacing: 14) {
        Tile(symbol: "clock.badge.xmark", color: .orange2, size: 40)
        VStack(alignment: .leading, spacing: 3) {
          Text(count(unused.count)).font(.item)
          Text(
            "\u{2068}" + m.bytes(unused.reduce(0) { $0 + $1.bytes }) + "\u{2069}"
              + m.l(" for the apps alone", " حجم التطبيقات وحدها")
          ).font(.detail).foregroundStyle(.secondary)
        }
        Spacer(minLength: 12)
        Button(onlyOld ? m.l("Show All", "عرض الكل") : m.l("Show", "عرض")) {
          onlyOld.toggle()
        }.secondaryAction()
      }.card().listRowSeparator(.hidden).padding(.bottom, 6).listRow(Self.unused)
    }
  }
  func count(_ n: Int) -> String {
    guard m.ar else {
      return m.number(n) + (n == 1 ? " app" : " apps") + " not opened for over a year"
    }
    let name =
      n == 1
      ? "تطبيق واحد لم تفتحه"
      : n == 2
        ? "تطبيقان لم تفتحهما"
        : m.number(n) + ((3...10).contains(n % 100) ? " تطبيقات" : " تطبيقًا") + " لم تفتحها"
    return name + " منذ أكثر من سنة"
  }
}

struct AppRow: View {
  let m: Model
  let app: InstalledApp
  let share: Double
  var note: String {
    let used =
      app.used.map { m.l("Last opened ", "آخر فتح ") + m.opened($0) }
      ?? m.l("No record of when it was opened", "لا يوجد سجل لآخر فتح")
    return used + (app.special ? m.l(" · Removed its own way", " · له طريقة إزالة خاصة") : "")
  }
  var body: some View {
    let copy = m.standing(app)
    HStack(spacing: 12) {
      AppIcon(app: app)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 8) {
          Text(app.name).font(.item).lineLimit(1)
          if let copy { AppBadge(m: m, app: app, copy: copy) }
        }
        if copy != nil {
          Text(m.l("In ", "في ") + m.place(app)).font(.detail).foregroundStyle(.secondary)
            .lineLimit(1)
        }
        HStack(spacing: 5) {
          if app.open.isEmpty {
            Text(note)
          } else {
            Circle().fill(.green).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(m.l("Open now", "مفتوح الآن"))
          }
        }.font(.detail).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 12)
      VStack(alignment: .trailing, spacing: 5) {
        Text(m.bytes(app.bytes)).font(.item).monospacedDigit()
        ZStack(alignment: .leading) {
          Capsule().fill(Color.primary.opacity(0.08))
          Capsule().fill(Color.accentColor).frame(width: max(4, 84 * share))
        }.frame(width: 84, height: 4).accessibilityHidden(true)
      }
      Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.tertiary).accessibilityHidden(true)
    }.padding(.vertical, 5).contentShape(Rectangle())
      .accessibilityElement(children: .combine)
  }
}

// An app that stays, with the reason and the way to it.
struct StayingRow: View {
  let m: Model
  let app: StayingApp
  var reason: String {
    switch app.reason {
    case .system:
      m.l("Part of macOS, which doesn't let it be removed.", "جزء من macOS، ولا يسمح بإزالته.")
    case .itself:
      m.l(
        "The app you are using. To remove it, quit it and drag it to the Trash.",
        "التطبيق الذي تستخدمه الآن. لإزالته أغلقه ثم اسحبه إلى السلة.")
    case .apple:
      m.l(
        "Made by Apple. If you don't need it, remove it in Finder.",
        "من Apple. إذا لم تعد تحتاج إليه فأزله من فايندر.")
    case .link:
      m.l(
        "A shortcut to an app kept elsewhere. It goes with the app it belongs to.",
        "اختصار لتطبيق محفوظ في مكان آخر، ويُزال مع التطبيق الذي يتبعه.")
    case .excluded:
      m.l("In a place you excluded in Settings.", "في مكان استثنيته من الإعدادات.")
    case .deep:
      m.l(
        "Inside another app's folder. Remove it with that app.",
        "داخل مجلد تطبيق آخر، فأزله مع ذلك التطبيق.")
    case .unread:
      m.l(
        "Miknasa can't read its details, so it can't tell which files are its own.",
        "لا تستطيع مِكْنسَة قراءة معلوماته، فلا تعرف أي الملفات تخصه.")
    }
  }
  var body: some View {
    HStack(spacing: 12) {
      Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable()
        .frame(width: 32, height: 32).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(app.name).font(.item).lineLimit(1)
        Text(reason).font(.detail).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 12)
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([app.url])
      } label: {
        Label(m.l("Show in Finder", "عرض في فايندر"), systemImage: "folder")
          .labelStyle(.iconOnly).frame(width: 24, height: 24).contentShape(Rectangle())
      }.buttonStyle(Keyed(.plain)).foregroundStyle(.secondary)
        .help(m.l("Show in Finder", "عرض في فايندر"))
    }.padding(.vertical, 5)
  }
}

// One line for all the apps of macOS, since Finder shows them in the same folder.
struct BuiltInRow: View {
  let m: Model
  var count: String {
    let n = m.builtIn.count
    guard m.ar else { return m.number(n) + " apps that come with macOS" }
    return m.number(n) + ((3...10).contains(n % 100) ? " تطبيقات" : " تطبيقًا") + " تأتي مع macOS"
  }
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "apple.logo").font(.system(size: 18)).foregroundStyle(.secondary)
        .frame(width: 32, height: 32).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(count).font(.item)
        Text(
          m.l(
            "Such as Calendar and Calculator. Finder shows them with your apps, but macOS doesn't let them be removed.",
            "مثل التقويم والحاسبة. يعرضها فايندر مع تطبيقاتك، لكن macOS لا يسمح بإزالتها.")
        ).font(.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }.padding(.vertical, 5).accessibilityElement(children: .combine)
  }
}

// Said before Xcode can be removed, because other work on the Mac depends on it.
struct BuildsCard: View {
  let m: Model
  var body: some View {
    HStack(spacing: 14) {
      Tile(symbol: "hammer.fill", color: .orange2, size: 40)
      VStack(alignment: .leading, spacing: 3) {
        Text(m.l("Building apps needs Xcode", "بناء التطبيقات يحتاج إلى Xcode")).font(.item)
        Text(
          m.l(
            "Without it, your projects stay but don't open to build, and some Terminal commands such as git may stop.",
            "بدونه تبقى مشاريعك لكن لا يمكنك بناؤها، وقد تتوقف بعض أوامر الطرفية مثل git.")
        ).font(.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }.card().accessibilityElement(children: .combine)
  }
}

struct AppBadge: View {
  let m: Model
  let app: InstalledApp
  let copy: AppCopy
  var label: (String, Color)? {
    switch copy {
    case .spare: (m.l("Extra copy", "نسخة زائدة"), .orange)
    case .used: (m.l("The one you use", "التي تستخدمها"), .green)
    case .unknown(let other):
      switch app.compare(other) {
      case .orderedAscending: (m.l("Older version", "إصدار أقدم"), .secondary)
      case .orderedDescending: (m.l("Newer version", "إصدار أحدث"), .secondary)
      case .orderedSame: nil
      }
    }
  }
  var body: some View {
    if let (text, color) = label {
      Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
        .padding(.horizontal, 8).padding(.vertical, 2)
        .background(color.opacity(0.15), in: Capsule()).fixedSize()
    }
  }
}

// Which of the copies this is, said before anything can be removed.
struct AppCopyCard: View {
  let m: Model
  let app: InstalledApp
  let copy: AppCopy
  var body: some View {
    switch copy {
    case .spare(let used):
      card(
        "checkmark", .green6, m.l("You can remove this copy", "يمكنك إزالة هذه النسخة"),
        m.l(
          "The one you use is in \(m.place(used)). It stays, with your data and settings.",
          "التي تستخدمها في \(m.place(used))، وستبقى مع بياناتك وإعداداتك."), nil)
    case .used(let spare):
      card(
        "person.fill", .yellow4, m.l("This is the copy you use", "هذه النسخة التي تستخدمها"),
        m.l(
          "The extra one is in \(m.place(spare)). Remove that one instead.",
          "النسخة الزائدة في \(m.place(spare))، فأزل تلك بدلًا منها."), spare)
    case .unknown(let other):
      card(
        "doc.on.doc.fill", .neutral,
        m.l("There is another copy of this app", "لهذا التطبيق نسخة أخرى"), facts(other), other)
    }
  }
  func facts(_ other: InstalledApp) -> String {
    let versions =
      app.version.isEmpty || other.version.isEmpty || app.compare(other) == .orderedSame
      ? ""
      : m.l(
        "This is version \(app.version) and the other is \(other.version). ",
        "إصدار هذه \u{2068}\(app.version)\u{2069} والأخرى \u{2068}\(other.version)\u{2069}. ")
    return versions
      + m.l(
        "The other is in \(m.place(other)). Not sure which you use? Open the app as you usually do, then look at the list again.",
        "الأخرى في \(m.place(other)). لا تعرف أيهما تستخدم؟ افتح التطبيق كعادتك، ثم انظر إلى القائمة من جديد."
      )
  }
  func card(
    _ symbol: String, _ color: Color, _ title: String, _ text: String, _ other: InstalledApp?
  ) -> some View {
    HStack(spacing: 14) {
      Tile(symbol: symbol, color: color, size: 40)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.item)
        Text(text).font(.detail).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 12)
      if let other {
        Button(m.l("Show the Other", "عرض الأخرى")) {
          m.leaveApp()
          m.look(into: other)
        }.secondaryAction()
      }
    }.card()
  }
}

struct AppLooking: View {
  let m: Model
  let app: InstalledApp
  var body: some View {
    TimelineView(.periodic(from: m.started, by: 1)) { time in
      let passed = max(0, time.date.timeIntervalSince(m.started))
      let phase = m.pace?.phase ?? .known
      VStack(spacing: 22) {
        AppIcon(app: app, size: 64)
        VStack(spacing: 6) {
          Text(m.taskTitle).font(.page).multilineTextAlignment(.center)
          Text(m.step.isEmpty ? found : m.step).font(.lead).foregroundStyle(.secondary)
            .monospacedDigit().contentTransition(.numericText())
            .animation(.smooth, value: m.pace?.found)
        }
        VStack(alignment: .leading, spacing: 14) {
          StepRow(
            m: m, title: m.l("Places apps usually use", "الأماكن المعتادة للتطبيقات"),
            detail: phase == .known
              ? m.pace.flatMap { pace in pace.total.map { m.of(pace.done, $0) } } ?? ""
              : m.of(m.places, m.places),
            order: 0, now: order(phase))
          StepRow(
            m: m, title: m.l("Deeper search of your library", "بحث أعمق في مكتبتك"),
            detail: phase == .deep ? m.clock(passed) : "", order: 1, now: order(phase))
          StepRow(
            m: m, title: m.l("Checking and measuring each file", "التأكد من كل ملف وقياسه"),
            detail: phase == .sizing
              ? m.pace.flatMap { pace in pace.total.map { m.of(pace.done, $0) } } ?? "" : "",
            order: 2, now: order(phase))
        }.card()
        VStack(spacing: 8) {
          // Only earlier searches can say how far this one is.
          if m.usualLook > 0 {
            ProgressView(value: min(0.97, passed / max(m.usualLook, 1)))
          } else {
            ProgressView().progressViewStyle(.linear)
          }
          HStack {
            Label(
              m.l("Nothing is being moved.", "لا يُنقل أي شيء الآن."),
              systemImage: "checkmark.shield")
            Spacer()
            Text(rest(passed))
          }.font(.detail).foregroundStyle(.secondary)
        }
        if m.cancellable {
          Button(m.l("Cancel", "إلغاء")) { m.job?.cancel() }.secondaryAction()
            .keyboardShortcut(.cancelAction)
        }
      }.padding(32).frame(maxWidth: 560).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
  func order(_ phase: Pace.Phase) -> Int { phase == .sizing ? 2 : phase == .deep ? 1 : 0 }
  var found: String {
    guard let n = m.pace?.found, n > 0 else {
      return m.l("Looking in your library", "نبحث في مكتبتك")
    }
    return m.l("Found so far: ", "وجدنا حتى الآن: ") + m.items(n)
  }
  func rest(_ passed: Double) -> String {
    guard m.usualLook > 0 else {
      return m.l("Some apps take a minute or more", "تحتاج بعض التطبيقات دقيقة أو أكثر")
    }
    return passed > m.usualLook + 5
      ? m.l("Longer than usual, still looking", "أطول من المعتاد، وما زلنا نبحث")
      : m.l("Usually about ", "يستغرق عادة نحو ") + m.clock(m.usualLook)
  }
}

// One level below the list: what would go, or what happened.
struct AppPage: View {
  let m: Model
  var body: some View {
    if let app = m.app {
      Group {
        if m.appReview.official {
          AppOwn(m: m, app: app)
        } else if let finished = m.apps.finished {
          if finished.count == 0 {
            AppStayed(m: m, app: app, finished: finished)
          } else {
            AppDone(m: m, app: app, finished: finished)
          }
        } else if m.apps.scan?.files.isEmpty == false {
          AppFiles(m: m, app: app)
        } else {
          Welcome(
            symbol: "checkmark", color: .green6,
            title: m.l("Nothing left", "لم يبقَ شيء"),
            text: m.l("This app has no more files here.", "لا توجد ملفات أخرى لهذا التطبيق.")
          ) {
            Button(m.l("Back to Apps", "العودة إلى التطبيقات")) { m.leaveApp() }.primaryAction()
          }
        }
      }.navigationTitle(app.name)
    }
  }
}

struct AppFiles: View {
  let m: Model
  let app: InstalledApp
  @State private var plan: TrashPlan?
  var files: [Candidate] { m.apps.scan?.files ?? [] }
  func part(_ part: AppPart) -> [Candidate] { files.filter { $0.group == part.rawValue } }
  func sum(_ files: [Candidate]) -> UInt64 { files.reduce(0) { $0 + $1.bytes } }
  // Pressing the button is the choice of the app and of what is surely its own. The rest counts
  // only when it was ticked.
  // For an app that is already gone nothing is chosen ahead.
  var chosen: [Candidate] {
    left ? m.apps.selected : part(.sure) + m.apps.selected.filter { $0.group != "sure" }
  }
  var left: Bool { app.leftover == true }
  var gone: Bool { !files.contains { $0.kind == .app } }
  static let colors: [AppPart: Color] = [.sure: .blue1, .data: .green6, .check: .yellow4]
  func title(_ part: AppPart) -> String {
    switch part {
    case .sure:
      gone
        ? m.l("Its files", "ملفاته")
        : files.count == 1
          ? m.l("The app alone", "التطبيق وحده") : m.l("App and its files", "التطبيق وملفاته")
    case .data: m.l("Your data", "بياناتك")
    case .check: m.l("Check first", "راجعه أولًا")
    }
  }
  func text(_ part: AppPart) -> String {
    switch part {
    case .sure:
      left
        ? m.l("No app here uses them", "لا يستخدمها تطبيق هنا")
        : files.count == 1 && !gone ? "" : m.l("Safe to remove with it", "تُزال معه بأمان")
    case .data: m.l("Stays unless you tick it", "تبقى ما لم تحددها")
    case .check: m.l("Maybe not only for this app", "قد لا يخص هذا التطبيق وحده")
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        header
        if !gone, let copy = m.standing(app) { AppCopyCard(m: m, app: app, copy: copy) }
        if !gone, app.builds, m.copies(of: app).isEmpty { BuildsCard(m: m) }
        if files.count > 1 {
          PartsBar(
            m: m,
            parts: AppPart.allCases.map {
              .init(
                id: $0.rawValue, title: title($0), bytes: sum(part($0)), color: Self.colors[$0]!)
            }, legend: false)
        }
        ForEach(AppPart.allCases, id: \.self) { item in
          if !part(item).isEmpty { section(item) }
        }
        notes
      }.padding(.horizontal, 28).padding(.vertical, 20).frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .rowKeys(m, rows)
    }
    .answers(m, .trash) { m.prepare(chosen, from: m.apps) { plan = $0 } }
    .safeAreaInset(edge: .bottom, spacing: 0) { bar }
    .sheet(item: $plan) { AppConfirm(m: m, app: app, plan: $0) }
    #if DEBUG
      .onAppear {
        let state = ProcessInfo.processInfo.environment
        if state["MIKNASA_STATE"] == "appConfirm" || state["MIKNASA_THEN"] == "ticked" {
          m.prepare(chosen, from: m.apps) { plan = $0 }
        }
      }
    #endif
  }
  var header: some View {
    HStack(spacing: 16) {
      AppIcon(app: app, size: 60)
      VStack(alignment: .leading, spacing: 3) {
        Text(app.name).font(.page)
        Text(
          gone
            ? left
              ? about
              : m.l("The app is gone. These files are left.", "أُزيل التطبيق وبقيت هذه الملفات.")
            : "\u{2068}" + m.bytes(sum(files)) + "\u{2069}"
              + (files.count == 1 ? "" : m.l(" with its files", " مع ملفاته"))
              + (app.used.map { m.l(" · Last opened ", " · آخر فتح ") + m.opened($0) } ?? "")
        ).font(.lead).foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
    }
  }
  var about: String {
    "\u{2068}" + m.bytes(sum(files)) + "\u{2069} · " + m.items(files.count)
      + (part(.sure).isEmpty && part(.data).isEmpty
        ? m.l(" · We are not sure of its app", " · لسنا متأكدين من تطبيقها")
        : m.l(" · The app is no longer here", " · لم يعد التطبيق هنا"))
  }
  func section(_ item: AppPart) -> some View {
    let files = part(item)
    return VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        RoundedRectangle(cornerRadius: 3).fill(Self.colors[item]!).frame(width: 10, height: 10)
          .accessibilityHidden(true)
        Text(title(item)).font(.system(size: 15, weight: .semibold))
          .accessibilityAddTraits(.isHeader)
        Text(text(item)).font(.detail).foregroundStyle(.secondary)
        Spacer()
        if sum(files) > 0 {
          Text(m.bytes(sum(files))).font(.detail).foregroundStyle(.secondary).monospacedDigit()
        }
        if left, item == .sure, files.count > 1 { selectAll(files) }
      }.padding(.horizontal, 4)
      VStack(spacing: 10) {
        ForEach(files) { file in
          if file != files.first { Divider() }
          AppFileRow(m: m, file: file, optional: optional(file))
            .padding(.horizontal, 6).padding(.vertical, 3).keyRow(file.id)
        }
      }.card(14)
    }
  }
  func optional(_ file: Candidate) -> Bool { left || file.group != AppPart.sure.rawValue }
  // Selecting everything takes only what is surely its own. Data is ticked one by one.
  var rows: RowKeys<URL> {
    RowKeys(
      name: "app", ids: AppPart.allCases.flatMap(part).map(\.id), url: { $0 },
      tick: { id in
        guard let file = files.first(where: { $0.id == id }), optional(file) else {
          return NSSound.beep()
        }
        m.apps.selection.formSymmetricDifference([id])
      },
      all: { if left { m.apps.selection.formUnion(part(.sure).map(\.id)) } })
  }
  func selectAll(_ files: [Candidate]) -> some View {
    let ids = Set(files.map(\.id))
    let all = ids.isSubset(of: m.apps.selection)
    return Button(all ? m.l("Select None", "إلغاء التحديد") : m.l("Select All", "تحديد الكل")) {
      if all { m.apps.selection.subtract(ids) } else { m.apps.selection.formUnion(ids) }
    }.buttonStyle(Keyed(.link))
  }
  @ViewBuilder var notes: some View {
    let lines: [(String, String)] = [
      m.appReview.held && (gone || m.copies(of: app).isEmpty)
        ? (
          "doc.on.doc",
          m.l(
            "Another copy of this app may be using its files, so they stay.",
            "قد تستخدم نسخة أخرى من التطبيق ملفاته، لذلك تبقى.")
        ) : nil,
      m.appReview.system > 0
        ? (
          "person.2",
          m.l(
            "Files for all users stay: ", "ملفات لكل المستخدمين تبقى: ")
            + m.number(m.appReview.system)
        ) : nil,
      !gone && app.mobile
        ? (
          "ipad",
          m.l(
            "An iPhone or iPad app. macOS keeps its data under a hidden name, so it may stay.",
            "تطبيق آيفون أو آيباد. يحفظ macOS بياناته باسم غير ظاهر، لذلك قد تبقى.")
        ) : nil,
      left && files.contains(where: \.starts)
        ? (
          "power",
          m.l(
            "What starts by itself is stopped first.", "نوقف ما يعمل تلقائيًا قبل نقله.")
        ) : nil,
      left && files.contains(where: \.forAll)
        ? (
          "lock",
          m.l(
            "macOS may ask for your password to move files for all users.",
            "قد يطلب macOS كلمة مرورك لنقل ملفات كل المستخدمين.")
        ) : nil,
      app.shared && !gone
        ? (
          "lock",
          m.l(
            "macOS may ask for your password to move this app.",
            "قد يطلب macOS كلمة مرورك لنقل هذا التطبيق.")
        ) : nil,
    ].compactMap { $0 }
    if !lines.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(lines, id: \.1) { Label($0.1, systemImage: $0.0) }
      }.font(.detail).foregroundStyle(.secondary).padding(.horizontal, 4)
    }
  }
  var bar: some View {
    let extra = m.apps.selected.filter { $0.group != "sure" }
    let hasData = !part(.data).isEmpty
    let data = extra.contains { $0.group == "data" }
    return ActionBar {
      if !extra.isEmpty {
        Label(
          data
            ? m.l("Includes your data", "تشمل بياناتك")
            : m.l("Includes what you ticked", "تشمل ما حددته"),
          systemImage: data ? "exclamationmark.triangle" : "checkmark.circle"
        ).font(.detail).foregroundStyle(data ? .orange : .secondary)
      } else if hasData {
        Text(m.l("Your data stays", "بياناتك تبقى")).font(.detail).foregroundStyle(.secondary)
      } else if left, chosen.isEmpty {
        Text(m.l("Choose what to remove", "حدّد ما تريد إزالته")).font(.detail)
          .foregroundStyle(.secondary)
      }
    } trailing: {
      Button {
        m.prepare(chosen, from: m.apps) { plan = $0 }
      } label: {
        Text(
          (gone
            ? m.l("Move to Trash", "نقل إلى السلة")
            : files.count == 1
              ? m.l("Remove App", "أزل التطبيق")
              : m.l("Remove App and Its Files", "أزل التطبيق وملفاته"))
            + (sum(chosen) == 0 ? "" : " · \u{2068}" + m.bytes(sum(chosen)) + "\u{2069}")
        ).fontWeight(.semibold)
      }.primaryAction().disabled(chosen.isEmpty)
    }
  }
}

struct AppFileRow: View {
  let m: Model
  let file: Candidate
  let optional: Bool
  var place: String {
    let home = Model.home.path
    let path = file.url.path
    return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
  }
  var body: some View {
    HStack(spacing: 12) {
      if optional {
        Toggle(
          m.name(file),
          isOn: Binding(
            get: { m.apps.selection.contains(file.id) },
            set: {
              if $0 { m.apps.selection.insert(file.id) } else { m.apps.selection.remove(file.id) }
            })
        ).toggleStyle(KeyedToggle(.checkbox)).labelsHidden()
      } else {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.blue1)
          .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(m.name(file)).font(.item)
        Text("\u{2068}" + place + "\u{2069}").font(.detail).foregroundStyle(.secondary)
          .lineLimit(1).truncationMode(.middle).help(file.url.path)
        if file.group == "check" {
          Text(
            m.l(
              "Only the name looks related. Open it before you decide.",
              "الاسم وحده يبدو مرتبطًا. اطّلع عليه قبل أن تقرر.")
          ).font(.detail).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 12)
      // macOS would ask about private data just to measure another app's container.
      Text(file.bytes > 0 ? m.bytes(file.bytes) : m.l("Size not known", "الحجم غير معروف"))
        .font(file.bytes > 0 ? .item : .detail).monospacedDigit()
        .foregroundStyle(file.bytes > 0 ? .primary : .secondary)
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
      } label: {
        Label(m.l("Show in Finder", "عرض في فايندر"), systemImage: "folder")
          .labelStyle(.iconOnly).frame(width: 24, height: 24).contentShape(Rectangle())
      }.buttonStyle(Keyed(.plain)).foregroundStyle(.secondary)
        .help(m.l("Show in Finder", "عرض في فايندر"))
    }
  }
}

struct AppConfirm: View {
  let m: Model
  let app: InstalledApp
  let plan: TrashPlan
  @State private var all = false
  @State private var running = false
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    let bytes = plan.files.reduce(0) { $0 + $1.bytes }
    let gone = !plan.files.contains { $0.kind == .app }
    let moved = Set(plan.files.map(\.id))
    let data = (m.apps.scan?.files ?? []).filter { $0.group == "data" }
    let staying = data.filter { !moved.contains($0.id) }
    VStack(alignment: .leading, spacing: 20) {
      HStack(alignment: .top, spacing: 16) {
        AppIcon(app: app, size: 52)
        VStack(alignment: .leading, spacing: 4) {
          Text(
            gone
              ? m.l(
                "Move the files of \(app.name) to the Trash?",
                "نقل ملفات \u{2068}\(app.name)\u{2069} إلى السلة؟")
              : m.l("Remove \(app.name)?", "إزالة \u{2068}\(app.name)\u{2069}؟")
          ).font(.system(size: 20, weight: .semibold))
          if !gone, !m.copies(of: app).isEmpty {
            Text(m.l("The copy in ", "النسخة التي في ") + m.place(app))
          }
          Text(
            m.l(
              "You can put it back until you empty the Trash.",
              "يمكنك الاسترجاع ما لم تُفرغ السلة.")
          ).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
      }
      VStack(spacing: 12) {
        line(
          "trash.fill", .secondary,
          gone
            ? m.l("Its files go to the Trash", "ملفاته إلى السلة")
            : plan.files.count == 1
              ? m.l("The app goes to the Trash", "التطبيق إلى السلة")
              : m.l("App and its files go to the Trash", "التطبيق وملفاته إلى السلة"), bytes)
        if data.count > staying.count {
          Divider()
          line(
            "exclamationmark.triangle.fill", .orange,
            m.l("This includes your data", "يشمل ذلك بياناتك"),
            data.filter { moved.contains($0.id) }.reduce(0) { $0 + $1.bytes })
        }
        if !staying.isEmpty {
          Divider()
          line(
            "checkmark.shield.fill", .green, m.l("Your data stays", "بياناتك تبقى"),
            staying.reduce(0) { $0 + $1.bytes })
        }
      }.card()
      if all {
        List(plan.files) { file in
          HStack {
            Text("\u{2068}" + file.url.path + "\u{2069}").lineLimit(1).truncationMode(.middle)
              .help(file.url.path)
            Spacer()
            if file.bytes > 0 {
              Text(m.bytes(file.bytes)).foregroundStyle(.secondary).monospacedDigit()
            }
          }
        }.frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      }
      if running {
        Label(
          m.l(
            "\(app.name) is open. Save your work there, then quit it.",
            "\u{2068}\(app.name)\u{2069} مفتوح. احفظ عملك فيه ثم أغلقه."),
          systemImage: "exclamationmark.circle"
        ).font(.detail).foregroundStyle(.orange)
      } else if plan.left > 0 {
        Label(
          m.items(plan.left) + m.l(" gone or changed, so left out.", " اختفت أو تغيّرت، فاستُبعدت."),
          systemImage: "clock.badge.exclamationmark"
        ).font(.detail).foregroundStyle(.secondary)
      }
      HStack(spacing: 10) {
        Button(
          all
            ? m.l("Hide Files", "إخفاء الملفات")
            : m.l("Show Files", "عرض الملفات") + " (" + m.number(plan.files.count) + ")"
        ) { all.toggle() }.buttonStyle(Keyed(.link))
        Spacer()
        Button(m.l("Cancel", "إلغاء")) { dismiss() }.secondaryAction()
          .keyboardShortcut(.cancelAction)
        if running {
          // Asks the app to quit, as its own menu does. It may still ask about unsaved work.
          Button(m.l("Quit \(app.name)", "إغلاق \u{2068}\(app.name)\u{2069}")) {
            for copy in app.open { copy.terminate() }
          }.primaryAction().keyboardShortcut(.defaultAction)
        } else {
          Button(m.l("Move to Trash", "نقل إلى السلة")) {
            dismiss()
            m.remove(app, plan.files)
          }.primaryAction().keyboardShortcut(.defaultAction)
        }
      }
    }.padding(24).frame(width: 540)
      .task {
        while !Task.isCancelled {
          running = !app.open.isEmpty
          try? await Task.sleep(for: .milliseconds(500))
        }
      }
  }
  func line(_ symbol: String, _ color: Color, _ title: String, _ bytes: UInt64) -> some View {
    HStack(spacing: 12) {
      Image(systemName: symbol).foregroundStyle(color).font(.system(size: 17)).frame(width: 22)
        .accessibilityHidden(true)
      Text(title).font(.item)
      Spacer()
      if bytes > 0 { Text(m.bytes(bytes)).foregroundStyle(.secondary).monospacedDigit() }
    }
  }
}

struct AppDone: View {
  let m: Model
  let app: InstalledApp
  let finished: Results.Finished
  @State private var details = false
  var body: some View {
    let left = m.unfinished.first { $0.app == app }
    let locked = Set(left?.files.map(\.id) ?? [])
    let data = (m.apps.scan?.files ?? []).filter {
      $0.group == "data" && !locked.contains($0.id)
    }
    let whole = finished.moved.contains { $0.kind == .app }
    // What failed stays selected, so this is what the person asked for and did not get.
    let shared = app.leftover == true ? m.apps.selected.filter(\.forAll).count : 0
    GeometryReader { area in
      ScrollView {
        VStack(spacing: 22) {
          VStack(spacing: 14) {
            Image(systemName: "checkmark").font(.system(size: 26, weight: .bold))
              .foregroundStyle(.white).frame(width: 56, height: 56)
              .background(Color.green.gradient, in: Circle()).accessibilityHidden(true)
            VStack(spacing: 6) {
              Text(title(whole, some: app.leftover == true && (shared > 0 || left != nil))).font(
                .page)
              Text(
                "\u{2068}" + m.bytes(finished.bytes) + "\u{2069}"
                  + (finished.emptied
                    ? m.l(" cleaned for good.", " حُذفت نهائيًا.")
                    : m.l(" comes back when you empty it.", " تعود إليك عند إفراغها."))
              ).font(.lead).foregroundStyle(.secondary)
            }.multilineTextAlignment(.center)
          }
          VStack(alignment: .leading, spacing: 16) {
            DiskMeter(m: m, returning: finished.emptied ? 0 : finished.bytes)
            if !finished.emptied {
              Divider()
              HStack(spacing: 12) {
                Tile(symbol: "trash.fill", color: .neutral)
                VStack(alignment: .leading, spacing: 2) {
                  Text(m.l("Empty the Trash", "أفرغ السلة")).font(.item)
                  Text(
                    m.l(
                      "Changed your mind? Put it back from there first.",
                      "غيّرت رأيك؟ استرجعه منها قبل الإفراغ.")
                  ).font(.detail).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Button(m.l("Open Trash", "فتح السلة")) { m.openTrash() }.primaryAction()
                  .keyboardShortcut(.defaultAction)
              }
            } else if m.saved.worthShowing {
              Divider()
              SavedRow(m: m, last: finished.bytes)
            }
          }.card(20)
          if !data.isEmpty {
            HStack(spacing: 12) {
              Tile(symbol: "person.crop.square.fill", color: .green6)
              VStack(alignment: .leading, spacing: 2) {
                Text(m.l("Your data is still on this Mac", "بياناتك ما زالت على الجهاز")).font(
                  .item)
                Text(
                  m.l(
                    "Ready if you install the app again", "تجدها إذا ثبّتّ التطبيق من جديد")
                ).font(.detail).foregroundStyle(.secondary)
              }
              Spacer(minLength: 12)
              Button(m.l("Show", "عرض")) {
                NSWorkspace.shared.activateFileViewerSelecting(data.map(\.url))
              }.secondaryAction()
            }.card(20)
          }
          if let left {
            UnfinishedNotice(m: m, left: left).card(20)
          }
          if shared > 0 { SharedStayed(m: m, count: shared, finder: finished.finder).card(20) }
          if app.leftover == true,
            finished.moved.contains(where: { $0.url.path.contains("/LaunchDaemons/") })
          {
            Label(
              m.l(
                "Restart your Mac to stop what was running for all users.",
                "أعد تشغيل الجهاز ليتوقف ما كان يعمل لكل المستخدمين."),
              systemImage: "arrow.clockwise"
            ).font(.detail).foregroundStyle(.secondary)
          }
          if !finished.failed.isEmpty, !finished.locked {
            Button(
              m.l("Some items stayed in place. See why", "بقيت بعض العناصر في مكانها. اعرف السبب")
            ) { details = true }.buttonStyle(Keyed(.link))
          }
          Button(
            app.leftover == true && m.leftovers != nil
              ? m.l("Back to the List", "العودة إلى القائمة")
              : m.l("Back to Apps", "العودة إلى التطبيقات")
          ) { m.leaveApp() }.secondaryAction()
        }.padding(.horizontal, 32).padding(.vertical, 20).frame(maxWidth: 620)
          .frame(maxWidth: .infinity, minHeight: area.size.height)
      }
    }.sheet(isPresented: $details) { NotMoved(m: m, lines: finished.failed) }
  }
  func title(_ whole: Bool, some: Bool) -> String {
    let name = "\u{2068}" + app.name + "\u{2069}"
    if finished.emptied { return m.l("\(app.name) is gone", "أُزيل \(name)") }
    if some {
      return m.l(
        "Some files of \(app.name) are in the Trash", "بعض ملفات \(name) في السلة الآن")
    }
    return whole
      ? m.l("\(app.name) is in the Trash", "\(name) في السلة الآن")
      : m.l("The files of \(app.name) are in the Trash", "ملفات \(name) في السلة الآن")
  }
}

// Nothing moved, because the app itself could not.
struct AppStayed: View {
  let m: Model
  let app: InstalledApp
  let finished: Results.Finished
  @State private var details = false
  var text: String {
    if finished.finder {
      return m.l(
        app.leftover == true
          ? "Finder has to move these files. In Settings, turn on Finder under Miknasa, then try again."
          : "Finder has to move this app. In Settings, turn on Finder under Miknasa, then try again.",
        app.leftover == true
          ? "هذه الملفات ينقلها فايندر. فعّل فايندر تحت مِكْنسَة في الإعدادات، ثم أعد المحاولة."
          : "هذا التطبيق ينقله فايندر. فعّل فايندر تحت مِكْنسَة في الإعدادات، ثم أعد المحاولة.")
    }
    return finished.locked
      ? m.l(
        "macOS did not get your OK, so nothing was touched. Try again and enter your Mac password when it asks.",
        "لم تصل موافقتك إلى macOS، فلم نلمس شيئًا. أعد المحاولة واكتب كلمة مرور جهازك حين يطلبها.")
      : app.leftover == true
        ? m.l("The files are still in place.", "ما زالت الملفات في مكانها.")
        : m.l("Its files stayed too.", "وبقيت ملفاته كما هي.")
  }
  var body: some View {
    Welcome(
      symbol: finished.locked ? "lock.fill" : "exclamationmark", color: .yellow4,
      title: m.l("\(app.name) was not moved", "لم يُنقل \u{2068}\(app.name)\u{2069}"), text: text
    ) {
      if finished.finder {
        Button(m.l("Open Settings", "فتح الإعدادات")) { Access.openSettings(.automation) }
          .secondaryAction()
      } else if !finished.locked {
        Button(m.l("See Why", "اعرف السبب")) { details = true }.secondaryAction()
      } else {
        Button(m.l("Show in Finder", "عرض في فايندر")) {
          NSWorkspace.shared.activateFileViewerSelecting(
            app.leftover == true ? m.apps.selected.map(\.url) : [app.url])
        }.secondaryAction()
      }
      if let left = m.unfinished.first(where: { $0.app == app }) {
        Button(m.l("Finish…", "إكمال الإزالة…")) { m.finishing = left.app }.secondaryAction()
      }
      Button(m.l("Try Again", "أعد المحاولة")) { m.tryAgain() }.primaryAction()
        .keyboardShortcut(.defaultAction)
    }.sheet(isPresented: $details) { NotMoved(m: m, lines: finished.failed) }
  }
}

// Files of a removed app that macOS still locks. Stays in sight until they are gone.
struct UnfinishedNotice: View {
  let m: Model
  let left: Unfinished
  var body: some View {
    HStack(spacing: 14) {
      Tile(symbol: "lock.fill", color: .orange2, size: 40)
      VStack(alignment: .leading, spacing: 3) {
        Text(
          m.l(
            "Files of \(left.app.name) are still here",
            "بقيت ملفات من \u{2068}\(left.app.name)\u{2069}")
        ).font(.item)
        Text(
          m.items(left.files.count) + " · \u{2068}" + m.bytes(left.bytes) + "\u{2069}"
            + m.l(" · macOS needs one permission", " · يحتاج macOS إلى إذن واحد")
        ).font(.detail).foregroundStyle(.secondary)
      }.fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 12)
      Button(m.l("Finish…", "إكمال الإزالة…")) { m.finishing = left.app }.secondaryAction()
    }
  }
}

// The one permission that frees them, and then the move itself.
struct FinishSheet: View {
  let m: Model
  let left: Unfinished
  @State private var full = Access.full
  @State private var opened = false
  var title: String {
    if full { return m.l("Ready to finish", "جاهزون لإكمال الإزالة") }
    return opened
      ? m.l("Now reopen Miknasa", "الآن أعد فتح مِكْنسَة")
      : m.l("One permission to finish", "إذن واحد لإكمال الإزالة")
  }
  var about: String {
    if full { return m.l("Miknasa has the permission now.", "حصلت مِكْنسَة على الإذن.") }
    return opened
      ? m.l(
        "Turned on the switch? It takes effect once Miknasa opens again. You come back right here.",
        "فعّلت المفتاح؟ يسري الإذن بعد إعادة فتح مِكْنسَة، وستعود إلى هنا مباشرة.")
      : m.l(
        "macOS locks the private folders of apps, even after the app is gone.",
        "يقفل macOS المجلدات الخاصة بالتطبيقات، حتى بعد إزالة التطبيق.")
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 14) {
        Tile(
          symbol: full ? "checkmark" : opened ? "arrow.clockwise" : "lock.fill",
          color: full ? .green6 : opened ? .blue1 : .orange2, size: 48)
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.page)
          Text(about).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      ScrollView {
        VStack(spacing: 10) {
          ForEach(left.files) { file in
            HStack(spacing: 12) {
              VStack(alignment: .leading, spacing: 2) {
                Text(m.name(file)).font(.item)
                Text("\u{2068}" + file.url.lastPathComponent + "\u{2069}").font(.detail)
                  .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
              }
              Spacer(minLength: 12)
              Text(m.bytes(file.bytes)).font(.item).monospacedDigit()
            }
          }
        }.card()
      }.frame(maxHeight: 190).fixedSize(horizontal: false, vertical: true)
      if !full { steps }
      buttons
    }.padding(28).frame(width: 520)
      .task {
        #if DEBUG
          // Plays the two later steps for pictures.
          if Sandbox.denies("reopen") { opened = true }
          if Sandbox.denies("granted") {
            full = true
            return
          }
        #endif
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(1.5))
          full = Access.full
        }
      }
  }
  var steps: some View {
    VStack(alignment: .leading, spacing: 12) {
      step(
        1,
        m.l(
          "Open Settings at Full Disk Access.", "افتح الإعدادات على صفحة «الوصول الكامل إلى القرص»."
        ))
      step(2, m.l("Turn on Miknasa’s switch.", "فعّل المفتاح بجانب مِكْنسَة."))
      step(
        3,
        m.l(
          "Reopen Miknasa. It brings you back here.", "أعد فتح مِكْنسَة، وستعود بك إلى هنا."))
      Text(
        m.l(
          "You can turn it off again when you are done.", "تستطيع إيقافه بعد الانتهاء.")
      ).font(.detail).foregroundStyle(.secondary)
    }
  }
  func step(_ n: Int, _ text: String) -> some View {
    HStack(spacing: 10) {
      if opened, n < 2 {
        Image(systemName: "checkmark.circle.fill").font(.system(size: 20))
          .foregroundStyle(.green).accessibilityLabel(m.l("Done", "تم"))
      } else {
        Text(m.number(n)).font(.system(size: 11, weight: .semibold)).frame(width: 20, height: 20)
          .background(Color.primary.opacity(0.1), in: Circle())
      }
      Text(text).fixedSize(horizontal: false, vertical: true)
    }.accessibilityElement(children: .combine)
  }
  var buttons: some View {
    HStack(spacing: 10) {
      Button(m.l("Keep These Files", "أبقِ هذه الملفات")) { m.forget(left) }.buttonStyle(
        Keyed(.link))
      Spacer()
      Button(m.l("Not Now", "ليس الآن")) { m.finishing = nil }.secondaryAction()
        .keyboardShortcut(.cancelAction)
      if full {
        Button(m.l("Show in Finder", "عرض في فايندر")) {
          NSWorkspace.shared.activateFileViewerSelecting(left.files.map(\.url))
        }.secondaryAction()
        Button(m.l("Move to Trash", "نقل إلى السلة")) { m.finish(left) }.primaryAction()
          .keyboardShortcut(.defaultAction).disabled(m.busy)
      } else if opened {
        Button(m.l("Reopen Miknasa", "أعد فتح مِكْنسَة")) {
          AppLanguage.restart {
            m.notice = m.l("Quit and reopen Miknasa.", "أغلق مِكْنسَة وافتحها من جديد.")
          }
        }.primaryAction().keyboardShortcut(.defaultAction).disabled(m.busy)
      } else {
        Button(m.l("Open Settings", "فتح الإعدادات")) {
          opened = true
          // macOS may reopen the app by itself, so this is noted now.
          UserDefaults.standard.set(true, forKey: Unfinished.back)
          Access.openSettings(.disk)
        }.primaryAction().keyboardShortcut(.defaultAction)
      }
    }
  }
}

struct AppOwn: View {
  let m: Model
  let app: InstalledApp
  var body: some View {
    let remover = InstalledApp.remover(app.url, app.name)
    Welcome(
      symbol: "lock.shield.fill", color: .neutral,
      title: m.l(
        "\(app.name) is removed its own way", "لـ\u{2068}\(app.name)\u{2069} طريقة إزالة خاصة"),
      text: remover == nil && app.leftover == true
        ? m.l(
          "Parts of it reach deep into macOS. Get the uninstaller from its maker’s site, or install the app again and remove it from its own menus.",
          "تعمل أجزاء منه في عمق النظام. نزّل أداة الإزالة من موقع الشركة، أو ثبّت التطبيق من جديد ثم أزله من قوائمه."
        )
        : remover == nil
          ? m.l(
            "It works deep inside macOS, so removing only its files could cause problems. Look for Uninstall in the app’s menus or on its maker’s site.",
            "يعمل هذا التطبيق في عمق النظام، وإزالة ملفاته وحدها قد تسبب مشاكل. ابحث عن «إزالة التثبيت» في قوائم التطبيق أو موقع الشركة."
          )
          : m.l(
            "Its maker includes an uninstaller that removes everything properly.",
            "وفّرت الشركة أداة تزيله بالكامل وبشكل صحيح.")
    ) {
      if app.leftover == true {
        Button(m.l("Back to the List", "العودة إلى القائمة")) { m.leaveApp() }.secondaryAction()
      } else {
        Button(m.l("Back to Apps", "العودة إلى التطبيقات")) { m.leaveApp() }.secondaryAction()
      }
      if let remover {
        Button(m.l("Show Its Uninstaller", "عرض أداة الإزالة")) {
          NSWorkspace.shared.activateFileViewerSelecting([remover])
        }.primaryAction()
      } else if app.leftover != true {
        Button(m.l("Open the App", "فتح التطبيق")) { NSWorkspace.shared.open(app.url) }
          .primaryAction()
      }
    }
  }
}

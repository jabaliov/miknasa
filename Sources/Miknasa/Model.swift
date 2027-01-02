import SwiftUI

enum Page: Int, CaseIterable, Identifiable {
  case clean, find, disk, tools, history, apps
  var id: Int { rawValue }
  var icon: String {
    switch self {
    case .clean: "sparkles"
    case .find: "doc.on.doc"
    case .disk: "chart.bar.xaxis"
    case .tools: "wrench.and.screwdriver"
    case .history: "clock.arrow.circlepath"
    case .apps: "xmark.app"
    }
  }
  func name(_ ar: Bool) -> String {
    switch self {
    case .clean: ar ? "تنظيف الجهاز" : "Clean Up"
    case .find: ar ? "الملفات المكررة والكبيرة" : "Duplicates & Large Files"
    case .disk: ar ? "استخدام المساحة" : "Storage Use"
    case .tools: ar ? "أدوات إضافية" : "More Tools"
    case .history: ar ? "السجل" : "History"
    case .apps: ar ? "إزالة التطبيقات" : "Remove Apps"
    }
  }
}
struct Activity: Codable {
  var date = Date()
  let event: String
  let value: String
  var bytes: UInt64?
  // Read again each time because an assistant session may have added entries.
  static var saved: [Activity] {
    (try? JSONDecoder().decode(
      [Activity].self, from: UserDefaults.standard.data(forKey: "activity2") ?? Data())) ?? []
  }
  @discardableResult static func add(
    _ event: String, _ value: String, bytes: UInt64? = nil
  ) -> [Activity] {
    let entry = Activity(event: event, value: value, bytes: bytes)
    let entries = Array(([entry] + saved).prefix(30))
    UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: "activity2")
    return entries
  }
}
struct ReviewFilter {
  var query = ""
  var byName = false
  var selectedOnly = false
  func visible(_ files: [Candidate], _ selection: Set<URL>) -> [Candidate] {
    let result = files.filter {
      selectedOnly
        ? selection.contains($0.url)
        : query.isEmpty || $0.url.path.localizedCaseInsensitiveContains(query)
    }
    return byName
      ? result.sorted {
        $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent)
          == .orderedAscending
      } : result
  }
}

// One list of findings with its own selection, so cleaning and searching never mix.
@MainActor @Observable final class Results {
  struct Finished {
    let count: Int
    let bytes: UInt64
    let failed: [String]
    // Finder was not allowed to help.
    var finder = false
    // Everything that stayed is waiting for a permission, and nothing else is wrong.
    var locked = false
    var moved: [Candidate] = []
    // Everything from this clean up left the Trash for good, so its space is back.
    var emptied = false
  }
  // Grouped once for each change. Sorting thousands of paths on every click would be felt.
  var scan: Scan? { didSet { groups = Scan.groups(scan?.files ?? []) } }
  private(set) var groups: [Scan.Group] = []
  var selection = Set<URL>()
  var filter = ReviewFilter()
  var finished: Finished?
  var selected: [Candidate] { scan?.files.filter { selection.contains($0.id) } ?? [] }
  func show(_ scan: Scan?) {
    self.scan = scan
    selection = []
    filter = ReviewFilter()
    finished = nil
  }
  // Leaves the oldest file of each group of exact duplicates unselected.
  func selectExtraCopies() {
    let groups = Dictionary(
      grouping: (scan?.files ?? []).filter { $0.kind == .duplicate }, by: \.group)
    for files in groups.values {
      let ordered = files.sorted { ($0.modified, $0.url.path) < ($1.modified, $1.url.path) }
      selection.remove(ordered[0].id)
      selection.formUnion(ordered.dropFirst().map(\.id))
    }
  }
}

@MainActor @Observable final class Model {
  enum Stage: Int { case basics, download, deep }
  // One level below a page. It is emptied before the page underneath is replaced, or the
  // system would keep showing the old list.
  enum Route: Hashable {
    case bucket(Bucket)
    case found
    case app
    case leftovers
  }
  var page: Page? = .clean { didSet { if page != oldValue { path = [] } } }
  var path: [Route] = []
  let keys = KeyState()
  var appOrder = AppList.Order.size
  let clean = Results()
  let find = Results()
  // The app being removed and its files. The list of installed apps stays until it is read again.
  let apps = Results()
  var app: InstalledApp?
  var appReview = AppReview()
  var installed: [InstalledApp]?
  // The apps that are not offered, and the ones that come with macOS.
  var staying: [StayingApp] = []
  // Files of apps that are gone. Nil until someone looks for them.
  var leftovers: [Leftovers]?
  var builtIn: [StayingApp] = []
  var disk: [Report] = []
  var folder = Model.userFolder("Downloads")
  var report: Report?
  var started = Date()
  var taskTitle = ""
  var step = ""
  var stage: Stage?
  var fraction: Double?
  var pace: Pace?
  // How many places were looked at before the slower search.
  var places = 0
  // Items counted so far, and how long the last full scan took.
  var seen = 0
  var moving = false
  // Folders macOS guards: asked about by this copy, refused now, and being asked about.
  var asked =
    UserDefaults.standard.string(forKey: "askedCopy") == Access.copy
    ? UserDefaults.standard.stringArray(forKey: "asked") ?? [] : []
  {
    didSet {
      UserDefaults.standard.set(asked, forKey: "asked")
      UserDefaults.standard.set(Access.copy, forKey: "askedCopy")
    }
  }
  var blocked: [URL] = []
  var asking: URL?
  var rechecking = false
  var introduction: Introduction?
  var helping = false
  // Repeats the last task after its folder was allowed.
  var again: (@MainActor () -> Void)?
  var usualScan: Double { UserDefaults.standard.double(forKey: "scanSeconds") }
  // Where progress is shown. Nil means the Settings window.
  var jobPage: Page?
  var token = UUID()
  var locale: Locale { Locale(identifier: ar ? "ar_EG" : "en") }
  func number(_ n: Int) -> String { n.formatted(.number.locale(locale)) }
  func items(_ n: Int) -> String {
    guard ar else { return number(n) + (n == 1 ? " item" : " items") }
    switch (n, n % 100) {
    case (1, _): return "عنصر واحد"
    case (2, _): return "عنصران"
    case (_, 3...10): return number(n) + " عناصر"
    case (_, 11...99): return number(n) + " عنصرًا"
    default: return number(n) + " عنصر"
    }
  }
  func minutes(_ n: Int) -> String {
    guard ar else { return number(n) + (n == 1 ? " minute" : " minutes") }
    return n == 1
      ? "دقيقة"
      : n == 2 ? "دقيقتين" : number(n) + ((3...10).contains(n % 100) ? " دقائق" : " دقيقة")
  }
  func times(_ n: Int) -> String {
    guard ar else { return number(n) + (n == 1 ? " time" : " times") }
    return n == 1
      ? "مرة واحدة"
      : n == 2 ? "مرتان" : number(n) + ((3...10).contains(n % 100) ? " مرات" : " مرة")
  }
  func clock(_ seconds: Double) -> String {
    Duration.seconds(Int(seconds)).formatted(.time(pattern: .minuteSecond).locale(locale))
  }
  func bytes(_ n: UInt64) -> String {
    if n == 0 { return l("0 bytes", "٠ بايت") }
    return Int64(clamping: n).formatted(
      .byteCount(style: .file, allowedUnits: .all, spellsOutZero: false).locale(locale))
  }
  func date(_ value: Date) -> String {
    value.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
  }
  var notice: String? {
    didSet {
      noticeInSettings =
        NSApp?.keyWindow?.identifier?.rawValue.localizedCaseInsensitiveContains("settings") == true
    }
  }
  private(set) var noticeInSettings = false
  var busy = false
  var cancellable = false
  var disabled = UserDefaults.standard.stringArray(forKey: "disabled") ?? [] {
    didSet { UserDefaults.standard.set(disabled, forKey: "disabled") }
  }
  var versions: [Engine: String] = [:]
  var updates: [Engine: Release] = [:]
  var checkingUpdates = false
  var autoUpdate = UserDefaults.standard.object(forKey: "autoUpdateEngines") as? Bool ?? true {
    didSet { UserDefaults.standard.set(autoUpdate, forKey: "autoUpdateEngines") }
  }
  var lastCheck = UserDefaults.standard.object(forKey: "lastEngineCheck") as? Date ?? .distantPast {
    didSet { UserDefaults.standard.set(lastCheck, forKey: "lastEngineCheck") }
  }
  var assistantsMayTrash = MCPServer.mayTrash {
    didSet { UserDefaults.standard.set(assistantsMayTrash, forKey: MCPServer.trashKey) }
  }
  var history = Activity.saved
  var legacy = UserDefaults.standard.stringArray(forKey: "history") ?? []
  var excluded = UserDefaults.standard.stringArray(forKey: "exclude") ?? [] {
    didSet {
      UserDefaults.standard.set(excluded, forKey: "exclude")
      hideExcluded()
    }
  }
  nonisolated static func userFolder(_ name: String) -> URL { home.appendingPathComponent(name) }
  var scanHome: URL { Self.home }
  nonisolated static var home: URL {
    #if DEBUG
      if let sandbox = Sandbox.folder { return sandbox.appendingPathComponent("SampleHome") }
    #endif
    return FileManager.default.homeDirectoryForCurrentUser
  }
  var policy: FilePolicy {
    FilePolicy(
      home: scanHome,
      excluded: excluded.map { URL(fileURLWithPath: $0) })
  }
  var space: [UInt64] = []
  var full: Double {
    space.count == 2 && space[0] > 0 ? 1 - Double(space[1]) / Double(space[0]) : 0
  }
  var bin = TrashBin()
  var binWaits: Bool { bin.matters(full: full > 0.9) }
  // What was deleted for good since the first time, and the small window that tells others.
  var saved = Saved.load()
  // What the last move was asked to take, so it can be tried again as a whole.
  var wanted: [Candidate] = []
  // Files of a removed app that are still waiting for a permission.
  var unfinished: [Unfinished] = []
  var finishing: InstalledApp?
  var sharing = false
  private var looking: Task<Void, Never>?
  func lookInTrash() {
    looking?.cancel()
    let pages = [clean, find, apps]
    let moved = pages.map { $0.finished?.moved ?? [] }
    looking = Task {
      let (bin, saved, back) = await Task.detached(priority: .utility) {
        let bin = TrashBin.look()
        // Put back by hand is not the same as emptied.
        let back = moved.map { $0.contains { TrashBin.item($0.url.path)?.st_ino == $0.inode } }
        return (bin, Saved.load(), back)
      }.value
      guard !Task.isCancelled else { return }
      let leaving = bin.ours > 0 && bin.ours < self.bin.ours
      self.bin = bin
      self.saved = saved
      for (i, page) in pages.enumerated() where page.finished?.moved.isEmpty == false {
        page.finished?.emptied = bin.ours == 0 && bin.count == 0 && !back[i]
      }
      // Finder is still emptying, so look again in a moment.
      if leaving {
        try? await Task.sleep(for: .seconds(2))
        if !Task.isCancelled { lookInTrash() }
      }
    }
  }
  func forgetSaved() {
    Saved.forget()
    saved = Saved()
  }
  func reopen() {
    AppLanguage.restart {
      self.notice = self.l(
        "Could not restart. Quit and reopen Miknasa.",
        "تعذرت إعادة التشغيل. أغلق مِكْنسَة وافتحها من جديد.")
    }
  }
  func openTrash() { NSWorkspace.shared.open(TrashBin.folder) }

  // MARK: The last scan

  // Results wait for the person, even after the app was closed.
  func restore() {
    guard clean.scan == nil, !busy, let saved = LastScan.load() else { return }
    clean.show(allowed(saved))
  }
  func forgetOldScan() {
    guard !busy, clean.finished == nil, let scan = clean.scan,
      Date().timeIntervalSince(scan.date) >= Keep.limit
    else { return }
    path = []
    clean.show(nil)
    LastScan.save(nil)
  }
  var lastScan: Date? { history.first { ["scan", "deep"].contains($0.event) }?.date }
  func ago(_ date: Date) -> String {
    let passed = Date().timeIntervalSince(date)
    if passed < 60 { return l("just now", "الآن") }
    let style = Date.RelativeFormatStyle(
      presentation: .named, unitsStyle: .wide, locale: locale)
    return date.formatted(style)
  }
  // How long a scan takes here, for a sentence.
  var scanTime: String {
    usualScan >= 60
      ? l("about ", "نحو ") + minutes(Int((usualScan / 60).rounded(.up)))
      : usualScan > 0 ? l("less than a minute", "أقل من دقيقة") : l("a few minutes", "بضع دقائق")
  }
  // Brings the chosen files up to date, then hands them over for approval.
  func prepare(
    _ files: [Candidate], from results: Results, then show: @escaping (TrashPlan) -> Void
  ) {
    let policy = policy
    let listed = results.scan?.files ?? []
    Task {
      let (ready, stays) = await Task.detached(priority: .userInitiated) {
        policy.ready(files, listed: listed)
      }.value
      let now = Dictionary(uniqueKeysWithValues: (ready + stays).map { ($0.id, $0) })
      let left = Set(files.map(\.id)).subtracting(ready.map(\.id))
      if var scan = results.scan {
        scan.files = Self.stillGrouped(
          scan.files.compactMap { left.contains($0.id) ? nil : now[$0.id] ?? $0 })
        if scan.files != results.scan?.files {
          results.scan = scan
          results.selection.subtract(left)
          if results === clean { LastScan.save(scan) }
        }
      }
      if ready.isEmpty {
        notice = l(
          "These files are gone or changed since the scan. Scan again to see what is there now.",
          "لم تعد هذه الملفات موجودة أو تغيّرت بعد الفحص. افحص من جديد لترى الموجود الآن.")
      } else {
        show(TrashPlan(files: ready, left: left.count))
      }
    }
  }
  var job: Task<Void, Never>?
  var ar = AppLanguage.arabic
  func l(_ en: String, _ arabic: String) -> String { ar ? arabic : en }
  func refresh() {
    let home = URL(fileURLWithPath: NSHomeDirectory())
    let attributes = try? FileManager.default.attributesOfFileSystem(forPath: home.path)
    let values = [FileAttributeKey.systemSize, .systemFreeSize].map {
      (attributes?[$0] as? NSNumber)?.uint64Value ?? 0
    }
    // The same figure Finder and System Settings show.
    let available = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]
    )
    .volumeAvailableCapacityForImportantUsage
    space = [values[0], available.flatMap { $0 > 0 ? UInt64($0) : nil } ?? values[1]]
    lookInTrash()
    forgetOldScan()
    forgetGoneApp()
  }
  func record(_ event: String, _ value: String, bytes: UInt64? = nil) {
    history = Activity.add(event, value, bytes: bytes)
  }
  func event(_ code: String) -> String {
    switch code {
    case "scan": l("Scan", "فحص")
    case "deep": l("Full scan", "فحص كامل")
    case "find": l("Folder search", "بحث في مجلد")
    case "trash": l("Moved to Trash", "نُقل إلى السلة")
    case "assistantTrash": l("Moved to Trash by an assistant", "نقله مساعد ذكي إلى السلة")
    case "remove": l("Scanning tool removed", "أُزيلت أداة فحص")
    default: l("Scanning tool installed", "ثُبّتت أداة فحص")
    }
  }
  func oldEvent(_ text: String) -> String {
    let parts = text.components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespaces) }
    guard let n = parts.last.flatMap(Int.init) else { return l("Earlier activity", "نشاط سابق") }
    return event("scan") + " · " + number(n)
  }
  func run<T: Sendable>(
    on page: Page?, cancel: Bool = true, _ work: @escaping @Sendable () async throws -> T,
    done: @escaping (T) -> Void
  ) {
    guard !busy else { return }
    started = Date()
    busy = true
    jobPage = page
    if page == self.page { path = [] }
    cancellable = cancel
    job = Task {
      defer {
        step = ""
        stage = nil
        fraction = nil
        pace = nil
        seen = 0
        moving = false
        asking = nil
        token = UUID()
        busy = false
        job = nil
        refresh()
        // A long task may end while another app is in front. One quiet bounce says so.
        if Date().timeIntervalSince(started) > 20, NSApp?.isActive == false {
          NSApp?.requestUserAttention(.informationalRequest)
        }
      }
      let child = Task.detached(priority: .userInitiated, operation: work)
      do {
        let value = try await withTaskCancellationHandler(
          operation: { try await child.value }, onCancel: { child.cancel() })
        if !Task.isCancelled { done(value) }
      } catch {
        if Task.isCancelled { return }
        // Nothing was moved, so the list is shown again with the same selection.
        showFound()
        switch error {
        case Failure.verification:
          notice = l("Verification failed. Nothing installed.", "فشل التحقق. لم يتم التثبيت.")
        case Failure.unsupported:
          notice = l(
            "This version or processor is not supported. See Settings › Scanning Tools.",
            "الإصدار أو المعالج غير مدعوم. راجع الإعدادات › أدوات الفحص.")
        case Failure.command:
          notice = l(
            "The tool could not complete this preview. Check access and dependencies.",
            "تعذرت المعاينة. تحقق من الأذونات والمتطلبات.")
        case Failure.timeout(let folder):
          notice =
            folder
            ? l(
              "Time or output limit reached. Try a smaller folder.",
              "تجاوز الفحص الحد. اختر مجلدًا أصغر.")
            : l(
              "The tool took too long and was stopped. Close heavy apps and try again.",
              "استغرقت الأداة وقتًا طويلًا فأُوقفت. أغلق التطبيقات الثقيلة وحاول مرة أخرى.")
        case Failure.changed(let names):
          notice =
            l(
              "Nothing was moved. These files changed after the scan:",
              "لم يُنقل أي ملف. تغيّرت هذه الملفات بعد الفحص:") + "\n" + list(names) + "\n"
            + l("Scan again, then review them.", "أعد الفحص ثم راجعها.")
        case Failure.lastCopy(let name):
          notice =
            l(
              "Nothing was moved. Keep at least one copy of:",
              "لم يُنقل أي ملف. أبقِ نسخة واحدة على الأقل من:"
            ) + "\n" + list([name])
        case Failure.protectedFolder:
          notice = l(
            "Choose a folder inside your home folder, other than Library, or on an external drive.",
            "اختر مجلدًا داخل مجلد المنزل غير Library، أو على قرص خارجي.")
        case Failure.busy:
          notice = l(
            "A scanning tool is being used or updated. Try again in a moment.",
            "إحدى أدوات الفحص قيد الاستخدام أو التحديث. حاول بعد قليل.")
        case Failure.denied:
          helping = true
        case Failure.spotlight:
          notice = l(
            "Spotlight is not ready, so we cannot be sure which apps are gone. Try again later.",
            "بحث Spotlight غير جاهز، فلا نستطيع التأكد من التطبيقات المحذوفة. حاول لاحقًا.")
        case is URLError, Failure.network:
          notice = l(
            "The scanning tool could not be downloaded. Check your internet connection, then try again.",
            "تعذر تنزيل أداة الفحص. تحقق من اتصال الإنترنت ثم حاول مرة أخرى.")
        case Failure.missing:
          notice = l(
            "The scanning tool is not installed. See Settings › Scanning Tools.",
            "أداة الفحص غير مثبتة. راجع الإعدادات › أدوات الفحص.")
        default: notice = error.localizedDescription
        }
      }
    }
  }
  var moleReady: Bool {
    Engine.mole.executable != nil && !disabled.contains(Engine.mole.rawValue)
  }
  // The first full scan needs a download. The start screen says so before the button is pressed.
  var needsDownload: Bool {
    Engine.mole.executable == nil && !disabled.contains(Engine.mole.rawValue)
  }
  // The built-in checks, then Mole. If Mole cannot finish, what was found is still shown.
  func scanMac(download: Bool = true) {
    guard !busy else { return }
    // Both the built-in checks and Mole look in these two.
    var folders = ["Downloads", "Documents"].map(Self.userFolder)
    let music = Access.music(home: Self.home)
    if moleReady || needsDownload && download,
      FileManager.default.fileExists(atPath: music.path)
    {
      folders.append(music)
    }
    introduce(folders, cleaning: true) { self.scan(folders, download: download) }
  }
  private func scan(_ folders: [URL], download: Bool) {
    guard !busy else { return }
    again = { self.scanMac(download: download) }
    page = .clean
    // The earlier results stay until new ones are ready, in case this scan is canceled.
    clean.finished = nil
    let policy = policy
    let useMole = moleReady || needsDownload && download
    let release = updates[.mole] ?? Engine.mole.pinned
    taskTitle = l("Looking for files you can clean", "نبحث عن الملفات التي يمكن تنظيفها")
    let id = UUID()
    token = id
    stage = .basics
    run(on: .clean) {
      try await self.ask(folders, id)
      let basics = try policy.scan { _, n in
        Task { @MainActor in self.progress(id, .basics, n) }
      }
      guard useMole else {
        var result = basics
        result.basic = .off
        return (result, false)
      }
      var installed = false
      do {
        if Engine.mole.executable == nil {
          await self.progress(id, .download, 0)
          try await Installer(root: Engine.mole.root).install(.mole, release: release)
          installed = true
        }
        await self.progress(id, .deep, 0)
        let list = policy.home.appendingPathComponent(".config/mole/clean-list.txt")
        let began = Date()
        let watcher = Task.detached(priority: .utility) {
          while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            let attributes = try? FileManager.default.attributesOfItem(atPath: list.path)
            guard let written = attributes?[.modificationDate] as? Date, written >= began,
              let text = try? String(contentsOf: list, encoding: .utf8)
            else { continue }
            await self.progress(id, .deep, MoleList.found(text))
          }
        }
        defer { watcher.cancel() }
        return (basics.adding(try Tool.clean.review(nil, policy: policy)), installed)
      } catch {
        if Task.isCancelled || error is CancellationError { throw CancellationError() }
        var result = basics
        result.basic = !installed && error is URLError ? .offline : .failed
        return (result, installed)
      }
    } done: { result, installed in
      if installed { self.installed(release) }
      if result.basic == nil && !installed {
        UserDefaults.standard.set(Date().timeIntervalSince(self.started), forKey: "scanSeconds")
      }
      self.clean.show(self.allowed(result))
      LastScan.save(self.clean.scan)
      self.record(
        result.basic == nil ? "deep" : "scan", String(result.files.count), bytes: result.total)
    }
  }
  func progress(_ id: UUID, _ stage: Stage, _ n: Int) {
    guard token == id, busy else { return }
    self.stage = stage
    seen = n
  }
  // A folder may have been excluded in Settings while the scan was running.
  func allowed(_ scan: Scan) -> Scan {
    let policy = policy
    var result = scan
    if !policy.excluded.isEmpty {
      result.files.removeAll { policy.overlapsExclusion($0.url.path) }
    }
    return result
  }
  // Takes out only what the excluded folders hold. The rest of the results and the choices stay.
  private func hideExcluded() {
    for results in [clean, find, apps] {
      guard let scan = results.scan else { continue }
      var left = allowed(scan)
      guard left.files.count != scan.files.count else { continue }
      left.files = Self.stillGrouped(left.files)
      let ids = Set(left.files.map(\.id))
      // Close an open list only when nothing would be left in it.
      if left.files.isEmpty { path = [] }
      if left.files.isEmpty, results.finished == nil {
        results.show(nil)
      } else {
        results.scan = left
        results.selection.formIntersection(ids)
      }
      if results === clean { LastScan.save(left) }
    }
  }
  // One file left in a group is no longer a duplicate.
  nonisolated static func stillGrouped(_ files: [Candidate]) -> [Candidate] {
    let groups = Dictionary(grouping: files.filter(\.kind.keepsOne), by: \.group)
    return files.filter { !$0.kind.keepsOne || groups[$0.group]!.count > 1 }
  }
  func submit(
    _ plan: [Candidate], from results: Results, before: @escaping @Sendable () throws -> Void = {}
  ) {
    let policy = policy
    let listed = results.scan?.files ?? []
    taskTitle = l("Moving to Trash", "النقل إلى السلة")
    let id = UUID()
    token = id
    wanted = plan
    let asking = l(
      "macOS may ask for your password so Finder can move this.",
      "قد يطلب macOS كلمة مرورك لينقلها فايندر.")
    let total = Double(max(plan.count, 1))
    run(on: page, cancel: false) {
      try before()
      var done = 0.0
      let sizes = Dictionary(uniqueKeysWithValues: plan.map { ($0.url, $0.bytes) })
      var places: [(URL, UInt64)] = []
      defer { TrashBin.remember(places) }
      let ask: ([URL]) -> Finder.Reply = { urls in
        Task { @MainActor in self.say(id, asking) }
        let before = urls.map { ($0, TrashBin.item($0.path)) }
        let reply = TrashBin.ask(urls)
        for case (let url, let file?) in before where TrashBin.item(url.path) == nil {
          if let place = Finder.place(file) { places.append((place, sizes[url] ?? 0)) }
        }
        return reply
      }
      return try policy.apply(plan, listed: listed, ask: ask) {
        if let place = try TrashBin.move($0) { places.append((place, sizes[$0] ?? 0)) }
        done += 1
        let part = done / total
        if total <= 100 || Int(done) % 20 == 0 {
          let count = Int(done)
          Task { @MainActor in
            guard self.token == id, self.busy else { return }
            self.fraction = part
            self.step = self.of(count, plan.count)
          }
        }
      }
    } done: {
      self.finish($0, results)
    }
    fraction = 0
    step = of(0, plan.count)
    moving = results === clean
  }
  func finish(_ outcome: FilePolicy.Outcome, _ results: Results) {
    let moved = Set(outcome.moved.map(\.id))
    let bytes = outcome.moved.reduce(0) { $0 + $1.bytes }
    results.scan?.files.removeAll { moved.contains($0.id) }
    if let files = results.scan?.files { results.scan?.files = Self.stillGrouped(files) }
    // What failed stays listed and selected, so it can be reviewed again.
    results.selection = Set(outcome.failed.map(\.file.id))
    results.filter = ReviewFilter()
    results.finished = .init(
      count: moved.count, bytes: bytes,
      failed: outcome.failed.map { $0.file.url.lastPathComponent + " · " + reason($0.reason) },
      finder: outcome.failed.contains { $0.reason == .finder },
      locked: !outcome.failed.isEmpty
        && outcome.failed.allSatisfy { [.finder, .permission].contains($0.reason) },
      moved: outcome.moved)
    if results === clean { LastScan.save(results.scan) }
    if results === apps {
      keepUnfinished(outcome)
      keepLeftovers(outcome)
      showFound()
    }
    if outcome.failed.contains(where: { $0.reason == .permission }) {
      Task { await recheck(all: true) }
    }
    record(
      "trash", String(moved.count) + " / " + String(moved.count + outcome.failed.count),
      bytes: bytes)
  }
  func reason(_ reason: FilePolicy.Outcome.Reason) -> String {
    switch reason {
    case .changed: l("Changed after review", "تغيّر بعد المراجعة")
    case .permission: l("Access denied", "الإذن مرفوض")
    case .finder: l("Finder was not allowed", "لم يُسمح باستخدام فايندر")
    case .other(let text): text
    }
  }
  func list(_ lines: [String], limit: Int = 5) -> String {
    // Isolates keep mixed Arabic and Latin file names readable.
    let shown = lines.prefix(limit).map { "• \u{2068}" + $0 + "\u{2069}" }
    let rest = lines.count - shown.count
    return (shown + (rest > 0 ? [l("and ", "و") + number(rest) + l(" more", " أخرى")] : []))
      .joined(separator: "\n")
  }
  func audit() {
    taskTitle = l("Checking versions", "التحقق من الإصدارات")
    let disabled = self.disabled
    run(on: nil) {
      var info: [Engine: String] = [:]
      for engine in Engine.allCases {
        guard engine.executable != nil, !disabled.contains(engine.rawValue) else { continue }
        // One damaged engine must not hide the state of the other.
        guard let version = try? engine.installedVersion() else {
          try Task.checkCancellation()
          info[engine] = "—"
          continue
        }
        info[engine] = version
      }
      return info
    } done: {
      self.versions = $0
    }
  }
  func install(_ engine: Engine) {
    taskTitle = l("Downloading and verifying ", "تنزيل والتحقق من ") + engine.rawValue
    let release = updates[engine] ?? engine.pinned
    run(on: nil) {
      try await Installer(root: engine.root).install(engine, release: release)
    } done: { _ in
      self.installed(release)
    }
  }
  func installed(_ release: Release) {
    versions[release.engine] = release.version
    updates[release.engine] = nil
    UserDefaults.standard.removeObject(forKey: "skip" + release.engine.rawValue)
    record("install", release.engine.rawValue + " " + release.version)
  }
  func goBack(_ engine: Engine) {
    taskTitle = l("Restoring the previous version", "استرجاع الإصدار السابق")
    let left = versions[engine]
    run(on: nil, cancel: false) {
      try Installer(root: engine.root).goBack(engine)
      return try engine.installedVersion()
    } done: { version in
      self.versions[engine] = version
      // Otherwise the next automatic check would bring the same release straight back.
      UserDefaults.standard.set(left, forKey: "skip" + engine.rawValue)
      self.record("install", engine.rawValue + " " + version)
    }
  }

  // Looks for verified releases. Copies managed by Miknasa are updated when automatic updates
  // are on. A Homebrew copy is never changed: the update is offered as a separate copy.
  func checkUpdates(manual: Bool) {
    guard !checkingUpdates else { return }
    let engines = Engine.allCases.filter {
      $0.executable != nil && !disabled.contains($0.rawValue)
    }
    if !manual {
      guard autoUpdate, !engines.isEmpty, Date().timeIntervalSince(lastCheck) > 86_400 else {
        return
      }
    }
    checkingUpdates = true
    Task {
      defer { checkingUpdates = false }
      var failed = false
      for engine in engines {
        do {
          let (release, current) = try await Task.detached {
            (try await EngineUpdates.latest(engine), try? engine.installedVersion())
          }.value
          if let current { versions[engine] = current }
          guard let release, let new = Version(release.version),
            current.flatMap(Version.init).map({ $0 < new }) ?? true
          else {
            updates[engine] = nil
            continue
          }
          updates[engine] = release
          let skipped =
            UserDefaults.standard.string(forKey: "skip" + engine.rawValue) == release.version
          guard autoUpdate, !skipped, engine.executable == engine.local else { continue }
          try await Task.detached {
            try await Installer(root: engine.root).install(engine, release: release)
          }.value
          installed(release)
        } catch { failed = true }
      }
      if !failed { lastCheck = Date() }
      if manual {
        if failed {
          notice = l(
            "Could not finish checking or installing updates. Your current tools still work.",
            "تعذر إكمال التحقق من التحديثات أو تثبيتها. أدواتك الحالية تعمل كما هي.")
        } else if updates.isEmpty {
          notice = l("Scanning tools are up to date.", "أدوات الفحص محدّثة.")
        }
      }
    }
  }
  func choose() -> URL? {
    let p = NSOpenPanel()
    p.canChooseDirectories = true
    p.canChooseFiles = false
    p.allowsMultipleSelection = false
    return p.runModal() == .OK ? p.url : nil
  }
  func showFound() {
    if page == .apps, jobPage == .apps, app != nil, apps.scan != nil {
      path = app?.leftover == true && leftovers != nil ? [.leftovers, .app] : [.app]
    }
    guard page == .find, jobPage == .find, find.finished == nil, find.scan != nil else { return }
    path = [.found]
  }
  // Searches a folder with Czkawka, downloading it first if the user agreed.
  func search(_ tool: Tool) {
    guard !busy else { return }
    let folders = Access.needed(for: folder, home: Self.home)
    introduce(folders) { self.search(tool, folders) }
  }
  private func search(_ tool: Tool, _ folders: [URL]) {
    guard !busy else { return }
    again = { self.search(tool) }
    let policy = policy
    let folder = folder
    let engine = tool.engine
    let release = updates[engine] ?? engine.pinned
    find.show(nil)
    taskTitle = l(tool.title.0, tool.title.1)
    let looking = l("Looking in ", "البحث في ") + folderName(folder)
    let getting = l("Getting Czkawka, the free search tool", "تنزيل Czkawka، أداة البحث المجانية")
    step = looking
    let id = UUID()
    token = id
    run(on: .find) {
      try await self.ask(folders, id)
      guard Access.check(folder) != .denied else { throw Failure.denied(folder) }
      var installed = false
      if engine.executable == nil {
        await self.say(id, getting)
        try await Installer(root: engine.root).install(engine, release: release)
        installed = true
        await self.say(id, looking)
      }
      return (
        try tool.review(folder, policy: policy) { pace in
          Task { @MainActor in self.keep(id, pace) }
        }, installed
      )
    } done: { result, installed in
      if installed { self.installed(release) }
      self.find.show(self.allowed(result))
      self.showFound()
      self.record("find", String(result.files.count), bytes: result.total)
    }
  }
  // Reports arrive in their own tasks, so an older one may come last.
  func keep(_ id: UUID, _ new: Pace) {
    guard token == id, busy else { return }
    if let pace, pace.phase == new.phase, pace.total == new.total, pace.done > new.done { return }
    if let pace, [.known, .deep, .sizing].contains(new.phase),
      pace.phase.rawValue > new.phase.rawValue
    {
      return
    }
    if new.phase == .known { places = new.total ?? 0 }
    pace = new
  }
  func of(_ done: Int, _ total: Int) -> String {
    number(done) + l(" of ", " من ") + number(total)
  }
  func say(_ id: UUID, _ text: String) { if token == id, busy { step = text } }
  func folderName(_ url: URL) -> String {
    let name =
      switch url.path {
      case Self.userFolder("Downloads").path: l("Downloads", "التنزيلات")
      case Self.userFolder("Documents").path: l("Documents", "المستندات")
      case Self.userFolder("Desktop").path: l("Desktop", "سطح المكتب")
      case Self.userFolder("Pictures").path: l("Pictures", "الصور")
      case Self.userFolder("Movies").path: l("Movies", "الأفلام")
      case Access.music(home: Self.home).path: "Apple Music"
      case Self.home.path: l("Home folder", "مجلد المنزل")
      default: url.lastPathComponent
      }
    return "\u{2068}" + name + "\u{2069}"
  }
  func measure(_ url: URL, replacing: Bool = false) {
    guard !busy else { return }
    let folders = Access.needed(for: url, home: Self.home)
    introduce(folders) { self.measure(url, folders, replacing: replacing) }
  }
  private func measure(_ url: URL, _ folders: [URL], replacing: Bool) {
    guard !busy else { return }
    again = { self.measure(url, replacing: true) }
    taskTitle = l("Measuring folder sizes", "قياس أحجام المجلدات")
    step = folderName(url)
    let name = step
    let getting = l("Getting Mole, the free scanning tool", "تنزيل Mole، أداة الفحص المجانية")
    let release = updates[.mole] ?? Engine.mole.pinned
    let id = UUID()
    token = id
    run(on: .disk) {
      try await self.ask(folders, id)
      guard Access.check(url) != .denied else { throw Failure.denied(url) }
      var installed = false
      if Engine.mole.executable == nil {
        await self.say(id, getting)
        try await Installer(root: Engine.mole.root).install(.mole, release: release)
        installed = true
        await self.say(id, name)
      }
      return (try Tool.analyze.fetch(url), installed)
    } done: { report, installed in
      if installed { self.installed(release) }
      if replacing { self.disk = [report] } else { self.disk.append(report) }
    }
  }
  func preview(_ tool: Tool) {
    guard !busy, !disabled.contains(tool.engine.rawValue) else { return }
    let page = page
    taskTitle = l(tool.title.0, tool.title.1)
    run(on: page) {
      try tool.fetch(nil)
    } done: { value in
      self.report = value
    }
  }
}

extension Candidate {
  // What cleaning every copy but the oldest would move.
  static func extraBytes(_ files: [Candidate]) -> UInt64 {
    Dictionary(grouping: files.filter { $0.kind == .duplicate }, by: \.group).values
      .reduce(0) { sum, copies in
        let ordered = copies.sorted { ($0.modified, $0.url.path) < ($1.modified, $1.url.path) }
        return sum + ordered.dropFirst().reduce(0) { $0 + $1.bytes }
      }
  }
}

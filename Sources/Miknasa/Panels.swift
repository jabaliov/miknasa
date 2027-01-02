import Charts
import SwiftUI

struct EnginesView: View {
  @Bindable var m: Model
  @State var pending: Engine?
  @State var removing = false
  var body: some View {
    Form {
      if m.busy && m.jobPage == nil {
        Section {
          HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(m.taskTitle)
            Spacer()
            if m.cancellable { Button(m.l("Cancel", "إلغاء")) { m.job?.cancel() } }
          }
        }
      }
      Section {
        Toggle(
          m.l("Keep scanning tools up to date", "تحديث أدوات الفحص تلقائيًا"),
          isOn: $m.autoUpdate)
        Text(
          m.l(
            "Checked daily. Each release is verified and tried before it replaces the current one. Homebrew copies are never changed.",
            "التحقق يومي. يُفحص كل إصدار ويُجرّب قبل أن يحل محل الحالي. لا تتغير نسخ Homebrew أبدًا.")
        ).font(.callout).foregroundStyle(.secondary)
        HStack {
          Text(
            m.lastCheck == .distantPast
              ? m.l("Not checked yet", "لم يُتحقق بعد")
              : m.l("Last checked ", "آخر تحقق ") + m.date(m.lastCheck)
          ).foregroundStyle(.secondary)
          Spacer()
          if m.checkingUpdates { ProgressView().controlSize(.small) }
          Button(m.l("Check Now", "تحقق الآن")) { m.checkUpdates(manual: true) }
            .disabled(m.checkingUpdates)
        }
      }
      ForEach(Engine.allCases) { engine in
        Section(engine.rawValue) {
          let installed = engine.executable
          let mismatch =
            installed != nil && m.versions[engine].map { !engine.accepts($0) } == true
          Text(
            engine == .mole
              ? m.l(
                "Finds what you can clean and measures folders", "يجد ما يمكن تنظيفه ويقيس المجلدات"
              )
              : m.l(
                "Finds duplicates, similar photos and large files",
                "يجد المكرر والصور المتشابهة والملفات الكبيرة")
          ).foregroundStyle(.secondary)
          if let path = installed {
            Toggle(
              m.l("Enabled", "مفعّل"),
              isOn: Binding(
                get: { !m.disabled.contains(engine.rawValue) },
                set: { enable in
                  m.disabled.removeAll { $0 == engine.rawValue }
                  if !enable { m.disabled.append(engine.rawValue) }
                }))
            LabeledContent(
              m.l("Source", "المصدر"),
              value: path == engine.local ? m.l("Managed by Miknasa", "بإدارة مِكْنسَة") : "Homebrew")
            LabeledContent(
              m.l("Installed version", "الإصدار المثبت"),
              value: m.versions[engine] ?? m.l("Not checked", "لم يُفحص"))
            if mismatch {
              Label(
                installed == engine.local
                  ? m.l("This copy needs repair.", "هذه النسخة تحتاج إلى إصلاح.")
                  : m.l(
                    "Miknasa needs \(engine.pinned.version). Install its own copy; Homebrew stays unchanged.",
                    "تحتاج مِكْنسَة إلى الإصدار \(engine.pinned.version). ثبّت نسختها الخاصة، ولن تتغير نسخة Homebrew."
                  ), systemImage: "exclamationmark.triangle.fill"
              ).foregroundStyle(.orange)
            }
            if let update = m.updates[engine] {
              Label(
                m.l("Version ", "الإصدار ") + update.version + m.l(" is available", " متوفر"),
                systemImage: "arrow.down.circle.fill"
              ).foregroundStyle(.blue)
            }
          }
          HStack {
            Link(
              m.l("Source & license", "المصدر والرخصة"),
              destination: URL(string: "https://github.com/" + engine.project)!
            ).buttonStyle(Keyed(.link))
            Spacer()
            if installed == engine.local {
              Button(m.l("Remove", "إزالة"), role: .destructive) {
                removing = true
                pending = engine
              }
            }
            if installed == engine.local,
              FileManager.default.fileExists(
                atPath: Installer(root: engine.root).previous(engine).path)
            {
              Button(m.l("Previous Version", "الإصدار السابق")) { m.goBack(engine) }
            }
            if installed == nil || installed == engine.local || mismatch || m.updates[engine] != nil
            {
              Button(
                m.updates[engine] != nil && installed != nil
                  ? m.l("Update", "تحديث")
                  : installed == engine.local ? m.l("Repair", "إصلاح") : m.l("Install", "تثبيت")
              ) {
                removing = false
                pending = engine
              }
            }
          }.disabled(m.busy)
        }
      }
    }.formStyle(.grouped)
      .onAppear { if m.versions.isEmpty && !m.busy { m.audit() } }
      .alert(
        pending?.rawValue ?? "",
        isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
        presenting: pending
      ) { engine in
        Button(m.l("Cancel", "إلغاء"), role: .cancel) {}
        Button(
          removing
            ? m.l("Move to Trash", "نقل إلى السلة") : m.l("Download & Install", "تنزيل وتثبيت")
        ) {
          if removing {
            do {
              guard engine.executable == engine.local else { throw Failure.verification }
              try FileManager.default.trashItem(
                at: engine.local.deletingLastPathComponent(), resultingItemURL: nil)
              m.versions[engine] = nil
              m.record("remove", engine.rawValue)
              m.audit()
            } catch { m.notice = error.localizedDescription }
          } else {
            m.install(engine)
          }
        }
      } message: { engine in
        Text(
          removing
            ? m.l(
              "Only the app-managed copy will move to Trash.",
              "ستنقل النسخة التي يديرها التطبيق فقط للسلة.")
            : (m.updates[engine] ?? engine.pinned).version + " · "
              + (engine == .mole ? "14 MB" : "27 MB") + " · GitHub/"
              + engine.project + "\n"
              + m.l(
                "Verified download for this user only. No administrator access.",
                "تنزيل متحقق منه لهذا المستخدم فقط دون صلاحيات مدير.") + "\n" + engine.local.path)
      }
  }
}

struct ToolsView: View {
  let m: Model
  func row(_ tool: Tool, _ color: Color, _ about: (String, String)) -> some View {
    CardButton(
      symbol: tool.icon, color: color, title: m.l(tool.title.0, tool.title.1),
      text: m.l(about.0, about.1), info: Info(m: m, about: tool.explain(m))
    ) { m.preview(tool) }
  }
  func heading(_ text: String) -> some View {
    Text(text).font(.system(size: 15, weight: .semibold))
  }
  var body: some View {
    if m.moleReady {
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          heading(m.l("Your Mac", "جهازك"))
          row(
            .status, .blue1,
            ("Processor, memory and battery", "المعالج والذاكرة والبطارية")
          ).lands(m)
          heading(m.l("Apps", "التطبيقات")).padding(.top, 16)
          row(
            .slim, .magenta5,
            ("Parts Apple silicon does not use", "أجزاء لا تستخدمها معالجات Apple"))
          heading(m.l("Advanced", "متقدم")).padding(.top, 16)
          row(.optimize, .aqua3, ("What maintenance would do", "ما ستفعله الصيانة"))
          row(.purge, .yellow4, ("For developers", "للمطورين"))
          AdvancedPanel(m: m)
          Label(
            m.l(
              "These only show information. Some reports come from Mole in English.",
              "هذه التقارير للعرض فقط. بعضها يأتي من Mole بالإنجليزية."), systemImage: "eye"
          ).font(.detail).foregroundStyle(.secondary).padding(.top, 8)
        }.padding(.horizontal, 28).padding(.vertical, 20).frame(maxWidth: 760)
          .frame(maxWidth: .infinity)
      }.disabled(m.busy)
    } else {
      Welcome(
        symbol: Page.tools.icon, color: .neutral,
        title: m.l("These tools need Mole", "تحتاج هذه الأدوات إلى Mole"),
        text: m.l(
          "Your first scan in Clean Up downloads it, or turn it on in Settings.",
          "ينزّله أول فحص في «تنظيف الجهاز»، أو فعّله من الإعدادات.")
      ) {
        SettingsLink { Text(m.l("Open Settings", "فتح الإعدادات")) }.secondaryAction()
        Button(m.l("Go to Clean Up", "الانتقال إلى تنظيف الجهاز")) { m.page = .clean }
          .primaryAction()
      }
    }
  }
}

struct HistoryView: View {
  let m: Model
  @State private var clearing = false
  var empty: Bool { m.history.isEmpty && m.legacy.isEmpty && !m.saved.worthShowing }
  struct Day: Identifiable {
    let id: Date
    let rows: [Activity]
    var bytes: UInt64 { rows.reduce(0) { $0 + ($1.cleaned ? $1.bytes ?? 0 : 0) } }
  }
  // The same scan run again and again is one line with a count.
  struct Line: Identifiable {
    let id: Int
    let row: Activity
    var times = 1
  }
  func lines(_ rows: [Activity]) -> [Line] {
    rows.reduce(into: [Line]()) { lines, row in
      if let last = lines.last, last.row.event == row.event, !row.cleaned {
        lines[lines.count - 1].times += 1
      } else {
        lines.append(Line(id: lines.count, row: row))
      }
    }
  }
  var days: [Day] {
    Dictionary(grouping: m.history) { Calendar.current.startOfDay(for: $0.date) }
      .map { Day(id: $0.key, rows: $0.value.sorted { $0.date > $1.date }) }
      .sorted { $0.id > $1.id }
  }
  func detail(_ row: Activity) -> String {
    if row.cleaned, let count = row.value.split(separator: " ").first.flatMap({ Int($0) }) {
      return m.items(count)
    }
    return Int(row.value).map(m.items) ?? row.value
  }
  func look(_ row: Activity) -> (String, Color) {
    switch row.event {
    case "trash", "assistantTrash": ("trash.fill", .green6)
    case "install", "remove": ("shippingbox.fill", .neutral)
    default: ("magnifyingglass", .blue1)
    }
  }
  func day(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) { return m.l("Today", "اليوم") }
    if Calendar.current.isDateInYesterday(date) { return m.l("Yesterday", "أمس") }
    return date.formatted(Date.FormatStyle(date: .complete, time: .omitted, locale: m.locale))
  }
  var body: some View {
    Group {
      if empty {
        Welcome(
          symbol: Page.history.icon, color: .neutral,
          title: m.l("Nothing here yet", "لا يوجد شيء بعد"),
          text: m.l(
            "Scans and cleanups appear here. They stay on this Mac.",
            "تظهر هنا عمليات الفحص والتنظيف. تبقى على هذا الجهاز.")
        ) {
          Button(m.l("Go to Clean Up", "الانتقال إلى تنظيف الجهاز")) { m.page = .clean }
            .primaryAction()
        }
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 24) {
            total
            ForEach(days) { group in
              VStack(alignment: .leading, spacing: 8) {
                Text(day(group.id)).font(.system(size: 15, weight: .semibold)).padding(.leading, 4)
                VStack(spacing: 0) {
                  ForEach(lines(group.rows)) { line in
                    if line.id > 0 { Divider().padding(.leading, 60) }
                    row(line.row, times: line.times)
                  }
                }.background(
                  Color.primary.opacity(0.045),
                  in: RoundedRectangle(cornerRadius: 16, style: .continuous))
              }
            }
            ForEach(m.legacy.indices, id: \.self) { i in
              Text(m.oldEvent(m.legacy[i])).foregroundStyle(.secondary)
            }
          }.padding(.horizontal, 28).padding(.vertical, 20).frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .scrollKeys(m)
        }
      }
    }.onAppear { m.history = Activity.saved }
      .answers(m, .clear) { clearing = true }
      .toolbar {
        if m.moleReady {
          Button {
            m.preview(.history)
          } label: {
            Label(m.l("Mole History", "سجل Mole"), systemImage: "terminal")
          }.disabled(m.busy).help(m.l("Mole History", "سجل Mole"))
        }
        Button {
          clearing = true
        } label: {
          Label(m.l("Clear History", "مسح السجل"), systemImage: "eraser")
        }.disabled(empty).help(m.l("Clear History", "مسح السجل"))
      }
      .confirmationDialog(
        m.l("Clear the history?", "مسح السجل؟"), isPresented: $clearing
      ) {
        Button(m.l("Clear History", "مسح السجل"), role: .destructive) { clear() }
        if m.saved.worthShowing {
          Button(m.l("Clear History and Total", "مسح السجل والمجموع"), role: .destructive) {
            clear()
            m.forgetSaved()
          }
        }
        Button(m.l("Cancel", "إلغاء"), role: .cancel) {}
      } message: {
        Text(m.l("Your files are not affected.", "لن تتأثر ملفاتك."))
      }
  }
  func clear() {
    m.history = []
    m.legacy = []
    for key in ["activity2", "history"] { UserDefaults.standard.removeObject(forKey: key) }
  }
  // One number first. A chart only once there are days to compare.
  var total: some View {
    let cleaned = days.filter { $0.bytes > 0 }
    return VStack(alignment: .leading, spacing: 16) {
      if m.saved.worthShowing {
        SavedTotal(m: m)
      } else {
        VStack(alignment: .leading, spacing: 2) {
          Text(m.bytes(cleaned.reduce(0) { $0 + $1.bytes })).font(.hero)
          Text(m.l("moved to the Trash recently", "نُقلت إلى السلة مؤخرًا")).font(.lead)
            .foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
      }
      if cleaned.count > 1 {
        if m.saved.worthShowing {
          Text(m.l("Moved to the Trash by day", "ما نُقل إلى السلة كل يوم")).font(.detail)
            .foregroundStyle(.secondary)
        }
        Chart(cleaned) { item in
          BarMark(
            x: .value(m.l("Day", "اليوم"), item.id, unit: .day),
            y: .value(m.l("Size", "الحجم"), Double(item.bytes)), width: .fixed(18)
          ).cornerRadius(4).foregroundStyle(Color.green6)
        }.chartYAxis {
          AxisMarks(values: .automatic(desiredCount: 3)) { value in
            AxisGridLine()
            AxisValueLabel { Text(m.bytes(UInt64(max(0, value.as(Double.self) ?? 0)))) }
          }
        }.frame(height: 130)
      }
    }.card(22)
  }
  func row(_ row: Activity, times: Int) -> some View {
    let look = look(row)
    return HStack(spacing: 12) {
      Tile(symbol: look.0, color: look.1)
      VStack(alignment: .leading, spacing: 2) {
        Text(m.event(row.event)).font(.item)
        Text(
          detail(row)
            + (times > 1
              ? " · " + m.times(times) : "")
        ).font(.detail).foregroundStyle(.secondary)
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 2) {
        // Only space that really moved stands out. What a scan saw stays quiet.
        if let bytes = row.bytes, bytes > 0 {
          Text(
            (row.cleaned ? "" : m.l("Found ", "وُجد ")) + "\u{2068}" + m.bytes(bytes) + "\u{2069}"
          )
          .font(row.cleaned ? .item : .detail).foregroundStyle(row.cleaned ? .primary : .secondary)
          .monospacedDigit()
        }
        Text(
          row.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: m.locale))
        ).font(.detail).foregroundStyle(.secondary)
      }
    }.padding(.horizontal, 16).padding(.vertical, 10).accessibilityElement(children: .combine)
  }
}

extension Activity {
  var cleaned: Bool { event == "trash" || event == "assistantTrash" }
}

extension Tool {
  var icon: String {
    switch self {
    case .analyze: "chart.bar"
    case .status: "waveform.path.ecg"
    case .uninstall: "app.badge.fill"
    case .slim: "cpu.fill"
    case .history: "clock"
    case .clean: "sparkles"
    case .optimize: "wrench.adjustable.fill"
    case .purge: "hammer.fill"
    case .installer: "archivebox"
    case .touchid: "touchid"
    case .completion: "terminal"
    case .image: "photo.on.rectangle.angled.fill"
    case .big: "arrow.up.left.and.arrow.down.right"
    case .empty: "folder.fill"
    case .broken: "doc.badge.ellipsis"
    case .video: "film.fill"
    default: "doc.on.doc.fill"
    }
  }
}

struct Preferences: View {
  let m: Model
  @State private var tab = 0
  // The tabs are in the toolbar, where Tab does not stop.
  var steps: some View {
    Group {
      Button("") { tab = (tab + 1) % 4 }.keyboardShortcut(.tab, modifiers: .control)
      Button("") { tab = (tab + 3) % 4 }.keyboardShortcut(.tab, modifiers: [.control, .shift])
    }.opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
      .environment(\.quietKeys, true)
  }
  var body: some View {
    TabView(selection: $tab) {
      GeneralSettings(m: m).tabItem { Label(m.l("General", "عام"), systemImage: "gearshape") }
        .tag(0)
      AccessSettings(m: m).tabItem {
        Label(m.l("Permissions", "الصلاحيات"), systemImage: "hand.raised")
      }.tag(1)
      EnginesView(m: m).tabItem {
        Label(m.l("Scanning Tools", "أدوات الفحص"), systemImage: "sparkle.magnifyingglass")
      }.tag(2)
      Form { AssistantSettings(m: m) }.formStyle(.grouped).tabItem {
        Label(
          m.l("Assistants", "المساعدات الذكية"), systemImage: "bubble.left.and.text.bubble.right")
      }.tag(3)
    }.background { steps }.frame(width: 580, height: 500).keyed().localized(m, settings: true)
  }
}

struct GeneralSettings: View {
  let m: Model
  @AppStorage("language") private var language = "system"
  @State private var restart = false
  // Asks only for a choice made here. The sidebar has its own question.
  var choice: Binding<String> {
    Binding(
      get: { language },
      set: {
        language = $0
        restart = AppLanguage.wantsArabic($0) != m.ar
      })
  }
  var version: String {
    let info = Bundle.main.infoDictionary
    return (info?["CFBundleShortVersionString"] as? String ?? "0.8.0") + " ("
      + (info?["CFBundleVersion"] as? String ?? "7") + ")"
  }
  var body: some View {
    Form {
      Section {
        Picker(m.l("Language", "اللغة"), selection: choice) {
          Text(m.l("Same as Mac", "لغة الجهاز")).tag("system")
          Text("English").tag("en")
          Text("العربية").tag("ar")
        }.choiceKeys(choice, ["system", "en", "ar"])
      }
      Section {
        ForEach(m.excluded, id: \.self) { path in
          HStack {
            Text("\u{2068}" + path + "\u{2069}").lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(m.l("Remove", "إزالة")) { m.excluded.removeAll { $0 == path } }
          }
        }
        Button(m.l("Add a Folder…", "إضافة مجلد…")) {
          if let url = m.choose(), !m.excluded.contains(url.path) { m.excluded.append(url.path) }
        }
      } header: {
        Text(m.l("Never touch these folders", "لا تقترب من هذه المجلدات"))
      } footer: {
        Footer(
          text:
            m.l(
              "Nothing inside them is ever offered. Changing this list clears the current results.",
              "لا يُعرض أي شيء بداخلها. تغيير القائمة يمسح النتائج الحالية."))
      }
      Section {
        UpdateControls(m: m)
      } header: {
        Text(m.l("App updates", "تحديث التطبيق"))
      } footer: {
        if AppUpdates.shared.updater != nil {
          Footer(
            text:
              m.l(
                "Miknasa looks on GitHub once a day. Automatic updates are installed when you quit.",
                "تبحث مِكْنسَة في GitHub مرة في اليوم. وتُثبَّت التحديثات التلقائية عند إغلاق التطبيق."))
        }
      }
      Section {
        LabeledContent(m.l("Version", "الإصدار"), value: version)
        Link(
          m.l("Developed by Mohammed Jabali", "تطوير Mohammed Jabali") + " · @jabaliov",
          destination: URL(string: "https://github.com/jabaliov")!
        ).buttonStyle(Keyed(.link))
      } header: {
        Text(m.l("About", "حول"))
      } footer: {
        Footer(
          text:
            m.l(
              "No tracking. Results stay on this Mac unless an assistant you connect asks for them.",
              "بدون تتبع. تبقى النتائج على هذا الجهاز إلا إذا طلبها مساعد ذكي ربطته بنفسك."))
      }
    }.formStyle(.grouped)
      .alert(
        m.l("Restart Miknasa to change the language?", "إعادة تشغيل مِكْنسَة لتغيير اللغة؟"),
        isPresented: $restart
      ) {
        Button(m.l("Restart", "إعادة التشغيل")) {
          m.reopen()
        }.disabled(m.busy)
        Button(m.l("Later", "لاحقًا"), role: .cancel) {}
      } message: {
        Text(
          m.l(
            "Your last scan stays. Choose Later to switch the next time you open it.",
            "يبقى آخر فحص كما هو. إذا اخترت «لاحقًا» تتغير اللغة عند الفتح القادم."))
      }
  }
}

struct AssistantSettings: View {
  @Bindable var m: Model
  @State private var copied = ""
  var executable: String { Bundle.main.executablePath ?? "" }
  var command: String {
    "claude mcp add miknasa -- " + ((try? MoleAction.quoted(executable)) ?? "") + " --mcp"
  }
  var configuration: String {
    let value = [
      "mcpServers": ["miknasa": ["command": executable, "args": ["--mcp"]] as [String: Any]]
    ]
    let data = try? JSONSerialization.data(
      withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
  }
  func copy(_ text: String, _ id: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    copied = id
  }
  var body: some View {
    Section(m.l("Connect an assistant (MCP)", "ربط مساعد ذكي (MCP)")) {
      Text(
        m.l(
          "Lets an assistant such as Claude scan, search folders and update the scanning tools. It sees the file names and paths it asks for.",
          "يتيح لمساعد مثل Claude الفحص والبحث في المجلدات وتحديث أدوات الفحص. يرى أسماء الملفات ومساراتها التي يطلبها."
        )
      ).foregroundStyle(.secondary)
      Toggle(
        m.l("Allow assistants to move files to Trash", "السماح للمساعدات بنقل الملفات إلى السلة"),
        isOn: $m.assistantsMayTrash)
      HStack {
        Button(
          copied == "command"
            ? m.l("Copied", "نُسخ") : m.l("Copy Claude Code Command", "نسخ أمر Claude Code")
        ) { copy(command, "command") }
        Button(
          copied == "json" ? m.l("Copied", "نُسخ") : m.l("Copy JSON Configuration", "نسخ إعداد JSON")
        ) { copy(configuration, "json") }
      }
    }
  }
}

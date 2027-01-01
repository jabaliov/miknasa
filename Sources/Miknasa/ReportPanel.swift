import SwiftUI

struct ReportPanel: View {
  let m: Model
  let report: Report
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Tile(symbol: symbol, size: 40)
        VStack(alignment: .leading, spacing: 3) {
          Text(m.l(report.tool.title.0, report.tool.title.1)).font(
            .system(size: 20, weight: .semibold))
          Text(report.tool.engine.rawValue + " · " + m.date(report.date)).foregroundStyle(
            .secondary)
        }
        Spacer()
        if report.tool == .status || report.tool == .history {
          Button {
            m.report = nil
            m.preview(report.tool)
          } label: {
            Label(m.l("Refresh", "تحديث"), systemImage: "arrow.clockwise")
          }.secondaryAction()
        }
        Button(m.l("Done", "تم")) { m.report = nil }.primaryAction().keyboardShortcut(
          .defaultAction)
      }
      Divider()
      switch report.content {
      case .disk: EmptyView()
      case .health(let snapshot): health(snapshot)
      case .history(let data): timeline(data)
      case .text(let text, let truncated):
        Label(
          m.l("Information only · Text from Mole", "للعرض فقط · النص كما يكتبه Mole"),
          systemImage: "eye"
        ).foregroundStyle(.secondary)
        if truncated {
          Text(m.l("Report shortened after 150,000 characters.", "اختُصر التقرير بعد ١٥٠ ألف حرف."))
            .foregroundStyle(.orange)
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          ContentUnavailableView(
            m.l("No output from this tool", "لم يُرجع المحرك تقريرًا"), systemImage: "doc")
        } else {
          ScrollView {
            Text(verbatim: text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }.environment(\.layoutDirection, .leftToRight)
        }
      }
      Spacer(minLength: 0)
    }.padding(24).frame(width: 700, height: 500)
  }
  var symbol: String {
    switch report.tool {
    case .status: "waveform.path.ecg"
    case .history: "clock"
    default: "doc.text"
    }
  }
  func percent(_ value: Double) -> String {
    (value / 100).formatted(.percent.precision(.fractionLength(0)).locale(m.locale))
  }
  func health(_ data: Snapshot) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .top, spacing: 12) {
        if let cpu = data.cpu?.usage {
          metric(
            m.l("Processor", "المعالج"), percent(cpu), cpu / 100,
            cpu > 85
              ? m.l("Very busy", "مشغول جدًا")
              : cpu > 50 ? m.l("Busy", "مشغول") : m.l("Relaxed", "مرتاح"),
            warns: cpu > 85)
        }
        if let used = data.memory?.usedPercent {
          // macOS fills memory on purpose. Pressure is what tells whether it is short.
          let normal = data.memory?.pressure == nil || data.memory?.pressure == "normal"
          metric(
            m.l("Memory", "الذاكرة"), percent(used), used / 100,
            normal ? m.l("Enough memory", "الذاكرة كافية") : m.l("Running short", "الذاكرة تضيق"),
            warns: !normal)
        }
        if let battery = data.batteries?.first, let health = battery.capacity, health > 0 {
          metric(
            m.l("Battery health", "صحة البطارية"), percent(health), health / 100,
            battery.cycleCount.map { m.number($0) + m.l(" charge cycles", " دورة شحن") } ?? "",
            warns: health < 80)
        }
      }.fixedSize(horizontal: false, vertical: true)
      Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
        fact(m.l("Mac", "الجهاز"), data.hardware?.model)
        fact(m.l("Chip", "الشريحة"), data.hardware?.cpuModel)
        fact(m.l("Installed memory", "الذاكرة المثبتة"), data.hardware?.totalRam)
        fact(
          m.l("On since", "يعمل منذ"),
          data.uptimeSeconds.map { m.date(report.date.addingTimeInterval(-Double($0))) })
      }.card()
      Text(
        m.l(
          "A reading from the moment above. Refresh for a new one.",
          "قراءة وقت الفحص أعلاه. اضغط تحديث لقراءة جديدة.")
      ).font(.detail).foregroundStyle(.secondary)
    }
  }
  @ViewBuilder func fact(_ name: String, _ value: String?) -> some View {
    if let value {
      GridRow {
        Text(name).foregroundStyle(.secondary)
        Text("\u{2068}" + value + "\u{2069}").textSelection(.enabled)
      }
    }
  }
  func metric(_ title: String, _ value: String, _ ratio: Double, _ note: String, warns: Bool)
    -> some View
  {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).foregroundStyle(.secondary)
      Text(value).font(.system(size: 28, weight: .semibold))
      ProgressView(value: max(0, min(ratio, 1))).tint(warns ? .orange : .blue1)
      Label(note, systemImage: warns ? "exclamationmark.triangle.fill" : "checkmark.circle")
        .font(.detail).foregroundStyle(warns ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
    }.card()
  }
  @ViewBuilder func timeline(_ data: Timeline) -> some View {
    if data.sessions.isEmpty && (data.deletions ?? []).isEmpty {
      ContentUnavailableView(
        m.l("No Mole activity yet", "لا يوجد نشاط مسجّل في Mole"), systemImage: "clock",
        description: Text(
          m.l("Your own scans are in History.", "عمليات الفحص في مِكْنسَة تظهر في السجل.")))
    } else {
      List {
        ForEach(data.sessions.indices, id: \.self) { index in
          let entry = data.sessions[index]
          let title = Tool(rawValue: entry.command)?.title ?? ("Mole session", "جلسة Mole")
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text(m.l(title.0, title.1)).font(.headline)
              Spacer()
              Text(entry.startedAt ?? "").foregroundStyle(.secondary)
            }
            Text(m.l("Items ", "عناصر ") + m.number(entry.items ?? 0) + " · " + (entry.size ?? "—"))
            HStack {
              Text(m.l("Trashed ", "إلى السلة ") + m.number(entry.actions?["trashed"] ?? 0))
              Text(m.l("Removed ", "محذوف ") + m.number(entry.actions?["removed"] ?? 0))
              Text(
                m.l("Failed ", "فشل ")
                  + m.number(max(entry.failedTasks ?? 0, entry.actions?["failed"] ?? 0)))
            }.font(.caption).foregroundStyle(.secondary)
          }.padding(.vertical, 6)
        }
        if let count = data.deletions?.count, count > 0 {
          Label(
            m.l("Recent file events · Paths hidden  ", "عمليات حديثة · المسارات مخفية  ")
              + m.number(count), systemImage: "eye.slash")
        }
      }
    }
  }
}

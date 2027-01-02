import SwiftUI

// Read only. Shows where the space went; folders open one level at a time.
struct DiskView: View {
  @Bindable var m: Model
  var ready: Bool { m.moleReady || m.needsDownload }
  var body: some View {
    if let report = m.disk.last, case .disk(let disk) = report.content {
      DiskFolder(m: m, report: report, disk: disk).id(report.id)
    } else {
      Welcome(
        symbol: "chart.bar.fill", color: .aqua3,
        title: m.l("See what takes up space", "اعرف ما الذي يأخذ المساحة"),
        text: ready
          ? m.l(
            "A map of your folders, where a larger block takes more space.",
            "خريطة لمجلداتك، والمربع الأكبر يأخذ مساحة أكبر.")
            + (m.needsDownload
              ? "\n"
                + m.l(
                  "First time: gets the free tool Mole (14 MB).",
                  "أول مرة: تنزيل أداة Mole المجانية (١٤ م.ب).") : "")
          : m.l(
            "This needs Mole. Turn it on in Settings › Scanning Tools.",
            "يحتاج هذا إلى Mole. فعّله من الإعدادات › أدوات الفحص.")
      ) {
        if ready {
          Button(m.l("Choose a Folder…", "اختيار مجلد…")) { m.chooseToMeasure() }.secondaryAction()
          Button(m.l("Map My Home Folder", "اعرض خريطة جهازي")) { m.measure(Model.home) }
            .primaryAction().keyboardShortcut(.defaultAction).lands(m)
        } else {
          SettingsLink { Text(m.l("Open Settings", "فتح الإعدادات")) }.primaryAction()
        }
      }.disabled(m.busy).answers(m, .folder) { m.chooseToMeasure() }
    }
  }
}

extension Model {
  func chooseToMeasure() { if let url = choose() { measure(url, replacing: true) } }
}

private struct DiskFolder: View {
  @Bindable var m: Model
  let report: Report
  let disk: DiskResult
  @State private var query = ""
  @State private var hovered: String?

  func bytes(_ item: DiskResult.Entry) -> UInt64 { UInt64(max(0, item.size ?? 0)) }
  func size(_ item: DiskResult.Entry) -> String {
    (item.scanStatus == "complete" ? "" : "≈ ")
      + (item.size.flatMap { $0 >= 0 ? m.bytes(UInt64($0)) : nil } ?? "—")
  }
  func name(_ item: DiskResult.Entry) -> String {
    let url = URL(fileURLWithPath: item.path)
    return m.folderName(url.pathExtension == "app" ? url.deletingPathExtension() : url)
  }
  func open(_ item: DiskResult.Entry) {
    if item.isDir == true && !m.busy { m.measure(URL(fileURLWithPath: item.path)) }
  }
  func show(_ item: DiskResult.Entry) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
  }

  var body: some View {
    let sorted = disk.entries.sorted { ($0.size ?? -1) > ($1.size ?? -1) }
    let rows = sorted.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(m.bytes(disk.total)).font(.hero)
          Text(m.l("in ", "في ") + (report.url.map(m.folderName) ?? "")).font(.system(size: 20))
            .foregroundStyle(.secondary).lineLimit(1)
          Spacer()
        }
        trail
        AccessNotice(m: m)
        if m.blocked.isEmpty && disk.scanStatus != "complete" {
          Label(
            m.l(
              "macOS kept some folders private, so the real size is larger.",
              "أبقى macOS بعض المجلدات خاصة، فالحجم الفعلي أكبر."),
            systemImage: "lock"
          ).font(.detail).foregroundStyle(.secondary)
          SettingsLink { Text(m.l("Permissions…", "الصلاحيات…")) }.buttonStyle(Keyed(.link)).font(
            .detail)
        }
        // The list below has every block too, so Tab does not stop at each of them.
        if query.isEmpty && disk.total > 0 { map(sorted).environment(\.quietKeys, true) }
        LazyVStack(spacing: 0) {
          ForEach(rows, id: \.path) { item in
            if item.path != rows.first?.path { Divider().padding(.leading, 60) }
            row(item).keyRow(item.path)
          }
        }.background(
          Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        ).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
          .rowKeys(
            m,
            RowKeys(
              name: "disk", ids: rows.map(\.path), url: { URL(fileURLWithPath: $0) },
              open: { path in rows.first { $0.path == path }.map(open) }))
        if rows.isEmpty { ContentUnavailableView.search(text: query) }
      }.padding(.horizontal, 28).padding(.vertical, 16).frame(maxWidth: 1000)
        .frame(maxWidth: .infinity)
    }
    .searchable(text: $query, prompt: m.l("Search this folder", "البحث في هذا المجلد"))
    .onSubmit(of: .search) {
      m.keys.spots["disk"] = rows.first.map { AnyHashable($0.path) }
      Keyboard.release()
      m.keys.landing += 1
    }
    .answers(m, .folder) { m.chooseToMeasure() }
    .toolbar {
      ToolbarItem(placement: .navigation) {
        Button {
          m.disk.removeLast()
        } label: {
          Label(m.l("Back", "رجوع"), systemImage: "chevron.backward")
        }.help(m.l("Back", "رجوع"))
      }
      ToolbarItem {
        Button {
          m.chooseToMeasure()
        } label: {
          Label(m.l("Choose a Folder…", "اختيار مجلد…"), systemImage: "folder.badge.plus")
        }.disabled(m.busy).help(m.l("Choose a Folder…", "اختيار مجلد…"))
      }
    }
  }

  // The way here. Any earlier folder opens again at once.
  @ViewBuilder var trail: some View {
    if m.disk.count > 1 {
      HStack(spacing: 6) {
        ForEach(Array(m.disk.enumerated()), id: \.element.id) { i, step in
          if i > 0 {
            Image(systemName: "chevron.forward").font(.system(size: 10, weight: .semibold))
              .foregroundStyle(.tertiary).accessibilityHidden(true)
          }
          let title = step.url.map(m.folderName) ?? ""
          if i == m.disk.count - 1 {
            Text(title).fontWeight(.semibold)
          } else {
            Button(title) { m.disk.removeLast(m.disk.count - 1 - i) }.buttonStyle(Keyed(.link))
          }
        }
      }.lineLimit(1)
    }
  }

  func map(_ sorted: [DiskResult.Entry]) -> some View {
    // Blocks that could not hold a name are drawn together. The list below has them all.
    let total = Double(max(1, sorted.reduce(0) { $0 + bytes($1) }))
    let large = Array(sorted.prefix(28).prefix { Double(bytes($0)) / total > 0.008 })
    let rest = sorted.dropFirst(large.count)
    let restBytes = rest.reduce(0) { $0 + bytes($1) }
    let values = large.map { Double(bytes($0)) } + (restBytes > 0 ? [Double(restBytes)] : [])
    return TreemapLayout(values: values) {
      ForEach(Array(large.enumerated()), id: \.element.path) { i, item in
        tile(item, share: Double(bytes(item)) / total, rank: i)
      }
      if restBytes > 0 {
        block(
          m.l("Smaller items", "عناصر أصغر"), m.bytes(restBytes), share: Double(restBytes) / total,
          rank: 99, folder: false, over: false)
      }
    }.frame(height: 300).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
  }
  private func tile(_ item: DiskResult.Entry, share: Double, rank: Int) -> some View {
    let folder = item.isDir == true
    let title = name(item)
    let amount = size(item)
    let action = folder ? m.l("Open ", "فتح ") : m.l("Show ", "عرض ")
    return Button {
      if folder { open(item) } else { show(item) }
    } label: {
      block(
        title, amount, app: item.path.hasSuffix(".app") ? item.path : nil, share: share,
        rank: rank, folder: folder, over: hovered == item.path)
    }.buttonStyle(Keyed(.plain)).onHover { hovered = $0 ? item.path : nil }
      .help(String("\(title) · \(amount)"))
      .accessibilityLabel(String("\(action)\(title), \(amount)"))
  }
  // One hue. The block's area carries the size; the shade only repeats its rank.
  func block(
    _ title: String, _ size: String, app: String? = nil, share: Double, rank: Int, folder: Bool,
    over: Bool
  ) -> some View {
    let shades: [(UInt32, UInt32)] = [
      (0x1757ac, 0x1b64be), (0x1b64be, 0x1757ac), (0x2370cd, 0x0f4a96), (0x257de0, 0x0e3d7e),
    ]
    let shade = shades[min(rank, 3)]
    let color =
      rank == 99 ? Color(light: 0x6c7480, dark: 0x4a4f58) : Color(light: shade.0, dark: shade.1)
    return GeometryReader { area in
      ZStack(alignment: .topLeading) {
        Rectangle().fill(color)
        if over { Rectangle().fill(.white.opacity(0.14)) }
        // An app is known by its icon where its name does not fit.
        if let app, area.size.width > 30, area.size.height > 30,
          area.size.width <= 64 || area.size.height > 76
        {
          Image(nsImage: NSWorkspace.shared.icon(forFile: app)).resizable()
            .frame(width: 26, height: 26).padding(6)
            .frame(
              maxWidth: .infinity, maxHeight: .infinity,
              alignment: area.size.width <= 64 ? .center : .bottomTrailing)
        }
        if area.size.width > 64 && area.size.height > 24 {
          VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: share > 0.15 ? 15 : 12, weight: .semibold)).lineLimit(1)
              .truncationMode(.tail)
            if area.size.height > 42 {
              Text(size).font(.system(size: share > 0.15 ? 13 : 11)).opacity(0.85).lineLimit(1)
            }
          }.foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 5)
        }
      }
    }.contentShape(Rectangle())
  }

  private func percent(_ item: DiskResult.Entry) -> String {
    let share = Double(bytes(item)) / Double(max(1, disk.total))
    return share.formatted(.percent.precision(.fractionLength(0)).locale(m.locale))
  }
  func row(_ item: DiskResult.Entry) -> some View {
    HStack(spacing: 12) {
      // The whole row opens the folder, so there is no small arrow to aim at.
      Button {
        open(item)
      } label: {
        HStack(spacing: 12) {
          Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable()
            .frame(width: 32, height: 32).accessibilityHidden(true)
          Text(name(item)).font(.item).lineLimit(1).truncationMode(.middle)
          Spacer(minLength: 12)
          Text(percent(item)).font(.detail).foregroundStyle(.secondary).monospacedDigit()
            .frame(width: 40, alignment: .trailing)
          Text(size(item)).font(.item).monospacedDigit().frame(minWidth: 84, alignment: .trailing)
          Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.tertiary).opacity(item.isDir == true ? 1 : 0)
            .accessibilityHidden(true)
        }.contentShape(Rectangle())
      }.buttonStyle(Keyed(.plain)).allowsHitTesting(item.isDir == true && !m.busy)
        .accessibilityLabel(
          String(
            "\(item.isDir == true ? m.l("Open ", "فتح ") : "")\(name(item)), \(size(item))"))
      Button {
        show(item)
      } label: {
        Label(m.l("Show in Finder", "إظهار في فايندر"), systemImage: "arrow.up.forward.app")
          .frame(width: 28, height: 28).contentShape(Rectangle())
      }.labelStyle(.iconOnly).buttonStyle(Keyed(.borderless))
        .help(m.l("Show in Finder", "إظهار في فايندر"))
    }.padding(.horizontal, 16).padding(.vertical, 8)
      .background(Color.primary.opacity(hovered == item.path ? 0.06 : 0))
      .onHover { hovered = $0 ? item.path : nil }
  }
}

// Blocks with areas in proportion to their values, kept as square as possible.
struct TreemapLayout: Layout {
  let values: [Double]
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions(by: CGSize(width: 600, height: 300))
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (view, rect) in zip(subviews, Self.rects(values, in: bounds)) {
      // The gap between blocks is the page showing through.
      let size = CGSize(width: max(0, rect.width - 2), height: max(0, rect.height - 2))
      view.place(
        at: CGPoint(x: rect.minX + 1, y: rect.minY + 1), proposal: ProposedViewSize(size))
    }
  }
  nonisolated static func rects(_ values: [Double], in bounds: CGRect) -> [CGRect] {
    let sum = values.reduce(0, +)
    guard sum > 0, bounds.width > 0, bounds.height > 0 else { return values.map { _ in .zero } }
    let areas = values.map { $0 / sum * bounds.width * bounds.height }
    var result: [CGRect] = []
    var rest = bounds
    var i = 0
    while i < areas.count {
      let side = min(rest.width, rest.height)
      func worst(_ row: ArraySlice<Double>) -> Double {
        let total = row.reduce(0, +)
        guard total > 0, side > 0, let low = row.min(), low > 0, let high = row.max() else {
          return .infinity
        }
        return max(side * side * high / (total * total), total * total / (side * side * low))
      }
      var end = i + 1
      while end < areas.count, worst(areas[i...end]) <= worst(areas[i..<end]) { end += 1 }
      let row = areas[i..<end]
      let depth = side > 0 ? row.reduce(0, +) / side : 0
      var offset = 0.0
      for area in row {
        let length = depth > 0 ? area / depth : 0
        result.append(
          rest.width >= rest.height
            ? CGRect(x: rest.minX, y: rest.minY + offset, width: depth, height: length)
            : CGRect(x: rest.minX + offset, y: rest.minY, width: length, height: depth))
        offset += length
      }
      if rest.width >= rest.height {
        rest = CGRect(
          x: rest.minX + depth, y: rest.minY, width: max(0, rest.width - depth),
          height: rest.height)
      } else {
        rest = CGRect(
          x: rest.minX, y: rest.minY + depth, width: rest.width,
          height: max(0, rest.height - depth))
      }
      i = end
    }
    return result
  }
}

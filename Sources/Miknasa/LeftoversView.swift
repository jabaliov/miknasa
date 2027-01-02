import SwiftUI

extension Model {
  // Reads names only. Nothing is opened, changed or sent anywhere.
  func findLeftovers() {
    guard !busy else { return }
    let policy = policy
    app = nil
    apps.show(nil)
    appReview = AppReview()
    taskTitle = l("Looking for files of removed apps", "نبحث عن بقايا التطبيقات المحذوفة")
    let id = UUID()
    token = id
    run(on: .apps) {
      try Leftovers.now(policy) { pace in Task { @MainActor in self.keep(id, pace) } }
    } done: { found in
      self.leftovers = found
      if self.page == .apps { self.path = [.leftovers] }
    }
  }
  func look(into left: Leftovers) {
    guard !busy else { return }
    app = left.app
    appReview = AppReview()
    appReview.official = left.guarded
    var scan = Scan()
    scan.files = left.files
    apps.show(allowed(scan))
    path = [.leftovers, .app]
  }
  // Right before the move: is the app still gone, and is each of these files still a leftover?
  nonisolated static func stillLeft(
    _ app: InstalledApp, _ plan: [Candidate], _ policy: FilePolicy
  ) throws {
    let now = try Leftovers.now(policy)
    let same = now.first { $0.app.bundle == app.bundle && !$0.guarded }
    let files = Set(same?.files.map(\.url) ?? [])
    let changed = plan.filter { !files.contains($0.url) }
    guard changed.isEmpty else { throw Failure.changed(changed.map(\.url.lastPathComponent)) }
    Leftovers.stop(plan)
  }
  func keepLeftovers(_ outcome: FilePolicy.Outcome) {
    let moved = Set(outcome.moved.map(\.id))
    leftovers = leftovers?.compactMap { left in
      var left = left
      left.files.removeAll { moved.contains($0.id) }
      return left.files.isEmpty ? nil : left
    }
  }
}

// The way in, above the list of apps.
struct LeftoversCard: View {
  let m: Model
  var body: some View {
    HStack(spacing: 14) {
      Tile(symbol: "app.dashed", color: .green6, size: 40)
      VStack(alignment: .leading, spacing: 3) {
        Text(m.l("Files of removed apps", "بقايا التطبيقات المحذوفة")).font(.item)
        Text(
          m.l("What stayed after an app was removed", "ما بقي على الجهاز بعد حذف التطبيق")
        ).font(.detail).foregroundStyle(.secondary)
      }
      Spacer(minLength: 12)
      Button(m.l("Find", "ابحث")) { m.findLeftovers() }.secondaryAction()
    }
  }
}

struct LeftoverList: View {
  let m: Model
  var all: [Leftovers] { m.leftovers ?? [] }
  var body: some View {
    Group {
      if all.isEmpty {
        Welcome(
          symbol: "checkmark", color: .green6,
          title: m.l("No leftovers found", "لا توجد بقايا"),
          text: m.l(
            "We found no files of removed apps.", "لم نجد ملفات لتطبيقات محذوفة.")
        ) {
          Button(m.l("Back to Apps", "العودة إلى التطبيقات")) { m.path = [] }.primaryAction()
        }
      } else {
        List(selection: m.spot("leftovers") as Binding<URL?>) {
          part(
            all.filter(\.known), m.l("Confirmed", "مؤكدة"),
            m.l("We know the app, and it is no longer here", "عرفنا التطبيق، ولم يعد على الجهاز"))
          part(
            all.filter { !$0.known }, m.l("Check first", "راجعها أولًا"),
            m.l(
              "Only the name says so, so look before you choose",
              "دليلنا الاسم وحده، فاطّلع عليها قبل الاختيار"))
        }.listStyle(.inset).disabled(m.busy)
          .listKeys(
            m,
            RowKeys(
              name: "leftovers", ids: (all.filter(\.known) + all.filter { !$0.known }).map(\.id),
              open: { id in all.first { $0.id == id }.map(m.look) }))
      }
    }.navigationTitle(m.l("Files of Removed Apps", "بقايا التطبيقات المحذوفة"))
      .toolbar {
        Button {
          m.findLeftovers()
        } label: {
          Label(m.l("Search Again", "ابحث من جديد"), systemImage: "arrow.clockwise")
        }.help(m.l("Search Again", "ابحث من جديد"))
      }
      .answers(m, .again) { m.findLeftovers() }
  }
  @ViewBuilder func part(_ list: [Leftovers], _ title: String, _ text: String) -> some View {
    if !list.isEmpty {
      Section {
        ForEach(list) { left in
          Button {
            m.look(into: left)
          } label: {
            LeftoverRow(m: m, left: left)
          }.buttonStyle(Keyed(.plain)).listRow(left.id)
        }
      } header: {
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
          Text(text).font(.detail).foregroundStyle(.secondary)
        }.padding(.top, 10).padding(.bottom, 4)
      }
    }
  }
}

struct LeftoverRow: View {
  let m: Model
  let left: Leftovers
  var note: String {
    if left.guarded { return m.l("Removed its own way", "له طريقة إزالة خاصة") }
    return m.items(left.files.count)
      + (left.starts > 0 ? m.l(" · Starts by itself", " · يعمل تلقائيًا") : "")
  }
  var body: some View {
    HStack(spacing: 12) {
      Tile(
        symbol: left.guarded ? "lock.shield.fill" : "app.dashed",
        color: left.guarded ? .neutral : left.known ? .green6 : .yellow4, size: 36)
      VStack(alignment: .leading, spacing: 2) {
        Text(left.app.name).font(.item).lineLimit(1)
        Text(note).font(.detail).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 12)
      if left.bytes > 0 { Text(m.bytes(left.bytes)).font(.item).monospacedDigit() }
      Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.tertiary).accessibilityHidden(true)
    }.padding(.vertical, 5).contentShape(Rectangle())
      .accessibilityElement(children: .combine)
  }
}

// Files for all users that stayed, because macOS did not get a password or an OK.
struct SharedStayed: View {
  let m: Model
  let count: Int
  let finder: Bool
  var body: some View {
    HStack(spacing: 14) {
      Tile(symbol: "lock.fill", color: .orange2, size: 40)
      VStack(alignment: .leading, spacing: 3) {
        Text(m.items(count) + m.l(" for all users stayed", " لكل المستخدمين لم تُنقل")).font(.item)
        Text(
          finder
            ? m.l(
              "Turn on Finder under Miknasa in Settings", "فعّل فايندر تحت مِكْنسَة في الإعدادات")
            : m.l("macOS needs your Mac password", "يحتاج macOS إلى كلمة مرور جهازك")
        ).font(.detail).foregroundStyle(.secondary)
      }.fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 12)
      if finder {
        Button(m.l("Open Settings", "فتح الإعدادات")) { Access.openSettings(.automation) }
          .secondaryAction()
      }
      Button(m.l("Try Again", "أعد المحاولة")) { m.tryAgain() }.secondaryAction()
    }
  }
}

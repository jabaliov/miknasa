import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct FindView: View {
  @Bindable var m: Model
  @State private var pending: Tool?
  @State private var more = false
  let folders = ["Downloads", "Documents", "Desktop", "Pictures", "Movies"].map {
    Model.userFolder($0)
  }

  func start(_ tool: Tool) {
    if Engine.cz.executable == nil { pending = tool } else { m.search(tool) }
  }
  var off: Bool { m.disabled.contains(Engine.cz.rawValue) }
  func card(_ tool: Tool, _ color: Color) -> some View {
    CardButton(
      symbol: tool.icon, color: color, title: m.l(tool.title.0, tool.title.1), text: m.about(tool),
      info: Info(m: m, about: tool.explain(m))
    ) { start(tool) }.disabled(m.busy || off)
  }
  func place(_ url: URL, _ color: Bool = false) -> some View {
    let chosen = m.folder == url
    return Button {
      m.folder = url
    } label: {
      VStack(spacing: 6) {
        Image(
          nsImage: FileManager.default.fileExists(atPath: url.path)
            ? NSWorkspace.shared.icon(forFile: url.path) : NSWorkspace.shared.icon(for: .folder)
        ).resizable().frame(width: 40, height: 40)
        Text(m.folderName(url)).font(.detail).fontWeight(chosen ? .semibold : .regular)
          .lineLimit(1).truncationMode(.middle)
      }.frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(
          chosen ? Color.accentColor.opacity(0.16) : .clear,
          in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        ).overlay {
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.accentColor.opacity(chosen ? 0.8 : 0), lineWidth: 1.5)
        }.contentShape(Rectangle())
    }.buttonStyle(Keyed(.plain)).environment(\.ringRadius, 12)
      .accessibilityAddTraits(chosen ? .isSelected : []).help(url.path)
  }

  var body: some View {
    if let finished = m.find.finished {
      Done(m: m, results: m.find, finished: finished)
    } else {
      form
    }
  }

  var form: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 26) {
        AccessNotice(m: m)
        if let scan = m.find.scan, case .engine(let tool, _) = scan.source, !scan.files.isEmpty {
          HStack(spacing: 12) {
            Tile(symbol: "clock.arrow.circlepath", color: .neutral)
            VStack(alignment: .leading, spacing: 2) {
              Text(m.l("Your last search is still here", "نتائج آخر بحث ما زالت هنا")).font(.item)
              Text(m.l(tool.title.0, tool.title.1) + " · " + m.items(scan.files.count))
                .font(.detail).foregroundStyle(.secondary)
            }
            Spacer()
            Button(m.l("Show", "عرض")) { m.path = [.found] }.secondaryAction()
          }.card()
        }
        VStack(alignment: .leading, spacing: 10) {
          Text(m.l("Where to look", "أين نبحث")).font(.system(size: 15, weight: .semibold))
          HStack(spacing: 6) {
            ForEach(folders.prefix(1), id: \.self) { place($0).lands(m) }
            ForEach(folders.dropFirst(), id: \.self) { place($0) }
            if !folders.contains(m.folder) { place(m.folder) }
            Button {
              if let url = m.choose() { m.folder = url }
            } label: {
              VStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 18, weight: .medium))
                  .foregroundStyle(.secondary).frame(width: 40, height: 40)
                  .background(Color.primary.opacity(0.08), in: Circle())
                Text(m.l("Other…", "مجلد آخر…")).font(.detail)
              }.frame(maxWidth: .infinity).padding(.vertical, 10).contentShape(Rectangle())
            }.buttonStyle(Keyed(.plain))
          }.card(8)
        }
        VStack(alignment: .leading, spacing: 10) {
          Text(m.l("What to find", "عمّ نبحث")).font(.system(size: 15, weight: .semibold))
          if off || m.busy {
            Label(
              off
                ? m.l(
                  "Searching is off. Turn Czkawka on in Settings › Scanning Tools.",
                  "البحث متوقف. فعّل Czkawka من الإعدادات › أدوات الفحص.")
                : m.l(
                  "You can search when the current task ends.",
                  "يمكنك البحث بعد انتهاء المهمة الحالية."), systemImage: "info.circle"
            ).foregroundStyle(.secondary)
          }
          card(.dup, .blue1)
          card(.image, .magenta5)
          card(.big, .orange2)
          DisclosureGroup(isExpanded: $more) {
            VStack(spacing: 10) {
              card(.empty, .neutral)
              card(.broken, .neutral)
              card(.video, .neutral)
            }.padding(.top, 10)
          } label: {
            Button(m.l("More searches", "عمليات بحث أخرى")) { more.toggle() }
              .buttonStyle(Keyed(.plain)).foregroundStyle(.secondary)
          }.padding(.top, 4)
        }
      }.padding(.horizontal, 28).padding(.vertical, 20).frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }
    .answers(m, .folder) { if let url = m.choose() { m.folder = url } }
    .alert(
      m.l("Download the search tool?", "تنزيل أداة البحث؟"),
      isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      presenting: pending
    ) { tool in
      Button(m.l("Download and Search", "تنزيل وبحث")) { m.search(tool) }
      Button(m.l("Cancel", "إلغاء"), role: .cancel) {}
    } message: { _ in
      Text(
        m.l(
          "Searching uses Czkawka, a free tool from GitHub (27 MB). You are asked only once.",
          "يستخدم البحث أداة Czkawka المجانية من GitHub (٢٧ م.ب). نسألك مرة واحدة فقط."))
    }
  }
}

extension Model {
  func leftOut(_ scan: Scan?) -> String? {
    guard let count = scan?.projects, count > 0 else { return nil }
    return l(
      "Projects and programs left out: \(number(count)). They may need both copies. To search one, choose its folder.",
      "مشاريع وبرامج لم تُعرض ملفاتها: \(number(count)). قد تحتاج إلى النسختين. للبحث في أحدها اختر مجلده."
    )
  }
  func about(_ tool: Tool) -> String {
    switch tool {
    case .dup:
      l(
        "Exact copies of the same file. One always stays.",
        "نسخ مطابقة للملف نفسه. تبقى نسخة واحدة دائمًا.")
    case .image:
      l(
        "Photos that look alike. Compare before you choose.",
        "صور متقاربة الشكل. قارن قبل أن تختار.")
    case .big:
      l("The files that take the most space.", "الملفات التي تأخذ أكبر مساحة.")
    case .empty: l("Folders with nothing inside.", "مجلدات لا تحتوي على شيء.")
    case .broken: l("Files this Mac could not open.", "ملفات لم يستطع جهازك فتحها.")
    default: l("Needs FFmpeg on this Mac.", "يحتاج إلى وجود FFmpeg على الجهاز.")
    }
  }
}

struct FoundFiles: View {
  let m: Model
  var body: some View {
    if let scan = m.find.scan, case .engine(let tool, _) = scan.source {
      if scan.files.isEmpty {
        Welcome(
          symbol: "checkmark", color: .green6, title: m.l("Nothing found", "لم نجد شيئًا"),
          text: m.blocked.isEmpty
            ? m.leftOut(scan)
              ?? m.l("Try another folder or another search.", "جرّب مجلدًا آخر أو بحثًا آخر.")
            : m.l(
              "But macOS did not let Miknasa open \(m.names(m.blocked)).",
              "لكن macOS لم يسمح لمِكْنسَة بفتح \(m.names(m.blocked)).")
        ) {
          if !m.blocked.isEmpty {
            Button(m.l("Fix Access…", "حل مشكلة الوصول…")) { m.helping = true }.secondaryAction()
          }
          Button(m.l("Search Again", "بحث جديد")) { m.path = [] }.primaryAction()
        }
      } else {
        FileList(
          m: m, results: m.find, files: scan.files, about: tool.explain(m), short: m.about(tool),
          cleans: true
        )
        .navigationTitle(m.l(tool.title.0, tool.title.1))
      }
    }
  }
}

// The files themselves, one level below the summary.
struct FileList: View {
  let m: Model
  @Bindable var results: Results
  let files: [Candidate]
  let about: Explanation
  let short: String
  // Search results are cleaned from here. Cleaning categories are cleaned from the summary.
  var cleans = false
  @State private var plan: TrashPlan?
  @State private var look: URL?
  @Environment(\.dismiss) private var dismiss
  struct Group: Identifiable {
    let id: String
    let files: [Candidate]
    let bytes: UInt64
  }
  var groups: [Group] {
    guard files.first?.kind.keepsOne == true else {
      return [Group(id: "", files: matches, bytes: 0)]
    }
    return Dictionary(grouping: matches, by: \.group).map {
      Group(id: $0.key, files: $0.value, bytes: $0.value.reduce(0) { $0 + $1.bytes })
    }.sorted { ($1.bytes, $0.id) < ($0.bytes, $1.id) }
  }
  var matches: [Candidate] { results.filter.visible(files, results.selection) }
  // The last copy of a group stays unselected.
  func isLastCopy(_ file: Candidate, _ group: Group) -> Bool {
    file.kind.keepsOne && !results.selection.contains(file.id)
      && !(results.scan?.files.contains {
        $0.group == file.group && $0.id != file.id && !results.selection.contains($0.id)
      } ?? false)
  }

  var spot: Binding<URL?> { m.spot("files") }
  var rows: RowKeys<URL> {
    RowKeys(
      name: "files", ids: groups.flatMap(\.files).map(\.id), url: { $0 }, tick: tick,
      open: { look = $0 },
      // Selecting everything among copies would leave none, so it takes only the extra ones.
      all: {
        if files.first?.kind == .duplicate {
          results.selectExtraCopies()
        } else if files.first?.kind.keepsOne != true {
          results.selection.formUnion(files.map(\.id))
        } else {
          NSSound.beep()
        }
      })
  }
  func tick(_ id: URL) {
    guard let group = groups.first(where: { $0.files.contains { $0.id == id } }),
      let file = group.files.first(where: { $0.id == id })
    else { return }
    if results.selection.contains(id) {
      results.selection.remove(id)
    } else if isLastCopy(file, group) {
      NSSound.beep()
    } else {
      results.selection.insert(id)
    }
  }
  // For exact copies one press picks the extra ones, then asks to confirm.
  func askToMove() {
    if results.selection.isEmpty, files.first?.kind == .duplicate { results.selectExtraCopies() }
    m.prepare(results.selected, from: results) { plan = $0 }
  }
  // From the search field to the first result.
  func found() {
    spot.wrappedValue = rows.ids.first
    Keyboard.release()
    m.keys.landing += 1
  }

  var body: some View {
    let ids = Set(files.map(\.id))
    let chosen = files.filter { results.selection.contains($0.id) }
    let total = chosen.reduce(0) { $0 + $1.bytes }
    List(selection: spot) {
      HStack(spacing: 4) {
        Text(short).foregroundStyle(.secondary)
        Info(m: m, about: about)
        Spacer()
        Text(
          m.items(files.count) + " · \u{2068}" + m.bytes(files.reduce(0) { $0 + $1.bytes })
            + "\u{2069}"
        )
        .foregroundStyle(.secondary).monospacedDigit()
      }.listRowSeparator(.hidden)
      if cleans, let text = m.leftOut(results.scan) {
        Label(text, systemImage: "folder.badge.gearshape").font(.detail)
          .foregroundStyle(.secondary).listRowSeparator(.hidden)
      }
      ForEach(groups) { group in
        if group.id.isEmpty {
          ForEach(group.files) { row($0, group) }
        } else {
          Section {
            ForEach(group.files) { row($0, group) }
          } header: {
            Text(m.items(group.files.count) + " · \u{2068}" + m.bytes(group.bytes) + "\u{2069}")
          }
        }
      }
    }.listStyle(.inset)
      .listKeys(m, rows)
      .answers(m, .trash) { if cleans { askToMove() } }
      .answers(m, .look) { look = m.keys.pointed }
      .overlay {
        if matches.isEmpty { ContentUnavailableView.search(text: results.filter.query) }
      }
      .searchable(text: $results.filter.query, prompt: m.l("Search files", "البحث في الملفات"))
      .onSubmit(of: .search) { found() }
      .onDisappear { results.filter = ReviewFilter() }
      .toolbar {
        Picker(m.l("Sort", "الترتيب"), selection: $results.filter.byName) {
          Text(m.l("By Size", "حسب الحجم")).tag(false)
          Text(m.l("By Name", "حسب الاسم")).tag(true)
        }.pickerStyle(.menu)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        ActionBar {
          Text(
            chosen.isEmpty
              ? m.l("Nothing selected", "لا يوجد تحديد")
              : m.items(chosen.count) + " · \u{2068}" + m.bytes(total) + "\u{2069}"
          ).font(.item).foregroundStyle(chosen.isEmpty ? .secondary : .primary).monospacedDigit()
            .contentTransition(.numericText()).animation(.smooth, value: total)
        } trailing: {
          if !chosen.isEmpty {
            Button(m.l("Deselect All", "إلغاء التحديد")) { results.selection.subtract(ids) }
              .secondaryAction()
          }
          if !cleans {
            Button(m.l("Select All", "تحديد الكل")) { results.selection.formUnion(ids) }
              .secondaryAction().disabled(chosen.count == files.count)
            Button(m.l("Done", "تم")) { dismiss() }.primaryAction()
          } else {
            let extras = chosen.isEmpty && files.first?.kind == .duplicate
            Button {
              askToMove()
            } label: {
              Text(
                extras
                  ? m.l("Clean Extra Copies", "نظّف النسخ الزائدة") + " · \u{2068}"
                    + m.bytes(Candidate.extraBytes(files)) + "\u{2069}"
                  : m.l("Move to Trash", "نقل إلى السلة")
              ).fontWeight(.semibold)
            }.primaryAction().disabled(chosen.isEmpty && !extras || m.busy)
              .help(
                extras
                  ? m.l("Keeps the oldest file in each group", "يُبقي أقدم ملف في كل مجموعة") : "")
          }
        }
      }
      .sheet(item: $plan) { ConfirmTrash(m: m, results: results, files: $0.files, left: $0.left) }
      .quickLookPreview($look)
  }

  func row(_ file: Candidate, _ group: Group) -> some View {
    let last = isLastCopy(file, group)
    // An app's own name and icon say more than a folder called com.company.product.
    let app = file.kind == .cleanup || file.kind == .cache ? AppNames.app(for: file.url) : nil
    return HStack(spacing: 12) {
      Toggle(
        isOn: Binding(
          get: { results.selection.contains(file.id) },
          set: {
            if $0 { results.selection.insert(file.id) } else { results.selection.remove(file.id) }
          })
      ) {
        HStack(spacing: 10) {
          Image(nsImage: NSWorkspace.shared.icon(forFile: (app ?? file.url).path)).resizable()
            .frame(width: 32, height: 32).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(app.map(AppNames.name) ?? file.url.lastPathComponent).font(.item).lineLimit(1)
              .truncationMode(.middle)
            Text(reason(file) + "\u{2068}" + place(file, named: app != nil) + "\u{2069}")
              .font(.detail)
              .foregroundStyle(.secondary)
              .lineLimit(1).truncationMode(.middle)
          }
          Spacer(minLength: 12)
          if last {
            Label(m.l("Stays", "تبقى"), systemImage: "checkmark.shield").font(.detail)
              .foregroundStyle(.secondary)
          }
          VStack(alignment: .trailing, spacing: 2) {
            Text(m.bytes(file.bytes)).font(.item).monospacedDigit()
            Text(m.date(file.modified)).font(.detail).foregroundStyle(.secondary)
          }
        }
      }.toggleStyle(KeyedToggle(.checkbox)).disabled(last)
      Button {
        look = file.url
      } label: {
        Label(m.l("Quick Look", "نظرة سريعة"), systemImage: "eye")
          .frame(width: 28, height: 28).contentShape(Rectangle())
      }.labelStyle(.iconOnly).buttonStyle(Keyed(.borderless)).help(m.l("Quick Look", "نظرة سريعة"))
    }.padding(.vertical, 3).listRow(file.id).help(file.url.path)
      .contextMenu {
        Button(m.l("Quick Look", "نظرة سريعة")) { look = file.url }
        Button(m.l("Show in Finder", "إظهار في فايندر")) {
          NSWorkspace.shared.activateFileViewerSelecting([file.url])
        }
      }
  }
  func reason(_ file: Candidate) -> String {
    guard file.kind == .broken, let damage = Damage(rawValue: file.group) else { return "" }
    return switch damage {
    case .empty: m.l("Empty · ", "فارغ · ")
    case .webPage: m.l("A web page, not the real file · ", "صفحة ويب وليس الملف نفسه · ")
    case .unreadable: m.l("Did not open · ", "لم يُفتح · ")
    }
  }
  func place(_ file: Candidate, named: Bool) -> String {
    let folder = (named ? file.url : file.url.deletingLastPathComponent()).path
    let home = Model.home.path
    return folder.hasPrefix(home) ? "~" + folder.dropFirst(home.count) : folder
  }
}

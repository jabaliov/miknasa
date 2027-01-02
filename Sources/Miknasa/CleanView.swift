import SwiftUI

// Scan, choose, confirm, done. One decision on each screen.
struct CleanView: View {
  @Bindable var m: Model
  var body: some View {
    VStack(spacing: 0) {
      if let finished = m.clean.finished {
        Steps(m: m, now: finished.count > 0 ? 3 : 2)
        Done(m: m, results: m.clean, finished: finished)
      } else if let scan = m.clean.scan {
        Steps(m: m, now: 1)
        Found(m: m, results: m.clean, scan: scan)
      } else {
        Steps(m: m, now: 0)
        Start(m: m)
      }
    }
  }
}

private struct Start: View {
  let m: Model
  var free: UInt64 { m.space.count == 2 ? m.space[1] : 0 }
  var body: some View {
    GeometryReader { area in
      ScrollView {
        VStack(spacing: 28) {
          if !m.blocked.isEmpty || m.binWaits {
            VStack(spacing: 12) {
              AccessNotice(m: m)
              TrashNotice(m: m)
            }
          }
          VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
              Text(m.bytes(free)).font(.hero)
              Text(m.l("free", "متاحة")).font(.system(size: 20)).foregroundStyle(.secondary)
              Spacer()
              if m.full > 0.9 {
                Label(m.l("Almost full", "شبه ممتلئ"), systemImage: "exclamationmark.triangle.fill")
                  .font(.item).symbolRenderingMode(.multicolor)
              }
              Info(
                m: m,
                about: .init(
                  title: m.l("Your storage", "مساحة جهازك"),
                  lines: [
                    .init(
                      symbol: "internaldrive", title: m.l("Free", "متاح"),
                      text: m.l(
                        "The same number System Settings shows. macOS can also clear some of its own files when it needs room.",
                        "الرقم نفسه في إعدادات النظام. ويمكن لـ macOS إخلاء بعض ملفاته عند الحاجة.")
                    ),
                    .init(
                      symbol: "gauge.with.dots.needle.67percent",
                      title: m.l("Why it matters", "لماذا يهم"),
                      text: m.l(
                        "Updates, downloads and large files need free space to work.",
                        "تحتاج التحديثات والتنزيلات والملفات الكبيرة إلى مساحة متاحة.")),
                  ]))
            }
            DiskMeter(m: m)
          }.card(22)
          VStack(spacing: 12) {
            Button {
              m.scanMac()
            } label: {
              Label(m.l("Scan My Mac", "افحص جهازي"), systemImage: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold)).padding(.horizontal, 28)
            }.primaryAction(hero: true).keyboardShortcut(.defaultAction).disabled(m.busy).lands(m)
            Text(promise).font(.detail).foregroundStyle(.secondary)
            if m.needsDownload {
              HStack(spacing: 4) {
                Text(
                  m.l(
                    "First time: gets the free tool Mole (14 MB).",
                    "أول مرة: تنزيل أداة Mole المجانية (١٤ م.ب).")
                ).foregroundStyle(.secondary)
                Button(m.l("Scan without it", "افحص بدونها")) { m.scanMac(download: false) }
                  .buttonStyle(Keyed(.link))
              }.font(.detail)
            }
          }
          VStack(alignment: .leading, spacing: 10) {
            Text(m.l("Looking for something else?", "تبحث عن شيء آخر؟")).font(.item)
              .foregroundStyle(.secondary)
            HStack(spacing: 12) {
              CardButton(
                symbol: "doc.on.doc.fill", color: .orange2,
                title: m.l("Repeated files", "ملفات مكررة"),
                text: m.l("Copies and similar photos", "نسخ زائدة وصور متشابهة")
              ) { m.page = .find }
              CardButton(
                symbol: "chart.bar.fill", color: .aqua3,
                title: m.l("What takes space", "ما يأخذ المساحة"),
                text: m.l("A map of your folders", "خريطة لمجلداتك")
              ) { m.page = .disk }
            }
          }
        }.padding(.horizontal, 32).padding(.vertical, 20).frame(maxWidth: 680)
          .frame(maxWidth: .infinity, minHeight: area.size.height)
      }
    }
  }
  var promise: String {
    let time =
      m.usualScan >= 60
      ? m.l("About ", "نحو ") + m.minutes(Int((m.usualScan / 60).rounded(.up)))
      : m.usualScan > 0
        ? m.l("Less than a minute", "أقل من دقيقة") : m.l("A few minutes", "بضع دقائق")
    let last = m.lastScan.map { m.l("Last scan ", "آخر فحص ") + m.ago($0) + " · " } ?? ""
    return last + time + " · "
      + m.l("Nothing moves until you approve it", "لا يُنقل أي شيء قبل موافقتك")
  }
}

private struct Found: View {
  let m: Model
  let results: Results
  let scan: Scan
  @State private var plan: TrashPlan?
  @State private var reasons = false
  @State private var pointed: String?
  func size(_ files: [Candidate]) -> UInt64 { files.reduce(0) { $0 + $1.bytes } }
  var old: Bool { Date().timeIntervalSince(scan.date) >= Keep.soon }

  var body: some View {
    page.sheet(isPresented: $reasons) { Skipped(m: m, scan: scan) }
  }
  @ViewBuilder var page: some View {
    let groups = results.groups
    let recommended = groups.filter(\.bucket.recommended).flatMap(\.files)
    let selected = results.selected
    // With no choice made, the button takes the recommended files. Both ask to confirm.
    let chosen = selected.isEmpty ? recommended : selected
    if scan.files.isEmpty {
      if m.binWaits { TrashNotice(m: m).padding(.horizontal, 28).frame(maxWidth: 680) }
      Welcome(
        symbol: "checkmark", color: .green6,
        title: m.l("Nothing to clean", "لا يوجد ما يحتاج إلى تنظيف"),
        text: m.blocked.isEmpty
          ? m.l(
            "Your Mac has no temporary files worth removing now.",
            "لا توجد ملفات مؤقتة تستحق التنظيف الآن.")
          : m.l(
            "But macOS did not let Miknasa open \(m.names(m.blocked)).",
            "لكن macOS لم يسمح لمِكْنسَة بفتح \(m.names(m.blocked)).")
      ) {
        if !m.blocked.isEmpty {
          Button(m.l("Fix Access…", "حل مشكلة الوصول…")) { m.helping = true }.secondaryAction()
        } else if scan.incomplete || scan.skipped > 0 {
          Button(m.l("What was left out", "ما لم يُعرض")) { reasons = true }.secondaryAction()
        }
        Button(m.l("Done", "تم")) { results.show(nil) }.primaryAction()
      }
    } else {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          if !m.blocked.isEmpty || m.binWaits || old {
            VStack(spacing: 12) {
              AccessNotice(m: m)
              TrashNotice(m: m)
              if old { OldScan(m: m, date: scan.date) }
            }
          }
          summary(groups, chosen, custom: !selected.isEmpty)
          section(
            m.l("Recommended", "ننصح بتنظيفه"),
            .init(
              title: m.l("Recommended", "ننصح بتنظيفه"),
              lines: [
                .init(
                  symbol: "checkmark.seal", title: m.l("Why these", "لماذا هذه"),
                  text: m.l(
                    "They sit in folders meant for temporary files and logs. Apps make them again when needed.",
                    "موجودة في مجلدات مخصصة للملفات المؤقتة والسجلات، وتنشئها التطبيقات من جديد عند الحاجة."
                  ))
              ]), groups.filter(\.bucket.recommended))
          section(
            m.l("Up to you", "القرار لك"),
            .init(
              title: m.l("Up to you", "القرار لك"),
              lines: [
                .init(
                  symbol: "hand.raised",
                  title: m.l("Why we do not recommend them", "لماذا لا ننصح بها تلقائيًا"),
                  text: m.l(
                    "You may still need some of them, so only you can decide.",
                    "قد تحتاج إلى بعضها، فالقرار لك وحدك."))
              ]), groups.filter { !$0.bucket.recommended })
          if scan.incomplete || scan.skipped > 0 {
            Button(m.l("Some items were left out. See why", "لم تُعرض بعض العناصر. اعرف السبب")) {
              reasons = true
            }.buttonStyle(Keyed(.link)).font(.detail)
          }
        }.padding(.horizontal, 28).padding(.vertical, 12).frame(maxWidth: 860)
          .frame(maxWidth: .infinity)
          .rowKeys(m, rows)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        ActionBar {
          // An old scan already offers a new one at the top.
          if !old {
            Button(m.l("Scan Again", "فحص جديد")) { m.scanMac() }.secondaryAction().disabled(m.busy)
          }
          if !selected.isEmpty {
            Button(m.l("Clear Choice", "إلغاء التحديد")) { results.selection = [] }
              .secondaryAction()
          }
        } trailing: {
          Button {
            m.prepare(chosen, from: results) { plan = $0 }
          } label: {
            Text(
              (selected.isEmpty && !recommended.isEmpty
                ? m.l("Clean Recommended", "نظّف الموصى به") : m.l("Clean Selected", "نظّف المحدد"))
                + (chosen.isEmpty ? "" : " · \u{2068}" + m.bytes(size(chosen)) + "\u{2069}")
            ).fontWeight(.semibold).monospacedDigit().contentTransition(.numericText())
          }.primaryAction().keyboardShortcut(m.keys.onRow ? nil : .defaultAction)
            .disabled(chosen.isEmpty || m.busy)
        }
      }
      .answers(m, .trash) { m.prepare(chosen, from: results) { plan = $0 } }
      .sheet(item: $plan) { ConfirmTrash(m: m, results: results, files: $0.files, left: $0.left) }
    }
  }

  var rows: RowKeys<Bucket> {
    let groups = results.groups
    let ordered = groups.filter(\.bucket.recommended) + groups.filter { !$0.bucket.recommended }
    return RowKeys(
      name: "clean", ids: ordered.map(\.bucket),
      tick: { bucket in
        let ids = Set(groups.first { $0.bucket == bucket }?.files.map(\.id) ?? [])
        if ids.isSubset(of: results.selection) {
          results.selection.subtract(ids)
        } else {
          results.selection.formUnion(ids)
        }
      },
      open: { m.path = [.bucket($0)] },
      all: { results.selection = Set(scan.files.map(\.id)) })
  }

  // The number, what it means for free space, and where it comes from.
  func summary(_ groups: [Scan.Group], _ chosen: [Candidate], custom: Bool) -> some View {
    let bytes = size(chosen)
    let taken = Dictionary(grouping: chosen, by: \.bucket).mapValues(size)
    let free = m.space.count == 2 ? m.space[1] : 0
    // The recommended files are already cleaned and nothing else is chosen yet.
    let nothing = chosen.isEmpty
    return VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(m.bytes(nothing ? size(scan.files) : bytes)).font(.hero).contentTransition(
          .numericText()
        )
        .animation(.smooth, value: bytes)
        Text(
          nothing
            ? m.l("left for you to decide", "باقية والقرار لك")
            : custom
              ? m.l("selected", "محددة")
              : m.l("safe to clean", "يمكن تنظيفها")
        ).font(.system(size: 20)).foregroundStyle(.secondary)
        Spacer()
        if !nothing {
          VStack(alignment: .trailing, spacing: 2) {
            Text(m.l("Free space", "المساحة المتاحة")).font(.detail).foregroundStyle(.secondary)
            HStack(spacing: 6) {
              Text(m.bytes(free)).foregroundStyle(.secondary)
              Image(systemName: "arrow.forward").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary).accessibilityLabel(m.l("becomes", "تصبح"))
              Text(m.bytes(free + bytes)).fontWeight(.semibold)
                .contentTransition(.numericText()).animation(.smooth, value: bytes)
            }.font(.system(size: 14)).monospacedDigit()
          }.accessibilityElement(children: .combine)
            .help(m.l("After you empty the Trash", "بعد إفراغ السلة"))
        }
      }
      PartsBar(
        m: m,
        parts: groups.map {
          .init(
            id: $0.bucket.rawValue, title: m.l($0.bucket.title.0, $0.bucket.title.1),
            bytes: $0.bytes, color: $0.bucket.color, faded: (taken[$0.bucket] ?? 0) == 0)
        }, legend: false, pointed: pointed, point: { pointed = $0 })
      if scan.basic != nil {
        Label(
          scan.basic == .offline
            ? m.l(
              "Basic scan only. Mole could not be downloaded. Check your internet, then scan again.",
              "هذا فحص أساسي فقط. تعذر تنزيل Mole. تحقق من الإنترنت ثم افحص من جديد.")
            : scan.basic == .failed
              ? m.l(
                "Basic scan only. The full one could not finish. Scan again to retry.",
                "هذا فحص أساسي فقط. لم يكتمل الفحص الكامل. افحص من جديد للمحاولة.")
              : m.l(
                "Basic scan only. A full one finds more and needs Mole.",
                "هذا فحص أساسي فقط. الفحص الكامل يجد أكثر ويحتاج إلى Mole."),
          systemImage: "info.circle"
        ).font(.detail).foregroundStyle(.secondary)
      }
      if !old {
        TimelineView(.everyMinute) { _ in
          Text(m.l("Scanned ", "فُحص ") + m.ago(scan.date)).font(.detail)
            .foregroundStyle(.secondary)
        }
      }
    }.card(22)
  }

  @ViewBuilder func section(_ title: String, _ about: Explanation, _ groups: [Scan.Group])
    -> some View
  {
    if !groups.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 4) {
          Text(title).font(.system(size: 15, weight: .semibold))
          Info(m: m, about: about)
        }.padding(.leading, 4)
        VStack(spacing: 0) {
          ForEach(groups) { group in
            if group.id != groups.first?.id { Divider().padding(.leading, 90) }
            BucketRow(m: m, results: results, group: group, over: pointed == group.bucket.rawValue)
              .keyRow(group.bucket, quiet: true)
              .onHover { on in
                if on {
                  pointed = group.bucket.rawValue
                } else if pointed == group.bucket.rawValue {
                  pointed = nil
                }
              }
          }
        }.background(Color.primary.opacity(0.045))
          .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
      }
    }
  }
}

private struct BucketRow: View {
  let m: Model
  let results: Results
  let group: Scan.Group
  let over: Bool
  var body: some View {
    let ids = Set(group.files.map(\.id))
    let count = ids.intersection(results.selection).count
    let title = m.l(group.bucket.title.0, group.bucket.title.1)
    HStack(spacing: 12) {
      // Two sources give the system's mixed state when only part of a category is chosen.
      Toggle(
        sources: [count > 0, count == ids.count].map { on in
          Binding(
            get: { on },
            set: {
              if $0 {
                results.selection.formUnion(ids)
              } else {
                results.selection.subtract(ids)
              }
            })
        }, isOn: \.self
      ) { Text(title) }.labelsHidden().toggleStyle(KeyedToggle(.checkbox)).controlSize(.large)
      NavigationLink(value: Model.Route.bucket(group.bucket)) {
        HStack(spacing: 12) {
          Tile(symbol: group.bucket.icon, color: group.bucket.color)
          VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.item)
            Text(m.l(group.bucket.short.0, group.bucket.short.1)).font(.detail)
              .foregroundStyle(.secondary)
          }
          Spacer(minLength: 12)
          VStack(alignment: .trailing, spacing: 2) {
            Text(m.bytes(group.bytes)).font(.item).monospacedDigit()
            Text(
              count > 0 && count < ids.count
                ? m.number(count) + m.l(" of ", " من ") + m.number(ids.count)
                : m.items(ids.count)
            ).font(.detail).foregroundStyle(.secondary)
          }
        }.padding(.vertical, 11).contentShape(Rectangle())
      }.buttonStyle(Keyed(.plain)).help(m.l("See the files", "عرض الملفات"))
      Info(m: m, about: group.bucket.explain(m)).environment(\.quietKeys, false)
      Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.tertiary).accessibilityHidden(true)
    }.padding(.horizontal, 16)
      .background(Color.primary.opacity(over ? 0.05 : 0))
  }
}

// The choice always sits in the same place at the bottom of a page.
struct ActionBar<Leading: View, Trailing: View>: View {
  @ViewBuilder let leading: Leading
  @ViewBuilder let trailing: Trailing
  var body: some View {
    HStack(spacing: 10) {
      leading
      Spacer(minLength: 12)
      trailing
    }.padding(.horizontal, 20).padding(.vertical, 14).background(.bar)
      .overlay(alignment: .top) { Divider() }
  }
}

struct BucketFiles: View {
  let m: Model
  let bucket: Bucket
  var body: some View {
    FileList(
      m: m, results: m.clean, files: m.clean.groups.first { $0.bucket == bucket }?.files ?? [],
      about: bucket.explain(m), short: m.l(bucket.short.0, bucket.short.1)
    ).navigationTitle(m.l(bucket.title.0, bucket.title.1))
  }
}

struct Done: View {
  let m: Model
  let results: Results
  let finished: Results.Finished
  @State private var shown = false
  @State private var details = false
  var cleaning: Bool { results === m.clean }
  var body: some View {
    if finished.count == 0 {
      Welcome(
        symbol: "exclamationmark", color: .yellow4,
        title: m.l("Nothing was moved", "لم يُنقل أي شيء"),
        text: m.l("Every item stayed where it was.", "بقي كل عنصر في مكانه.")
      ) {
        Button(m.l("See Why", "اعرف السبب")) { details = true }.secondaryAction()
        Button(m.l("Back to the List", "العودة إلى القائمة")) { back() }.primaryAction()
      }.sheet(isPresented: $details) { NotMoved(m: m, lines: finished.failed) }
    } else {
      GeometryReader { area in
        ScrollView {
          VStack(spacing: 22) {
            VStack(spacing: 14) {
              Image(systemName: "checkmark").font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white).frame(width: 56, height: 56)
                .background(Color.green.gradient, in: Circle())
                .scaleEffect(shown ? 1 : 0.6).opacity(shown ? 1 : 0).accessibilityHidden(true)
              VStack(spacing: 6) {
                Text(
                  "\u{2068}" + m.bytes(finished.bytes) + "\u{2069}"
                    + (emptied
                      ? m.l(" cleaned for good", " حُذفت نهائيًا")
                      : m.l(" moved to the Trash", " في السلة الآن"))
                ).font(.page)
                Text(
                  emptied
                    ? m.l("The Trash is empty. All done.", "السلة فارغة. انتهيت.")
                    : m.l("One step left to get the space back.", "بقيت خطوة واحدة لتعود المساحة.")
                )
                .font(.lead).foregroundStyle(.secondary)
              }.multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 16) {
              DiskMeter(m: m, returning: shown && !emptied ? finished.bytes : 0)
              if !emptied {
                Divider()
                HStack(spacing: 12) {
                  Tile(symbol: "trash.fill", color: .neutral)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(m.l("Empty the Trash", "أفرغ السلة")).font(.item)
                    Text(
                      m.l(
                        "Look through it, then click Empty. After that, files cannot be put back.",
                        "اطّلع عليها ثم اضغط «إفراغ». بعدها لا يمكن الاسترجاع.")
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
            if !finished.failed.isEmpty {
              Button(
                m.l("Some items stayed in place. See why", "بقيت بعض العناصر في مكانها. اعرف السبب")
              ) { details = true }.buttonStyle(Keyed(.link))
            }
            if cleaning {
              VStack(spacing: 12) {
                if let left = results.scan, !left.files.isEmpty {
                  CardButton(
                    symbol: "checklist", color: .blue1,
                    title: m.l("Continue with the rest", "أكمل الباقي"),
                    text: "\u{2068}" + m.bytes(left.total) + "\u{2069}"
                      + m.l(" left from the same scan", " باقية من الفحص نفسه")
                  ) { back() }
                }
                CardButton(
                  symbol: "doc.on.doc.fill", color: .orange2,
                  title: m.l("Find repeated files", "ابحث عن الملفات المكررة"),
                  text: m.l("Extra copies and similar photos", "نسخ زائدة وصور متشابهة")
                ) {
                  leave()
                  m.page = .find
                }
              }
            }
            HStack(spacing: 10) {
              if !cleaning, results.scan?.files.isEmpty == false {
                Button(m.l("See What’s Left", "عرض الباقي")) { back() }.secondaryAction()
              }
              if !cleaning || results.scan?.files.isEmpty != false {
                Button(m.l("Done", "تم")) { leave() }.secondaryAction()
              }
            }
          }.padding(.horizontal, 32).padding(.vertical, 20).frame(maxWidth: 620)
            .frame(maxWidth: .infinity, minHeight: area.size.height)
        }
      }
      .onAppear { withAnimation(.smooth(duration: 0.6)) { shown = true } }
      .sheet(isPresented: $details) { NotMoved(m: m, lines: finished.failed) }
    }
  }
  var emptied: Bool { finished.emptied }
  // The rest of a clean up waits for later. A folder search starts over.
  func leave() {
    if cleaning, results.scan?.files.isEmpty == false {
      results.finished = nil
    } else {
      results.show(nil)
    }
  }
  func back() {
    results.finished = nil
    m.showFound()
  }
}

struct NotMoved: View {
  let m: Model
  let lines: [String]
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(m.l("Not moved", "لم تُنقل")).font(.page)
      List(Array(lines.enumerated()), id: \.offset) { _, line in
        Text("\u{2068}" + line + "\u{2069}").textSelection(.enabled)
      }
      HStack {
        Spacer()
        Button(m.l("Done", "تم")) { dismiss() }.primaryAction()
          .keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 520, height: 360)
  }
}

// Space that only the Trash still holds. It stays in sight until the Trash is emptied.
struct TrashNotice: View {
  let m: Model
  var title: String {
    let bytes = "\u{2068}" + m.bytes(m.bin.bytes) + "\u{2069}"
    guard m.bin.bytes >= 1_000_000 else {
      return m.items(m.bin.count) + m.l(" in the Trash", " في السلة")
    }
    return m.bin.whole
      ? bytes + m.l(" is waiting in the Trash", " تنتظر في السلة")
      : m.l("At least ", "في السلة ") + bytes + m.l(" is waiting in the Trash", " على الأقل")
  }
  var body: some View {
    if m.binWaits {
      HStack(spacing: 12) {
        Tile(symbol: "trash.fill", color: .neutral)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.item)
          Text(
            m.l(
              "Empty it to get the space back. Look through it first.",
              "أفرغها لتعود المساحة. اطّلع عليها أولًا.")
          ).font(.detail).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 12)
        Button(m.l("Open Trash", "فتح السلة")) { m.openTrash() }.secondaryAction()
      }.card()
    }
  }
}

// A gentle nudge. The old list can still be used.
private struct OldScan: View {
  let m: Model
  let date: Date
  var body: some View {
    HStack(spacing: 12) {
      Tile(symbol: "clock.arrow.circlepath")
      VStack(alignment: .leading, spacing: 2) {
        Text(m.l("Your last scan was ", "آخر فحص كان ") + m.ago(date)).font(.item)
        Text(
          m.l(
            "There may be more to clean now. A new scan takes ",
            "قد يوجد المزيد الآن. يستغرق الفحص الجديد ")
            + m.scanTime + "."
        ).font(.detail).foregroundStyle(.secondary)
      }.fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 12)
      Button(m.l("Scan Again", "فحص جديد")) { m.scanMac() }.secondaryAction().disabled(m.busy)
    }.card()
  }
}

struct TrashPlan: Identifiable {
  let id = UUID()
  let files: [Candidate]
  // Chosen, but gone or changed since the scan.
  var left = 0
}

struct ConfirmTrash: View {
  let m: Model
  let results: Results
  let files: [Candidate]
  var left = 0
  @State private var groups: [Scan.Group] = []
  @State private var all = false
  var cleaning: Bool {
    files.first.map { $0.kind == .cleanup || Candidate.Kind.quick.contains($0.kind) } ?? false
  }
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    let bytes = files.reduce(0) { $0 + $1.bytes }
    VStack(alignment: .leading, spacing: 20) {
      HStack(alignment: .top, spacing: 16) {
        Tile(symbol: "trash.fill", size: 48)
        VStack(alignment: .leading, spacing: 4) {
          Text(
            m.l("Move ", "نقل ") + "\u{2068}" + m.bytes(bytes) + "\u{2069}"
              + m.l(" to the Trash?", " إلى السلة؟")
          ).font(.system(size: 20, weight: .semibold))
          Text(
            m.l(
              "You can put items back until you empty the Trash.",
              "يمكنك استرجاع العناصر ما لم تُفرغ السلة.")
          ).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
      }
      if all {
        List(files) { file in
          HStack {
            Text("\u{2068}" + file.url.path + "\u{2069}").lineLimit(1).truncationMode(.middle)
              .help(file.url.path)
            Spacer()
            Text(m.bytes(file.bytes)).foregroundStyle(.secondary).monospacedDigit()
          }
        }.frame(height: 240).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      } else if cleaning {
        VStack(spacing: 12) {
          ForEach(groups) { group in
            HStack(spacing: 10) {
              Tile(symbol: group.bucket.icon, color: group.bucket.color, size: 24)
              Text(m.l(group.bucket.title.0, group.bucket.title.1))
              Spacer()
              Text(m.bytes(group.bytes)).monospacedDigit().foregroundStyle(.secondary)
            }
          }
        }.card()
      }
      if left > 0 {
        Label(
          m.items(left)
            + m.l(
              " gone or changed since the scan, so left out.",
              " اختفت أو تغيّرت بعد الفحص، فاستُبعدت."),
          systemImage: "clock.badge.exclamationmark"
        ).font(.detail).foregroundStyle(.secondary)
      }
      if cleaning || files.first?.kind == .duplicate {
        Label(
          cleaning
            ? m.l(
              "Quit open apps first for the best result.", "يفضّل إغلاق التطبيقات المفتوحة أولًا.")
            : m.l("One copy of each file stays.", "تبقى نسخة واحدة من كل ملف."),
          systemImage: cleaning ? "lightbulb" : "checkmark.shield"
        ).font(.detail).foregroundStyle(.secondary)
      }
      HStack(spacing: 10) {
        Button(
          all
            ? m.l("Hide Files", "إخفاء الملفات")
            : m.l("Show Files", "عرض الملفات") + " (" + m.number(files.count) + ")"
        ) { all.toggle() }.buttonStyle(Keyed(.link))
        Spacer()
        Button(m.l("Cancel", "إلغاء")) { dismiss() }.secondaryAction()
          .keyboardShortcut(.cancelAction)
        Button(m.l("Move to Trash", "نقل إلى السلة")) {
          dismiss()
          m.submit(files, from: results)
        }.primaryAction().keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 540).onAppear { groups = Scan.groups(files) }
  }
}

struct Skipped: View {
  let m: Model
  let scan: Scan
  @Environment(\.dismiss) private var dismiss
  func explanation(_ reason: Scan.Issue.Reason) -> String {
    switch reason {
    case .permission: m.l("Access denied", "الإذن مرفوض")
    case .read: m.l("Could not be read", "تعذرت قراءته")
    case .link: m.l("Points to another place", "يشير إلى مكان آخر")
    case .limit: m.l("Too many files to list", "عدد الملفات أكبر من حد العرض")
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(m.l("What was left out", "ما لم يُعرض")).font(.page)
      if scan.skipped > 0 {
        Label(
          m.items(scan.skipped)
            + m.l(
              " outside the safe places, or excluded by you. Miknasa never offers these.",
              " خارج الأماكن الآمنة أو استثنيتها بنفسك. لا تعرضها مِكْنسَة أبدًا."),
          systemImage: "lock.shield"
        ).fixedSize(horizontal: false, vertical: true)
      }
      if scan.incomplete {
        Text(
          m.l(
            "macOS did not let Miknasa read these places:",
            "لم تتمكن مِكْنسَة من فحص هذه الأماكن بالكامل:"))
        List(Array(scan.issues.enumerated()), id: \.offset) { _, issue in
          VStack(alignment: .leading) {
            Text(explanation(issue.reason))
            Text("\u{2068}" + issue.path + "\u{2069}").foregroundStyle(.secondary)
              .textSelection(.enabled)
          }
        }.frame(height: 220)
      }
      HStack {
        if scan.issues.contains(where: { $0.reason == .permission }) {
          SettingsLink { Text(m.l("Permissions…", "الصلاحيات…")) }.secondaryAction()
        }
        Spacer()
        Button(m.l("Done", "تم")) { dismiss() }.primaryAction().keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 540)
  }
}

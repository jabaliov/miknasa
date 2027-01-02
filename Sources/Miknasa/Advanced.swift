import SwiftUI

// Interactive tasks have their own trust boundary. No paths or actions come from a preview.
enum MoleAction: String, CaseIterable, Identifiable, Sendable {
  case clean, optimize, uninstall, slim, installer, purge, cleanRules, maintenanceRules, paths,
    external, enableID, disableID, completion
  var id: String { rawValue }
  var title: (String, String) {
    switch self {
    case .clean: ("Deep cleanup", "تنظيف شامل")
    case .optimize: ("Apply maintenance", "تنفيذ الصيانة")
    case .uninstall: ("Uninstall apps", "إزالة التطبيقات")
    case .slim: ("Remove Intel slices", "إزالة مكوّنات إنتل")
    case .installer: ("Manage installers", "إدارة المثبّتات")
    case .purge: ("Remove build artifacts", "تنظيف ملفات البناء")
    case .cleanRules: ("Protected paths", "مسارات محمية")
    case .maintenanceRules: ("Maintenance exclusions", "استثناءات الصيانة")
    case .paths: ("Developer folders", "مجلدات المطوّر")
    case .external: ("External volume metadata", "بيانات الأقراص الخارجية")
    case .enableID: ("Enable Touch ID for sudo", "تفعيل بصمة sudo")
    case .disableID: ("Disable Touch ID for sudo", "تعطيل بصمة sudo")
    case .completion: ("Configure shell completion", "إعداد إكمال أوامر الطرفية")
    }
  }
  var warning: (String, String) {
    switch self {
    case .clean:
      (
        "Mole will rescan and may permanently delete caches, logs and leftovers without asking per item. This is separate from Clean Up.",
        "يعيد Mole الفحص وقد يحذف ملفات مؤقتة وسجلات وبقايا نهائيًا دون سؤال عن كل عنصر. هذه العملية مستقلة عن «تنظيف الجهاز»."
      )
    case .external:
      (
        "Removes metadata on the chosen mounted drive. It may not be recoverable.",
        "يزيل ملفات البيانات الوصفية من القرص المحدد وقد يتعذّر استرجاعها."
      )
    case .optimize:
      (
        "Changes system services and caches and may require administrator authorization.",
        "يغيّر خدمات النظام وذاكرات التخزين المؤقت وقد يتطلب إذن المدير."
      )
    case .enableID, .disableID:
      (
        "Changes authentication for sudo system-wide, including other terminal sessions.",
        "يغيّر مصادقة sudo على مستوى النظام بما في ذلك جلسات الطرفية الأخرى."
      )
    case .completion: ("May edit shell startup files.", "قد يعدّل ملفات بدء تشغيل الطرفية.")
    case .cleanRules, .maintenanceRules, .paths:
      (
        "Edits Mole preferences. These settings are separate from your excluded folders.",
        "يعدّل إعدادات Mole المستقلة عن المجلدات التي استثنيتها."
      )
    case .slim:
      (
        "Modifies application binaries. Reinstallation may be needed to undo changes.",
        "يعدّل ملفات التطبيقات وقد تحتاج لإعادة التثبيت للتراجع."
      )
    case .uninstall:
      (
        "Choose apps and review associated data in Mole. Removal may affect saved data.",
        "اختر التطبيقات وراجع بياناتها داخل Mole. قد تتأثر البيانات المحفوظة."
      )
    default:
      (
        "Choose items in Mole. Some removals can be permanent.",
        "اختر العناصر في Mole. بعض عمليات الحذف قد تكون نهائية."
      )
    }
  }
  func arguments(volume: URL? = nil) throws -> [String] {
    switch self {
    case .cleanRules: return ["clean", "--whitelist"]
    case .maintenanceRules: return ["optimize", "--whitelist"]
    case .paths: return ["purge", "--paths"]
    case .enableID: return ["touchid", "enable"]
    case .disableID: return ["touchid", "disable"]
    case .external:
      guard let volume, volume.deletingLastPathComponent().path == "/Volumes",
        volume.resolvingSymlinksInPath().path == volume.path,
        (try volume.resourceValues(forKeys: [.isVolumeKey])).isVolume == true
      else { throw Failure.unsupported }
      return ["clean", "--external", volume.path]
    default: return [rawValue]
    }
  }
  static func quoted(_ value: String) throws -> String {
    guard !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
      throw Failure.verification
    }
    return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }
  // The system terminal owns the TTY and any OS authentication. The user
  // must explicitly type the displayed token there. There is no auto-answer.
  func prepare(volume: URL?, ar: Bool) throws -> URL {
    let exe = try Engine.mole.verified()
    let argv = try [exe.path] + arguments(volume: volume)
    let command = try argv.map(Self.quoted).joined(separator: " ")
    let fm = FileManager.default
    let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let file = directory.appendingPathComponent("Miknasa.command")
    let prompt =
      ar
      ? "اكتب MOLE للمتابعة، أو اضغط إدخال للإلغاء"
      : "Type MOLE to continue, or press Return to cancel"
    let script = """
      #!/bin/bash
      set -eu
      /bin/rm -f -- "$0"
      /bin/rmdir -- "$(/usr/bin/dirname "$0")" 2>/dev/null || true
      cd "$HOME"
      printf '%s\\n' \(try Self.quoted(ar ? warning.1:warning.0)) \(try Self.quoted(command)) \(try Self.quoted(prompt))
      IFS= read -r choice
      [[ "$choice" == MOLE ]] || exit 0
      exec \(command)
      """
    try Data(script.utf8).write(to: file, options: .withoutOverwriting)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    return file
  }
}

struct AdvancedPanel: View {
  let m: Model
  @State private var action: MoleAction?
  @State private var drive: URL?
  @State private var expanded = false
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Button {
        expanded.toggle()
      } label: {
        HStack {
          Tile(symbol: "terminal.fill", color: .neutral, size: 40)
          VStack(alignment: .leading, spacing: 3) {
            Text(m.l("Run Mole in Terminal", "تشغيل Mole في الطرفية")).font(.item)
            Text(m.l("For experts", "للخبراء")).font(.detail).foregroundStyle(.secondary)
          }.padding(.leading, 6)
          Spacer()
          Image(systemName: expanded ? "chevron.down" : "chevron.forward")
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
        }.contentShape(Rectangle())
      }.buttonStyle(Keyed(.plain)).accessibilityValue(
        expanded ? m.l("Expanded", "مفتوح") : m.l("Collapsed", "مغلق"))
      if expanded {
        Text(
          m.l(
            "Runs separately and may delete for good. Your selection and excluded folders do not apply there.",
            "تعمل مستقلة وقد تحذف نهائيًا. لا يسري عليها تحديدك ولا المجلدات التي استثنيتها.")
        ).foregroundStyle(.secondary)
        ForEach(MoleAction.allCases) { item in
          Button {
            drive = nil
            if item == .external {
              let panel = NSOpenPanel()
              panel.directoryURL = URL(fileURLWithPath: "/Volumes")
              panel.canChooseDirectories = true
              panel.canChooseFiles = false
              guard panel.runModal() == .OK, let url = panel.url else { return }
              drive = url
            }
            action = item
          } label: {
            Label(m.l(item.title.0, item.title.1) + "…", systemImage: "terminal")
          }.buttonStyle(Keyed(.link))
        }
      }
    }.card(14).sheet(item: $action) { item in
      VStack(alignment: .leading, spacing: 16) {
        Label(m.l(item.title.0, item.title.1), systemImage: "exclamationmark.triangle").font(
          .title2.bold())
        Text(m.l(item.warning.0, item.warning.1))
        if let drive { Text(drive.path).textSelection(.enabled) }
        Text(
          m.l(
            "This starts a separate operation, not the reviewed file list. Check the command in Terminal and type MOLE only if you accept its full scope. Press Return to cancel.",
            "هذه عملية منفصلة لا تقتصر على القائمة التي راجعتها. تحقق من الأمر في الطرفية واكتب MOLE فقط إذا وافقت على كامل نطاقه. اضغط إدخال للإلغاء."
          )
        ).foregroundStyle(.secondary)
        HStack {
          Button(m.l("Cancel", "إلغاء")) { action = nil }.secondaryAction().keyboardShortcut(
            .cancelAction)
          Spacer()
          Button(m.l("Open Terminal", "فتح الطرفية")) {
            let selected = drive
            let ar = m.ar
            action = nil
            m.taskTitle = m.l("Checking Mole", "التحقق من Mole")
            m.run(on: .tools) {
              try item.prepare(volume: selected, ar: ar)
            } done: { script in
              NSWorkspace.shared.open(
                [script],
                withApplicationAt: URL(
                  fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                configuration: NSWorkspace.OpenConfiguration()
              ) { _, error in
                if error != nil {
                  Task { @MainActor in m.notice = m.l("Could not open Terminal", "تعذّر فتح الطرفية")
                  }
                }
              }
            }
          }
        }
      }.padding(26).frame(width: 500)
    }
  }
}

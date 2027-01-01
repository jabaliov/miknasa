import Foundation

// Plain-language groups shown after a scan. Mole names its groups after where it looked,
// which says nothing to most people about what they would lose.
enum Bucket: String, CaseIterable, Identifiable, Sendable {
  case apps, browsers, logs, developer, installers, leftovers, other
  var id: String { rawValue }

  // Recommended means the location itself is a cache or a log that apps create again.
  // It never selects anything: the user still presses the button and confirms.
  var recommended: Bool { [.apps, .browsers, .logs].contains(self) }
  var icon: String {
    switch self {
    case .apps: "square.stack.3d.up.fill"
    case .browsers: "globe"
    case .logs: "doc.text.fill"
    case .developer: "hammer.fill"
    case .installers: "shippingbox.fill"
    case .leftovers: "app.dashed"
    case .other: "ellipsis"
    }
  }
  var title: (String, String) {
    switch self {
    case .apps: ("App temporary files", "ملفات التطبيقات المؤقتة")
    case .browsers: ("Browser temporary files", "ملفات المتصفحات المؤقتة")
    case .logs: ("Logs and old reports", "السجلات والتقارير القديمة")
    case .developer: ("Developer files", "ملفات المطورين")
    case .installers: ("Old installers", "ملفات تثبيت قديمة")
    case .leftovers: ("Leftovers of removed apps", "بقايا تطبيقات محذوفة")
    case .other: ("Other items", "عناصر أخرى")
    }
  }
  var explanation: (String, String) {
    switch self {
    case .apps:
      (
        "Apps create them again when needed. An app may open slower the first time.",
        "تنشئها التطبيقات من جديد عند الحاجة. قد يتأخر فتح التطبيق أول مرة."
      )
    case .browsers:
      (
        "Saved copies of web content. Bookmarks and passwords are not included.",
        "نسخ محفوظة من محتوى المواقع. لا تشمل المفضلة وكلمات المرور."
      )
    case .logs:
      (
        "Records apps keep for troubleshooting. Most people never open them.",
        "سجلات تحتفظ بها التطبيقات لتتبع الأعطال. أغلب الناس لا يفتحونها."
      )
    case .developer:
      (
        "Used by tools such as Xcode and npm. They may download or build them again.",
        "تستخدمها أدوات مثل Xcode وnpm. قد تعيد تنزيلها أو بناءها."
      )
    case .installers:
      (
        "Downloaded over 30 days ago. Keep any you may want to install again.",
        "نُزّلت قبل أكثر من ٣٠ يومًا. احتفظ بما قد تحتاج إلى تثبيته مرة أخرى."
      )
    case .leftovers:
      (
        "May hold settings of an app you plan to install again.",
        "قد تحتوي على إعدادات تطبيق تنوي تثبيته مرة أخرى."
      )
    case .other:
      (
        "Small items such as window positions. Look before you choose.",
        "عناصر متفرقة مثل مواضع النوافذ. اطّلع عليها قبل الاختيار."
      )
    }
  }
}

extension Candidate {
  var bucket: Bucket {
    switch kind {
    case .installer: return .installers
    case .log: return .logs
    default: break
    }
    let path = url.path.lowercased()
    if group == "App leftovers" { return .leftovers }
    if group == "Developer tools" || path.contains("/library/developer/") { return .developer }
    let parts = path.split(separator: "/")
    let isLog =
      parts.contains { ["logs", "crashreporter", "diagnosticreports", "crashpad"].contains($0) }
      || path.hasSuffix(".log")
    let isCache = kind == .cache || parts.contains { $0.contains("cache") }
    guard isLog || isCache else { return .other }
    if !isCache { return .logs }
    let browsers = [
      "microsoft edge", "microsoft.edge", "google/chrome", "google/googleupdater",
      "google.chrome", "firefox", "mozilla", "com.apple.safari", "brave", "opera", "vivaldi",
      "company.thebrowser", "/arc/",
    ]
    if browsers.contains(where: path.contains) { return .browsers }
    return isLog && !path.contains("/library/caches/") ? .logs : .apps
  }
}

extension Scan {
  struct Group: Identifiable {
    let bucket: Bucket
    let files: [Candidate]
    let bytes: UInt64
    var id: Bucket { bucket }
  }
  static func groups(_ files: [Candidate]) -> [Group] {
    // Always in the same order, so each category keeps its place from one scan to the next
    // and neighboring colors stay easy to tell apart.
    let found = Dictionary(grouping: files, by: \.bucket)
    return Bucket.allCases.compactMap { bucket in
      found[bucket].map {
        Group(bucket: bucket, files: $0, bytes: $0.reduce(0) { $0 + $1.bytes })
      }
    }
  }
  // One list from the built-in scan and Mole. Nothing is listed, or counted, twice.
  func adding(_ deep: Scan) -> Scan {
    let known = Set(deep.files.map(\.url.path))
    var result = deep
    result.issues += issues
    result.files += files.filter { file in
      var path = file.url.path
      while path.count > 1 {
        if known.contains(path) { return false }
        path = (path as NSString).deletingLastPathComponent
      }
      return true
    }
    result.files.sort { ($1.bytes, $0.url.path) < ($0.bytes, $1.url.path) }
    return result
  }
}

extension MoleList {
  // What an unfinished preview has listed so far. Only for showing progress.
  static func found(_ text: String) -> Int {
    text.split(separator: "\n").count { $0.hasPrefix("/") && $0.contains("  # ") }
  }
}

import SwiftUI

// AppKit takes the title bar, toolbar and menu direction from the launch language,
// so the choice must be in place before the app starts and changes need a restart.
enum AppLanguage {
  static var choice: String { UserDefaults.standard.string(forKey: "language") ?? "system" }
  static let arabic = wantsArabic(choice)
  static func wantsArabic(_ choice: String) -> Bool {
    guard choice == "system" else { return choice == "ar" }
    let defaults = UserDefaults.standard
    let languages =
      [Bundle.main.bundleIdentifier, UserDefaults.globalDomain].compactMap { $0 }
      .lazy.compactMap { defaults.persistentDomain(forName: $0)?["AppleLanguages"] as? [String] }
      .first ?? Locale.preferredLanguages
    return languages.first?.hasPrefix("ar") == true
  }
  // The language alone translates the menus. AppKit mirrors the window only with both
  // direction flags, including when the choice comes from System Settings.
  static func launchDefaults(_ choice: String, arabic: Bool) -> [String: Any] {
    var values: [String: Any] = [
      "AppleTextDirection": arabic, "NSForceRightToLeftWritingDirection": arabic,
    ]
    if choice != "system" { values["AppleLanguages"] = [arabic ? "ar" : "en"] }
    return values
  }
  static func applyAtLaunch() {
    // Volatile on purpose: never overwrites the language chosen in System Settings.
    let defaults = UserDefaults.standard
    let arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
    defaults.setVolatileDomain(
      arguments.merging(launchDefaults(choice, arabic: arabic)) { _, new in new },
      forName: UserDefaults.argumentDomain)
  }
  @MainActor static func restart(failed: @escaping @MainActor () -> Void) {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) {
      _, error in
      let launched = error == nil
      Task { @MainActor in
        guard launched else { return failed() }
        // An open question or sheet would keep this copy running beside the new one.
        for window in NSApp.windows {
          if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        NSApp.terminate(nil)
      }
    }
  }
}

@main enum Launcher {
  static func main() {
    if CommandLine.arguments.contains("--mcp") { MCPServer.runAndExit() }
    AppLanguage.applyAtLaunch()
    Miknasa.main()
  }
}

struct Miknasa: App {
  @State private var model = Model()
  var body: some Scene {
    Window(model.l("Miknasa", "مِكْنسَة"), id: "main") {
      Workspace(m: model).frame(minWidth: 860, minHeight: 620)
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in Runner.stopAll() }
        .onAppear {
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
          #if canImport(Sparkle)
            _ = UpdateService.shared
          #endif
          #if DEBUG
            if let path = ProcessInfo.processInfo.environment["MIKNASA_CAPTURE"] {
              Task { @MainActor in await capture(to: path) }
            }
          #endif
        }
    }
    .defaultSize(width: 1040, height: 740)
    .commands {
      CommandGroup(after: .newItem) {
        Button(model.l("Scan My Mac", "افحص جهازي")) { model.scanMac() }
          .keyboardShortcut("r").disabled(model.busy)
      }
      CommandGroup(replacing: .help) {
        Link(
          model.l("Miknasa on GitHub", "مِكْنسَة على GitHub"),
          destination: URL(string: "https://github.com/jabaliov/miknasa")!)
      }
    }
    Settings { Preferences(m: model) }
  }

  #if DEBUG
    // Samples need no system question, so their explanation is accepted at once.
    @MainActor private func proceed() {
      let first = model.introduction
      model.introduction = nil
      first?.proceed()
    }
    // Saves the window as an image, after a real scan of the sample files when asked.
    @MainActor func capture(to path: String) async {
      if ProcessInfo.processInfo.environment["MIKNASA_SMALL"] != nil {
        NSApp.windows.first { $0.isVisible }?.setContentSize(NSSize(width: 860, height: 620))
      }
      try? await Task.sleep(for: .seconds(2))
      if ProcessInfo.processInfo.environment["MIKNASA_SCAN"] != nil {
        model.scanMac()
        proceed()
        while model.busy { try? await Task.sleep(for: .milliseconds(200)) }
        try? await Task.sleep(for: .seconds(1))
      }
      // Other states to look at. "done" only draws the result; it moves nothing.
      switch ProcessInfo.processInfo.environment["MIKNASA_STATE"] {
      case "introduction", "asking":
        model.asked = []
        let folders =
          ["Downloads", "Documents"].map(Model.userFolder)
          + [Access.music(home: Model.home)]
        if ProcessInfo.processInfo.environment["MIKNASA_STATE"] == "asking" {
          model.run(on: .clean) {
            try await Task.sleep(for: .seconds(4))
          } done: { _ in
          }
          model.stage = .basics
          model.asking = folders[0]
        } else {
          model.introduce(folders, cleaning: true) {}
        }
        try? await Task.sleep(for: .seconds(1))
      case "blocked", "help", "allowed":
        model.blocked = [Model.userFolder("Downloads")]
        if ProcessInfo.processInfo.environment["MIKNASA_STATE"] != "blocked" {
          model.helping = true
        }
        if ProcessInfo.processInfo.environment["MIKNASA_STATE"] == "allowed" {
          try? await Task.sleep(for: .seconds(1))
          model.blocked = []
        }
      case "scanning":
        model.scanMac()
        try? await Task.sleep(for: .seconds(2))
      case "disk":
        model.measure(
          ProcessInfo.processInfo.environment["MIKNASA_FOLDER"].map {
            URL(fileURLWithPath: $0)
          } ?? Model.home)
        proceed()
      case "status": model.preview(.status)
      case "copies":
        model.folder = Model.home
        model.search(.dup)
        proceed()
      case "broken":
        model.folder = Model.home
        model.search(.broken)
        proceed()
      case "copiesMoved":
        // Searches the samples, previews a copy that stays, then moves the extra ones.
        guard Sandbox.folder != nil else { break }
        model.folder = Model.home
        model.search(.dup)
        proceed()
        while model.busy { try? await Task.sleep(for: .milliseconds(200)) }
        model.find.selectExtraCopies()
        for file in model.find.scan?.files ?? [] where !model.find.selection.contains(file.id) {
          setxattr(file.url.path, "com.apple.lastuseddate#PS", "now", 3, 0, 0)
        }
        model.prepare(model.find.selected, from: model.find) {
          model.submit($0.files, from: model.find)
        }
        try? await Task.sleep(for: .seconds(2))
      case "done":
        let files = model.clean.groups.filter(\.bucket.recommended).flatMap(\.files)
        model.clean.finished = .init(
          count: files.count, bytes: files.reduce(0) { $0 + $1.bytes }, failed: [], moved: files)
        try? await Task.sleep(for: .seconds(1))
      case "moved":
        // Really moves the recommended samples, into the sample Trash only.
        guard Sandbox.folder != nil else { break }
        model.prepare(
          model.clean.groups.filter(\.bucket.recommended).flatMap(\.files), from: model.clean
        ) {
          model.submit($0.files, from: model.clean)
        }
        try? await Task.sleep(for: .seconds(2))
        if ProcessInfo.processInfo.environment["MIKNASA_THEN"] == "left" {
          model.clean.finished = nil
        }
        if ProcessInfo.processInfo.environment["MIKNASA_THEN"] == "emptied" {
          let trash = TrashBin.folder
          for name in (try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? [] {
            try? FileManager.default.removeItem(at: trash.appendingPathComponent(name))
          }
          model.refresh()
        }
        try? await Task.sleep(for: .seconds(1))
      case "share":
        model.sharing = true
        try? await Task.sleep(for: .seconds(1))
      case "old":
        model.clean.scan?.date = Date() - 3 * 86_400
        try? await Task.sleep(for: .seconds(1))
      case "chosen": model.clean.selection = Set(model.clean.groups.last?.files.map(\.id) ?? [])
      default: break
      }
      if !["scanning", "asking"].contains(ProcessInfo.processInfo.environment["MIKNASA_STATE"]) {
        while model.busy { try? await Task.sleep(for: .milliseconds(200)) }
        try? await Task.sleep(for: .seconds(1))
      }
      // cacheDisplay leaves out system materials, so the window server takes the picture.
      // An app may always picture its own window.
      typealias Picture =
        @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
      if let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 800 }),
        let shown = Optional(window.attachedSheet ?? window),
        let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
        let image = unsafeBitCast(symbol, to: Picture.self)(
          .null, 1 << 3, UInt32(shown.windowNumber), 1 << 0 | 1 << 3)?.takeRetainedValue()
      {
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: path), options: .withoutOverwriting)
      }
      model.introduction = nil
      model.helping = false
      model.sharing = false
      try? await Task.sleep(for: .milliseconds(600))
      NSApp.terminate(nil)
    }
  #endif
}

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
  // macOS refuses to quit an app while a sheet is open. System Settings quits and reopens
  // Miknasa after a permission is turned on, often with the sheet that asked for it still open.
  @MainActor static func letSheetsQuit() {
    NotificationCenter.default.addObserver(
      forName: NSWindow.willBeginSheetNotification, object: nil, queue: .main
    ) { _ in
      // The sheet is attached just after this.
      Task { @MainActor in
        for window in NSApp.windows {
          window.attachedSheet?.preventsApplicationTerminationWhenModal = false
        }
      }
    }
  }
  static func main() {
    if CommandLine.arguments.contains("--mcp") { MCPServer.runAndExit() }
    AppLanguage.applyAtLaunch()
    letSheetsQuit()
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
          AppUpdates.shared.start { model.busy }
          #if DEBUG
            if let path = ProcessInfo.processInfo.environment["MIKNASA_CAPTURE"] {
              Task { @MainActor in await capture(to: path) }
            }
          #endif
        }
    }
    .defaultSize(width: 1040, height: 740)
    .commands { KeyMenus(m: model, now: MenuState(model)) }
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
      // Only for a picture. Real searches of the samples end too soon.
      case "searching":
        model.busy = true
        model.jobPage = .find
        model.taskTitle = model.l(Tool.dup.title.0, Tool.dup.title.1)
        model.step = model.l("Looking in ", "البحث في ") + model.folderName(model.folder)
        model.pace = Pace(
          phase: ProcessInfo.processInfo.environment["MIKNASA_PACE"] == nil ? .comparing : .looking,
          done: 831,
          total: ProcessInfo.processInfo.environment["MIKNASA_PACE"] == nil ? 2_140 : nil)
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
      case "app", "appConfirm", "appMoved", "appLooking":
        guard Sandbox.folder != nil else { break }
        while model.installed == nil { try? await Task.sleep(for: .milliseconds(100)) }
        let name = ProcessInfo.processInfo.environment["MIKNASA_APP"] ?? "Example Studio"
        guard
          let app = model.installed?.first(where: {
            $0.name == name || $0.url.path.hasSuffix("/" + name + ".app")
          })
        else { break }
        model.look(into: app)
        try? await Task.sleep(for: .seconds(1))
        if ProcessInfo.processInfo.environment["MIKNASA_STATE"] == "appLooking" { break }
        while model.busy { try? await Task.sleep(for: .milliseconds(200)) }
        try? await Task.sleep(for: .seconds(1))
        if ProcessInfo.processInfo.environment["MIKNASA_STATE"] == "appMoved" {
          // Really moves the sample app and what is surely its own, into the sample Trash only.
          let files = model.apps.scan?.files.filter { $0.group == AppPart.sure.rawValue } ?? []
          model.prepare(files, from: model.apps) { model.remove(app, $0.files) }
          try? await Task.sleep(for: .seconds(2))
          if ProcessInfo.processInfo.environment["MIKNASA_THEN"] == "finish" {
            model.finishing = model.unfinished.first?.app
            try? await Task.sleep(for: .seconds(1))
          }
          if ProcessInfo.processInfo.environment["MIKNASA_THEN"] == "list" { model.leaveApp() }
        }
      case "leftovers":
        // MIKNASA_APP opens one of them. MIKNASA_THEN=move moves what is ticked, among samples.
        guard Sandbox.folder != nil else { break }
        while model.installed == nil { try? await Task.sleep(for: .milliseconds(100)) }
        model.findLeftovers()
        while model.busy { try? await Task.sleep(for: .milliseconds(100)) }
        guard
          let left = model.leftovers?.first(where: {
            $0.app.name == ProcessInfo.processInfo.environment["MIKNASA_APP"]
          })
        else {
          try? await Task.sleep(for: .seconds(1))
          break
        }
        let ticked = left.files.filter { $0.group == AppPart.sure.rawValue }
        model.look(into: left)
        if ProcessInfo.processInfo.environment["MIKNASA_THEN"] == "ticked" {
          model.apps.selection = Set(ticked.map(\.id))
        }
        if let then = ProcessInfo.processInfo.environment["MIKNASA_THEN"] {
          let sure = left.files.filter { then == "all" || $0.group == AppPart.sure.rawValue }
          model.apps.selection = Set(sure.map(\.id))
          if !then.hasPrefix("tick") {
            model.prepare(model.apps.selected, from: model.apps) {
              model.remove(left.app, $0.files)
            }
            try? await Task.sleep(for: .seconds(1))
            while model.busy { try? await Task.sleep(for: .milliseconds(100)) }
          }
        }
        try? await Task.sleep(for: .seconds(1))
      case "appsEnd":
        while model.installed == nil { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .seconds(1))
        // The last rows of the longest list on the page.
        func lists(_ view: NSView) -> [NSTableView] {
          (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(lists)
        }
        for list in NSApp.windows.compactMap(\.contentView).flatMap(lists) {
          list.scrollRowToVisible(list.numberOfRows - 1)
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
      if !["scanning", "searching", "asking", "appLooking"].contains(
        ProcessInfo.processInfo.environment["MIKNASA_STATE"])
      {
        while model.busy { try? await Task.sleep(for: .milliseconds(200)) }
        try? await Task.sleep(for: .seconds(1))
      }
      if let keys = ProcessInfo.processInfo.environment["MIKNASA_KEYS"] {
        await Keys.press(keys) { model.busy }
      }
      Keys.picture(path)
      model.introduction = nil
      model.helping = false
      model.finishing = nil
      model.sharing = false
      // A sheet owned by a page would keep this copy open.
      for window in NSApp.windows {
        if let sheet = window.attachedSheet { window.endSheet(sheet) }
      }
      try? await Task.sleep(for: .milliseconds(600))
      NSApp.terminate(nil)
    }
  #endif
}

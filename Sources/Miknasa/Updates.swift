import Sparkle
import SwiftUI

// Updates of the app itself. Sparkle finds, verifies and installs them. The tools that do the
// searching are updated apart from this, in EngineUpdates.swift.
@MainActor final class AppUpdates: NSObject, SPUUpdaterDelegate {
  static let shared = AppUpdates()
  // True while files are being searched or moved. An update waits for it.
  var busy: () -> Bool = { false }
  private var controller: SPUStandardUpdaterController?
  var updater: SPUUpdater? { controller?.updater }

  // Copies built for testing have no feed address, so they never look for updates.
  static func configured(_ info: [String: Any]?) -> Bool {
    info?["SUFeedURL"] is String && info?["SUPublicEDKey"] is String
  }
  func start(busy: @escaping () -> Bool) {
    self.busy = busy
    guard controller == nil, Self.configured(Bundle.main.infoDictionary) else { return }
    controller = SPUStandardUpdaterController(
      startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
  }
  func check() {
    if let controller {
      controller.checkForUpdates(nil)
    } else {
      NSWorkspace.shared.open(Self.page)
    }
  }
  static let page = URL(string: "https://github.com/jabaliov/miknasa/releases/latest")!

  // Looks by itself only when nothing is running, so its window never covers a task.
  func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
    if updateCheck == .updatesInBackground && busy() { throw CancellationError() }
  }
  func updater(
    _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
    untilInvokingBlock installHandler: @escaping () -> Void
  ) -> Bool {
    guard busy() else { return false }
    Task { @MainActor in
      await self.whenIdle()
      installHandler()
    }
    return true
  }
  func whenIdle(every pause: Duration = .milliseconds(300)) async {
    while busy() { try? await Task.sleep(for: pause) }
  }
}

struct UpdateControls: View {
  let m: Model
  @State private var checks = false
  @State private var downloads = false
  var body: some View {
    if let updater = AppUpdates.shared.updater {
      Toggle(
        m.l("Tell me about new versions", "نبّهني بالإصدارات الجديدة"),
        isOn: Binding(
          get: { checks },
          set: {
            updater.automaticallyChecksForUpdates = $0
            read(updater)
          })
      ).onAppear { read(updater) }
      Toggle(
        m.l("Install them automatically", "ثبّتها تلقائيًا"),
        isOn: Binding(
          get: { downloads },
          set: {
            updater.automaticallyDownloadsUpdates = $0
            read(updater)
          })
      ).disabled(!checks)
      Button(m.l("Check Now", "تحقق الآن")) { AppUpdates.shared.check() }
    } else {
      Link(
        m.l("See the Latest Version on GitHub", "شاهد أحدث إصدار على GitHub"),
        destination: AppUpdates.page
      ).buttonStyle(Keyed(.link))
    }
  }
  private func read(_ updater: SPUUpdater) {
    checks = updater.automaticallyChecksForUpdates
    downloads = updater.automaticallyDownloadsUpdates
  }
}

import SwiftUI

#if canImport(Sparkle)
  import Sparkle

  @MainActor final class UpdateService {
    static let shared = UpdateService()
    let controller: SPUStandardUpdaterController?
    private init() {
      let bundle = Bundle.main
      guard let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String,
        URL(string: feed)?.scheme == "https",
        let key = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
        Data(base64Encoded: key)?.count == 32
      else {
        controller = nil
        return
      }
      controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }
  }
#endif

struct UpdateControls: View {
  let m: Model
  var body: some View {
    #if canImport(Sparkle)
      if let controller = UpdateService.shared.controller {
        let updater = controller.updater
        Toggle(
          m.l("Automatic checks", "التحقق تلقائيًا"),
          isOn: Binding(
            get: { updater.automaticallyChecksForUpdates },
            set: { updater.automaticallyChecksForUpdates = $0 }))
        Toggle(
          m.l("Download automatically", "التنزيل تلقائيًا"),
          isOn: Binding(
            get: { updater.automaticallyDownloadsUpdates },
            set: { updater.automaticallyDownloadsUpdates = $0 }))
        Button(m.l("Check Now", "تحقق الآن")) { controller.checkForUpdates(nil) }
      } else {
        inactive
      }
    #else
      inactive
    #endif
  }
  var inactive: some View {
    Link(
      m.l("See the Latest Version on GitHub", "شاهد أحدث إصدار على GitHub"),
      destination: URL(string: "https://github.com/jabaliov/miknasa/releases/latest")!)
  }
}

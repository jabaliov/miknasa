import Foundation

// A software project often needs the same file in two places, so an extra copy inside one is
// not waste. Installed Windows programs are the same. Searches for copies leave them out, unless the person chose the project itself.
struct Projects {
  private static let names: Set = [
    ".git", ".hg", ".svn", "package.json", "deno.json", "package.swift", "podfile", "cargo.toml",
    "go.mod", "pyproject.toml", "setup.py", "requirements.txt", "pipfile", "pom.xml",
    "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts",
    "androidmanifest.xml", "pubspec.yaml", "composer.json", "gemfile", "mix.exs",
    "cmakelists.txt", "makefile", "project.godot", "projectsettings",
    // Windows programs under CrossOver or Wine, and a Steam library.
    "drive_c", "steamapps",
  ]
  private static let endings: Set = ["xcodeproj", "xcworkspace", "sln", "csproj", "vcxproj"]
  // Some people keep a whole home folder in Git. That does not make everything in it a project.
  private static let shared = [
    "", "/Desktop", "/Documents", "/Downloads", "/Movies", "/Music", "/Pictures", "/Public",
  ]

  let scope: String
  private let ordinary: Set<String>
  private var known: [String: Bool] = [:]
  private(set) var found: Set<String> = []

  init(scope: URL, home: URL) {
    self.scope = scope.path
    ordinary = Set(Self.shared.map { home.path + $0 } + [scope.path])
  }

  // True when a folder between the chosen one and the file is a project.
  mutating func hold(_ file: URL) -> Bool {
    var folder = (file.path as NSString).deletingLastPathComponent
    var outermost: String?
    while folder.count > scope.count, folder.hasPrefix(scope) {
      if !ordinary.contains(folder), isProject(folder) { outermost = folder }
      folder = (folder as NSString).deletingLastPathComponent
    }
    guard let outermost else { return false }
    found.insert(outermost)
    return true
  }
  private mutating func isProject(_ folder: String) -> Bool {
    if let answer = known[folder] { return answer }
    let items = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    let answer = items.contains {
      let name = $0.lowercased()
      return Self.names.contains(name) || Self.endings.contains((name as NSString).pathExtension)
    }
    known[folder] = answer
    return answer
  }
}

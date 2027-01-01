import Foundation

// Makes Scripts/casks.json from Homebrew's public list of apps and the files each leaves behind:
//   curl -o cask.json https://formulae.brew.sh/api/cask.json
//   swift Scripts/Casks.swift cask.json Scripts/casks.json
// The list ships inside the app, so nobody outside learns which apps a person has.
let from = URL(fileURLWithPath: CommandLine.arguments[1])
let to = URL(fileURLWithPath: CommandLine.arguments[2])
let casks = try JSONSerialization.jsonObject(with: Data(contentsOf: from)) as! [[String: Any]]
func texts(_ value: Any?) -> [String] {
  (value as? [String]) ?? (value as? String).map { [$0] } ?? []
}

var found: [String: Set<String>] = [:]
for cask in casks {
  let artifacts = cask["artifacts"] as? [[String: Any]] ?? []
  var names: Set<String> = []
  var paths: Set<String> = []
  for artifact in artifacts {
    for item in artifact["app"] as? [Any] ?? [] {
      if let name = item as? String { names.insert((name as NSString).lastPathComponent) }
      if let target = (item as? [String: Any])?["target"] as? String {
        names.insert((target as NSString).lastPathComponent)
      }
    }
    for step in ["zap", "uninstall"] {
      for part in artifact[step] as? [[String: Any]] ?? [] {
        paths.formUnion(texts(part["trash"]) + texts(part["delete"]))
      }
    }
  }
  if names.isEmpty { names = Set(texts(cask["name"]).map { $0 + ".app" }) }
  let exact = paths.filter { path in
    let parts = path.split(separator: "/")
    // Only the home folder, never a whole area, and never little more than a wildcard.
    return path.hasPrefix("~/") && !path.contains("..") && !path.contains("/Users/")
      && parts.count >= (parts.count > 1 && parts[1] == "Library" ? 4 : 2)
      && parts.last!.filter { !"*?.[]".contains($0) }.count >= 4
  }
  for name in names where name.hasSuffix(".app") {
    found[name.lowercased(), default: []].formUnion(exact)
  }
}
// A folder that several apps list, such as one for a whole company, says nothing about one app.
var owners: [String: Int] = [:]
for paths in found.values { for path in paths { owners[path, default: 0] += 1 } }
// The same when another app keeps something inside it.
var holders: [String: Set<String>] = [:]
for (name, paths) in found {
  for path in paths {
    var parent = (path as NSString).deletingLastPathComponent
    while parent.count > 2 {
      holders[parent, default: []].insert(name)
      parent = (parent as NSString).deletingLastPathComponent
    }
  }
}
let result = found.reduce(into: [String: [String]]()) { result, app in
  result[app.key] = app.value.filter {
    owners[$0] == 1 && holders[$0, default: []].subtracting([app.key]).isEmpty
  }.sorted()
}.filter { !$0.value.isEmpty }
let data = try JSONSerialization.data(
  withJSONObject: result, options: [.sortedKeys, .withoutEscapingSlashes])
try data.write(to: to)
print(
  "\(result.count) apps, \(result.values.reduce(0) { $0 + $1.count }) places, \(data.count) bytes")

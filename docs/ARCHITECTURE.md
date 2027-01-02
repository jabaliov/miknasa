# Decisions and extension points

**Engines find. Miknasa decides what may be offered, shows it, and moves it to Trash.** Mole and Czkawka are proven and maintained, so Miknasa does not grow its own general scanner. A small built-in scan runs first and still works when Mole is missing or turned off.

    Built-in scan ──────────────────────────┐
    Mole clean --dry-run → its list file ───┤
    Mole uninstall --dry-run → MolePlan → confirmed by identifier or casks.json ─┐ (one chosen app)
    Czkawka -C → JSON ──────────────────────┴→ Suggestion → FilePolicy.review → Candidate snapshots
      → Buckets (nothing selected) → the user's choice → frozen plan → identity check → Trash → summary

    Window (Model) ─┐
    MCP (MCPServer) ┴→ the same Tool.review, FilePolicy and Installer

    GitHub release + digest ─┐
    Homebrew checksum (Mole) ┴→ Release → staging → hash → trial run → swap, previous copy kept

| File | Owns |
| --- | --- |
| Safety.swift | The only policy for what may be offered and moved |
| Access.swift | Folder access: asking, noticing a refusal, and helping to fix it |
| Findings.swift | Parsing structured engine output into suggestions |
| Engines.swift | Processes, discovery, installation, receipts, going back |
| EngineUpdates.swift | Versions, release verification, the lock between use and replacement |
| MCPServer.swift | Protocol, background scans and assistant tools |
| Tools.swift | Read-only arguments and reports |
| Buckets.swift | Plain-language categories, and which ones may be recommended |
| Damage.swift | Tries each file Czkawka calls broken with the Mac's own readers, and keeps only those that fail |
| Projects.swift | Recognizes software projects, whose copies are left out |
| Keep.swift | The last scan, the files moved to the Trash, the total cleaned, and bringing an older list up to date |
| Uninstall.swift | The list of apps, reading Mole's plan for one app, and sorting its files into sure, data and check |
| Leftovers.swift | What is on this Mac now (`Present`), and files whose app is gone, for any app |
| LeftoversView.swift | The page for them. Review, move and finish are the ones of AppsView.swift |
| Finder.swift | Asks Finder to move what macOS refuses, and remembers files still waiting for a permission |
| Pace.swift | Counts shown while a task runs, read from Czkawka's own progress through a hidden terminal |
| Share.swift | The total cleaned, and the share window with its QR code and message |
| Model.swift | State of both result lists and of the running job |
| Workspace.swift | Window, sidebar, navigation path and progress |
| Design.swift | Text sizes, category colors, buttons, tiles, the segmented bar, steps, empty pages and the explanation button |
| Explain.swift | Every explanation shown on request |
| CleanView.swift, FindView.swift, AppsView.swift, DiskView.swift | The four main pages and the Trash confirmation |
| Panels.swift, ReportPanel.swift, Advanced.swift | Settings, more tools, history and reports |

## Rules

- A suggestion is not permission. Engine output becomes a candidate only from a documented structured file, and only if the policy accepts its exact path. Screen text is never parsed for paths, with one exception below.
- Removing an app: Mole has no structured list of an app's files, so `MolePlan` reads the text of `uninstall --dry-run`. It knows each kind of line and stops at any other, so a change in Mole's wording turns the page off instead of guessing. A file is "sure" only when Mole lists it and the exact bundle identifier or the Homebrew list confirms it. Files that only share a name go to "Check first", and personal data is apart. Neither is ticked.
- Two copies of one app (the same identifier) stand together in the list. A copy is called extra only with evidence: the other is open or was opened later, and is not an older version. Otherwise only the facts are shown. While another copy exists only the app itself is offered, and Mole is not asked. Spotlight makes up a last-opened date for apps never opened, so it counts only with kMDItemUseCount.
- The app moves first. If it stays, all its files stay. A running app must be quit by the person. Apps with a system extension or their own uninstaller are sent to it.
- Files of removed apps: no list of companies. Names in a fixed set of folders are read for an identifier and compared with every app Spotlight and the Applications folders know. If Spotlight misses half of the apps in /Applications, nothing is listed. Confirmed takes a second proof: casks.json names the app and it is not here, or a start item points to a program that is gone. A name alone is "check". While a maker still has an app here, only a file casks.json ties to one missing app is offered. Helpers inside apps and updaters in Library protect their own files but do not count as an app. macOS, languages and shared building blocks are in `Identity.common`.
- `FilePolicy.allowsShared` is the only way to files for all users: whole items, straight inside seven folders of /Library, /Users/Shared, or app-less folders in Applications, and only when the app is gone. The search runs again right before the move, and `Leftovers.stop` stops a start item only if macOS loaded it from that same file.
- Apps that belong to the system account (App Store and installer packages) are moved by Finder after an Apple event (Finder.swift), because `NSWorkspace.recycle` never asks for the password. macOS asks once whether Miknasa may use Finder, and then may ask for a password. Miknasa never sees it. Finder's answer is not trusted: an item counts as moved only when it is no longer in its place. Assistants never get this step.
- Full Disk Access is recognised by opening places only it unlocks: the privacy database, and the Trash folder where macOS no longer keeps that file (macOS 27). A missing place is never read as a refusal.
- macOS locks `~/Library/Containers` folders even after their app is gone. What stays is saved in `Unfinished.json`, checked again by the policy, and offered with Full Disk Access as the way to finish.
- Scripts/casks.json is made by Scripts/Casks.swift from Homebrew's public data and ships in the app, so no one outside learns which apps a person has. Refresh it before a release.
- Cleanup accepts disposable areas inside the home folder. Documents, credentials, other users, system locations, links and hard links are refused and counted for the user.
- Folder searches stay inside the chosen folder and skip Library, hidden folders, app bundles and media libraries.
- Searches for copies also leave out software projects found below the chosen folder, known by markers such as .git or package.json, and Windows programs (drive_c, steamapps). The home folder and its standard folders never count as one.
- Duplicate and similar groups keep at least one copy. Exact duplicates are compared byte by byte with a kept copy before moving.
- An item counts as cleaned, at its full size, only when a moved item no longer exists on its disk. An item that left the Trash but still has its file number was put back. An unconnected disk is not counted yet. Each item is counted once, under a file lock.
- Progress shows only numbers that were counted. A total appears when it is known. Mole gives none while it looks for an app's files or measures a folder, so those show the time. Progress text is for display and never decides anything.
- Engines run with argument arrays. Cancelling stops the whole process tree.

- Recommended is limited to evident cache and log locations. Anything else goes under Up to you. The one-press buttons choose on the user's request and always open the confirmation.
- Empty Model.path before replacing the page under an open list. Otherwise macOS keeps showing the old list.

- Ask for folders before the work starts (`Model.ask`). macOS has no way to read the state of a folder without opening it, and the first try shows its question. Open only folders this copy has asked about before when nobody pressed a button.
- Without a Developer ID, macOS ties each answer to the exact build, so a new build is asked again.
- Never open `~/Library/Caches/com.apple.*` from the app itself. It makes macOS ask about music and other private data. Mole does measure them, so `Access.music` brings that one question forward to the start. Refusing it is harmless.

- Keyboard (Keys.swift): macOS lets Tab reach buttons only after a system setting, so every button and checkbox takes its style through `Keyed` or `KeyedToggle`. Use them for each new control. Rows are given to `rowKeys` (cards) or `listKeys` (lists), and the page's own actions to `answers`. Every command belongs in `KeyMenus` and in the ⌘/ sheet.
- SwiftUI updates a menu when it is opened, so its keys would follow an earlier page. `Keyboard.refreshMenus` runs whenever `MenuState` changes; add there whatever a new command depends on.
- A shortcut caught by hand is recognised by its letter, never by its place: the A key of one keyboard is the Q of another.
- ⌘⌫ only opens the confirmation. The ring shows once keys are used and goes away with a click.

## Extending

Add an engine by extending Engine, its pinned Release and the update source, then a parser in Findings.swift. Add a corruption case, a version test, a parser test and scope tests first. Check the trial run in Installer.tryOut covers the format you read. Avoid an engine for functionality already covered.

Language pairs are in model.l and page labels. Add a locale by extracting them into a catalog and updating the language picker and InfoPlist files. AppKit takes its direction at launch, so changing language restarts the app. Ports to other systems should share policy fixtures and replace UI, process and Trash code.

## Updates of the app

Updates.swift starts Sparkle only when Info.plist has a feed, and package.sh takes the feed out of test copies. The feed is appcast.xml in the latest GitHub release, signed by Scripts/appcast.sh. An update never starts looking, and never relaunches the app, while a scan or a move is running. The MCP server never starts the updater. SECURITY.md explains the keys and the library validation exception.

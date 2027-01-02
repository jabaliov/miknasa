# Changes

## 1.0.0

- Files of removed apps: a new page in Remove Apps that finds what stayed after an app was removed, for any app, and groups it by maker. Confirmed ones are apart from those where only the name says so. Nothing is ticked ahead, and your data is in a group of its own.
- Files for all users, such as those in the main Library folder, can go too. Finder moves them and macOS asks for your password. What starts by itself is stopped first.
- The whole app works without a mouse. Arrows move through the rows, Space ticks, Return opens, Tab reaches every button, and every command is in the menus with its keys. Press ⌘/ to see them all.
- Updates inside the app. Miknasa looks for a new version once a day, shows what is new, and downloads and installs it. Every update must carry the project's signature. You can turn this off in Settings. Versions up to 0.9.1 need one last manual update.

## 0.9.1

- Remove Apps now also lists Apple apps that you can do without, such as Xcode, GarageBand, Keynote, Numbers and Pages, and apps made for iPhone and iPad. Xcode comes with a warning about what depends on it.
- Apps that can't be removed from Miknasa are listed at the end with the reason, and searching finds them too.

## 0.9.0

- Remove Apps: choose an app and see everything it leaves on your Mac, in three groups. The app and its files go together, your data stays unless you tick it, and files that only look related are for you to check.
- Apps you have not opened for over a year are shown first if you want them.
- When an app is on your Mac twice, the list says where each copy is, which one you use and which is extra. Your data and settings stay with the other copy.
- When macOS guards an app, Miknasa asks Finder to move it and macOS asks for your password, instead of leaving the work to you. Files that stay locked are remembered, with one clear step to finish.
- Full Disk Access is recognised on macOS 27. Before, Miknasa said it was missing even when it was on.
- Fixed: an open sheet stopped Miknasa from quitting, so Quit & Reopen in System Settings did nothing.
- Searches show how many files were checked, and out of how many when that is known. Moving to the Trash shows the count too, and every wait shows its time.
- Apps that work deep inside macOS, such as VPNs, are sent to their own way of removal.

## 0.8.1

- Fixed: Broken files listed many files that open normally. Each one is now tried with the Mac's own tools, and only those that did not open are listed, with the reason.
- Searches for identical files and similar photos leave out software projects and Windows programs, because they may need the same file in two places. The list says how many were left out. To search one, choose its folder.
- Fixed: folder searches skipped ordinary folders named App, Bundle, Framework or Plugin.

## 0.8.0

- See how much you cleaned with Miknasa, and how many items went. Only what was deleted from the Trash for good is counted. A file you put back is not. The total shows after you empty the Trash and at the top of History.
- Share Miknasa with a QR code, a ready message or the Mac's own share menu. You choose whether the message says how much you cleaned.
- Fixed: opening or previewing one file after a search stopped all the chosen copies from moving.
- Fixed: changing the excluded folders cleared all your results. Now only the files in those folders leave the list.

## 0.7.0

- Your last clean up scan stays for a week, even after you quit, so you can clean part of it now and the rest later. After one day a card suggests a new scan. Canceling a new scan keeps the earlier results.
- A reminder shows what is still waiting in the Trash, on the first page and with the results. The finished page notices when you empty it.
- Settings and the other language are always at the bottom of the sidebar.
- A cache that changed since the scan no longer stops the whole clean up. The list is brought up to date before you confirm, and says how many items were left out.

## 0.6.0

First public release.

- Releases share one signing certificate, so macOS keeps your folder permissions after an update.

- Folder access is asked for at the start of a task, after a short explanation, and never in the middle of a scan.
- While macOS waits for an answer, the page says so and names the folder.
- A refused folder shows a notice on every affected page. Fix This asks again or opens the right page in System Settings, turns green by itself when the folder opens, and repeats the task.
- New Settings › Permissions page with the state of each folder and optional Full Disk Access.
- Quitting during a scan now stops the scanning tool too. It used to keep running.
- The question about Apple Music, caused by Mole measuring its cache, now comes at the start with a reason and can be refused safely.
- Storage Use and folder searches say when they download a tool, and a lost connection is explained.

## Before the public release

### 0.5.0

- New look in the current macOS style, with one set of text sizes, buttons, icons and category colors.
- Storage bar on the start page, a live scan count with time left, and a results bar that shows free space after cleaning as you choose.
- Storage Use is a map. Press a block or a row to look inside, and use the path above it to go back.
- Every page, category and tool has an ⓘ or ? button that explains it on request.
- Mac status shows processor, memory and battery health. History groups by day and charts what was cleaned.
- App caches show the app's own name and icon.

### 0.4.0

- New layout: Clean Up, Duplicates & Large Files, Storage Use, History and More Tools. Settings moved to the standard Settings window.
- One scan replaces Quick Scan and Deep Scan. It downloads Mole the first time if needed.
- Results are grouped in plain language as Recommended and Up to you, with one button for what is recommended.
- One button picks the extra copies of identical files. Quick Look shows a file before you choose.
- Storage Use opens folders level by level.
- Removed the Touch ID and shell completion guides. Old installers are now part of Clean Up.

### 0.3.0

- Deep Scan: Mole's cleanup list can be reviewed, selected and moved to Trash.
- Czkawka results open in the same review, in groups. One copy always stays.
- Engine updates: daily or on request, verified, tried first, with a way back to the previous version.
- MCP server for assistants. Moving to Trash needs permission in Settings.
- Exclusions now apply to every review list.

### 0.2.0

- Fixed the empty Trash confirmation and the Arabic toolbar. Changing language restarts the app.
- Partial moves continue and name what stayed. Changed files are named.
- Cancelling stops every process an engine started. Longer limit for full previews.
- Clear notice and an install button for an unsupported Homebrew version.

### 0.1.0

- Added English and Arabic SwiftUI navigation, native file review with Trash confirmation, Finder reveal, exclusions and activity history.
- Added pinned managed installation for Apple silicon and discovery of compatible Homebrew tools.
- Added read-only Mole and Czkawka reports, editable design assets and a bilingual static site.
- Public distribution, complete engine execution and live updates remain pending.

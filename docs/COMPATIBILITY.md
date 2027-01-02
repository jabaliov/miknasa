# Capability matrix

| Area | Current implementation | Boundary |
| --- | --- | --- |
| Scan, built-in part | No download needed. Caches tmp/temp/cache, Logs log/ips, Downloads dmg/pkg | 14 or 30 days by modification time. Up to roughly 10k items |
| Scan, Mole part | Mole `clean --dry-run`, read from `~/.config/mole/clean-list.txt` | Home folder only. Refused suggestions are counted, not listed. Folder sizes are Mole's estimates |
| Czkawka searches | dup, image, video, big, empty-folders, broken as JSON | One chosen folder in the home folder or on an external drive. Similar video needs FFmpeg |
| Review | Categories, search, sort, Quick Look, reveal, final list, revalidation, Trash | No permanent deletion, no emptying, no promise about bytes gained |
| Remove apps | Apps in both Applications folders. Mole `uninstall --dry-run <app>` text, read strictly, then confirmed by identifier or Homebrew's list | Home folder files only. Of the Apple apps, only those in `FilePolicy.optional` are offered. The rest are listed with the reason they stay. The data of iPhone and iPad apps is not found. Apps with their own uninstaller are sent to it. Moving apps owned by the system account goes through Finder and has not been tested |
| Files of removed apps | Spotlight, both Applications folders, names in a fixed set of Library folders, casks.json | Any app. Files for all users go through Finder. Install receipts and keychain items stay |
| Mole reports | analyze, status and history as JSON | Snapshots. No live polling |
| Mole previews | optimize, purge, slim | `--dry-run` text only, in English. Mole offers no structured list for these |
| Mole interactive | Terminal session started by the user after typing MOLE | Mole's own prompts and rules apply |
| Engine updates | Daily or on request. Same major version, at or above the tested one | Installs Miknasa's own copy only. Homebrew copies are never changed |
| Assistants | MCP over standard input and output. See [MCP.md](MCP.md) | Trash needs a setting and confirmation |
| Platform | macOS 14+ package, tested on arm64 macOS 27 | Windows, Linux and Intel not supported |

Tested versions are Mole 1.78.0 and Czkawka 12.0.2. Exclusions apply to every review list. They do not hide paths from Mole's own text reports. Duplicates, similar images, large files, empty folders, broken files, the full scan and analyze have been run end to end. Similar video has parser coverage only.

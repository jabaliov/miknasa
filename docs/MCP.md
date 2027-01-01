# Assistants (MCP)

Miknasa is also a local [Model Context Protocol](https://modelcontextprotocol.io) server. The app's own executable with `--mcp` speaks JSON-RPC over standard input and output. It opens no window or network port and stops when the assistant closes it.

## Connect

Open **Settings → Assistants** and copy one of:

- **Copy Claude Code Command** — run it once in a terminal.
- **Copy JSON Configuration** — for clients that use an `mcpServers` file, such as Claude Desktop.

The copied text contains the app's current location. Copy it again if you move the app.

    claude mcp add miknasa -- '/Applications/Miknasa.app/Contents/MacOS/Miknasa' --mcp

## Tools

| Tool | What it does | Changes anything |
| --- | --- | --- |
| `status` | Disk space, engines, permission state | No |
| `quick_scan` | The built-in part of a scan, without Mole | No |
| `deep_scan` | Mole's cleanup list, by section. Takes minutes | No |
| `find_files` | Czkawka search of one folder: duplicates, similar images or videos, large, empty folders, broken. Broken files are tried with macOS first, and `group` gives the reason: empty, webPage or unreadable | No |
| `analyze_folder` | Sizes of the items in a folder | No |
| `get_results` | Progress, then items with paging, group and text filters | No |
| `cancel_scan` | Stops a scan and its engine | No |
| `move_to_trash` | Previews, or moves exact items from a scan | With `confirm` and permission |
| `check_updates` | Looks for verified engine releases | No |
| `update_engine` | Previews, or installs Miknasa's own copy | With `confirm` |

## Limits

- Moving to Trash is off until the user turns on **Allow assistants to move files to Trash**. No tool can change that setting.
- Only items from a scan in the same session are accepted. One unknown path refuses the whole request.
- Every item passes the same policy as in the app and is checked again immediately before moving. One copy in each duplicate group always stays.
- There is no tool for permanent deletion, emptying Trash, uninstalling, maintenance or administrator access.
- Scans send file names and paths to the connected assistant, which may send them to its provider. Excluded folders are left out of scan results, not of `analyze_folder`.
- `confirm` is the assistant's statement that the user agreed. The setting above is the real control.

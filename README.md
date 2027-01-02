<div align="center">

<img src="Site/share.png" width="860" alt="Miknasa for Mac. See what takes up space. Choose what goes. The window shows scan results grouped by kind">

# Miknasa · مِكْنسَة

### Free up space on your Mac, and see everything before it goes.

One button finds the files you can clean. Each group is explained in plain words,<br>
and everything goes to the Trash, so you can change your mind.

[![Build](https://github.com/jabaliov/miknasa/actions/workflows/verify.yml/badge.svg)](https://github.com/jabaliov/miknasa/actions/workflows/verify.yml)
[![Release](https://img.shields.io/github/v/release/jabaliov/miknasa)](https://github.com/jabaliov/miknasa/releases/latest)
![macOS 14 or later, Apple silicon](https://img.shields.io/badge/macOS%2014%2B-Apple%20silicon-black?logo=apple)
[![MIT license](https://img.shields.io/badge/license-MIT-green)](LICENSE)

[**Download**](https://github.com/jabaliov/miknasa/releases/latest/download/Miknasa.zip) · [Install](#install) · [Features](#features) · [Compare](#what-it-replaces) · [Is it safe?](#is-it-safe) · [Claude and MCP](#ask-an-assistant) · [العربية](README.ar.md)

</div>

*Miknasa* (MIK-na-sa) is Arabic for *broom*. It is a free, open source Mac app in English and Arabic. The searching is done by two well-known open source tools, [**Mole**](https://github.com/tw93/Mole) and [**Czkawka**](https://github.com/qarmin/czkawka). Miknasa gives them a simple window, checks what they suggest, and lets you decide.

## Clean your Mac in three steps

1. Press **Scan My Mac**. It takes a few minutes, and you can keep working.
2. Press **Clean Recommended**, or open a group and choose for yourself. Nothing is selected until you do.
3. Confirm. The files move to the Trash, and the space comes back when you empty it.

<div align="center">
<img src="Site/en-results.png" width="760" alt="Scan results. Recommended holds app temporary files, browser temporary files, and logs. Up to you holds developer files and more">
</div>

## Features

| | |
|---|---|
| 🧹 **Clean up** | App and browser temporary files, logs, old installers, developer files, and leftovers of removed apps |
| 📦 **Remove apps** | An app together with its files. Your data stays unless you tick it |
| 🧩 **Files of removed apps** | What stayed on your Mac after any app was removed, grouped by maker |
| 👯 **Duplicates** | Exact copies and photos that look alike. One copy always stays |
| 🐘 **Large files** | The biggest files in any folder you choose |
| 🗺️ **Storage map** | See what fills a folder, and press a block to look inside |
| 💡 **Plain explanations** | Press ⓘ to learn what a group is and what happens if you remove it |
| 🔄 **Tools kept up to date** | New versions of Mole and Czkawka are checked and tried before they replace the old ones |
| 🤖 **Works with assistants** | Ask Claude, or another MCP app, to scan for you |
| 🕓 **Clean at your own pace** | Results stay for a week, and a reminder shows what still waits in the Trash |
| 🎉 **See how much you cleaned** | The total size of everything you deleted for good, and a QR code to share the app |
| 🌍 **English and Arabic** | Both complete, with a real right-to-left window |

### Recommended, or up to you

**Recommended** holds only temporary files and logs that apps make again. Everything else, such as developer files, old installers, and leftovers, is under **Up to you**, with a note about what removing it means.

### Remove an app, and what it leaves

Choose an app to see its files in three groups. **App and its files** go together, **Your data** stays unless you tick it, and **Check first** holds files that only look related. When macOS protects an app, macOS itself asks for your password. Some private folders stay locked until you turn on Full Disk Access, and Miknasa brings you back to finish.

<div align="center">
<img src="Site/en-app.png" width="760" alt="A sample app with its files in groups: the app and its files, your data, and files to check first">
</div>

### Find extra copies

Choose a folder and what to look for: identical files, similar photos, or large files. **Clean Extra Copies** picks the repeats for you and keeps one. Files inside software projects are left out, because a project may need both copies.

<div align="center">
<img src="Site/en-copies.png" width="760" alt="Three identical sample files in Downloads, with a button that cleans the two extra copies">
</div>

### See what fills a folder

<div align="center">
<img src="Site/en-storage.png" width="760" alt="A map of a sample home folder. Bigger blocks take more space">
</div>

### Permissions, explained

macOS asks before an app opens Downloads or Documents. Miknasa tells you why first, then asks at the start, never in the middle of a scan. If you refuse, the rest still works. **Fix This** shows how to allow it later.

<div align="center">
<img src="Site/en-access.png" width="380" alt="Before the first scan: your Mac will ask you first, with the reason for each folder">
<img src="Site/en-help.png" width="380" alt="After refusing: Downloads is not allowed, with a button to be asked again and the steps in System Settings">
</div>

### Keyboard only

Everything works without a mouse. Press **⌘/** in the app to see all the keys.

| Keys | What they do |
| --- | --- |
| ⌘1 to ⌘6 | Go to a page |
| ↑ ↓ | Move through the rows |
| Space | Tick or untick |
| Return | Open the row, or preview a file |
| Tab | Go to the next button |
| ⌘⌫ | Move to Trash. It asks first |
| ⌘[ | Back |
| ⌘F | Find |
| ⌘R | Scan my Mac |

## Install

You need a Mac with **Apple silicon** (M1 or later) and **macOS 14 or later**.

### Quick way

Paste this into Terminal. It downloads the latest release, checks it, and puts it in Applications.

```bash
curl -fsSL https://raw.githubusercontent.com/jabaliov/miknasa/main/Scripts/install.sh | bash
```

You can [read the script](Scripts/install.sh) first. It's short. Run the same line again to update.

### By hand

1. [Download Miknasa.zip](https://github.com/jabaliov/miknasa/releases/latest/download/Miknasa.zip) and open it.
2. Move **Miknasa** to your **Applications** folder and open it.
3. macOS says it can't check the app, because it isn't notarized by Apple. Click **Done**.
4. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**.

Notarization needs a paid Apple developer account, which this project doesn't have yet. You can [check that the download is genuine](SECURITY.md#check-a-download).

### The first scan

Miknasa downloads Mole the first time you scan, and Czkawka (27 MB) the first time you search for duplicates. You don't need Homebrew. If you already have a compatible Homebrew copy, Miknasa uses it and never changes it.

### Uninstall

In **Settings > Scanning Tools**, remove the two tools. Then move Miknasa to the Trash.

## What it replaces

Miknasa covers the cleaning part of several paid apps. It does not try to do everything they do.

| If you use | For | Miknasa does this | Miknasa doesn't do this |
|---|---|---|---|
| [CleanMyMac](https://macpaw.com/cleanmymac) | Clearing junk | Temporary files, logs, old installers, leftovers, removing apps | Malware removal and app updates |
| [Gemini 2](https://macpaw.com/gemini) | Duplicates | Exact copies and similar photos | Watching for new duplicates all the time |
| [DaisyDisk](https://daisydiskapp.com) | Disk maps | A map of any folder | Deleting from the map |
| Mole in Terminal | Cleaning with commands | The same search, in a window, with Trash | Mole's own commands still run in Terminal |

Mole's authors also make their own [Mac app](https://mole.fit). These names belong to their owners, and Miknasa is not connected to any of them.

## Is it safe?

No cleaner can promise that nothing will ever go wrong, so Miknasa is careful at every step:

- **Nothing is selected for you.** You press, you see the list, and you confirm.
- **Trash only.** Miknasa never deletes files for good, never empties the Trash, and never asks for your password. For some apps, macOS itself may ask for it before they move.
- **The tools only suggest.** When you clean up, Miknasa refuses documents, passwords, links, and system files even if a tool lists them. Your own files appear only when you search a folder for copies or large files.
- **Everything is checked again** right before it moves. Caches are listed as they are when you confirm. Any other file that changed since the scan stays.
- **Your own rules.** Add folders that Miknasa should never touch in Settings.

Keep a backup, as you should anyway. **More Tools** can also open Mole in Terminal for advanced tasks. There, Mole's own rules apply and it can delete for good, so the app makes you type a word first.

**Privacy:** no account, no ads, no tracking. [Read what stays on your Mac](PRIVACY.md).

## Ask an assistant

Miknasa has a built-in [MCP](https://modelcontextprotocol.io) server. In **Settings > Assistants**, copy the command for your assistant. For Claude Code:

```bash
claude mcp add miknasa -- '/Applications/Miknasa.app/Contents/MacOS/Miknasa' --mcp
```

Then ask in your own words:

> What is taking up space on my Mac? Show me what is safe to clean.

> Find duplicate files in Downloads.

An assistant can only look. Moving files to the Trash is off until you allow it in Settings. [See every tool and its limits](docs/MCP.md).

> [!NOTE]
> An assistant sends the file names it reads to its own service. Connect one only if you're comfortable with that.

## Good to know

- Tested on one Mac with macOS 27. It is built for macOS 14 and later, and reports from other versions are [very welcome](https://github.com/jabaliov/miknasa/issues/new/choose).
- Intel Macs are not supported.
- Sizes are estimates.
- Finding similar videos needs FFmpeg.
- Some previews from Mole are shown as it writes them, in English.
- From 1.0.0, the app tells you about new versions and installs them. Older versions need one last manual update.

## Built with

| | |
|---|---|
| [Mole](https://github.com/tw93/Mole) by tw93 | Finds temporary files and leftovers, and measures folders. GPL-3.0 |
| [Czkawka](https://github.com/qarmin/czkawka) by Rafał Mikrut | Finds duplicates, similar photos, and large files. MIT |
| [Sparkle](https://sparkle-project.org) | Installs updates of the app, and comes inside it. MIT |
| Swift and SwiftUI | The app itself |

Thank you to all of them. Miknasa downloads Mole and Czkawka from their official pages and doesn't include or change their code. [More about licenses](THIRD_PARTY.md).

## Build it yourself

You need Xcode 26 or later.

```bash
git clone https://github.com/jabaliov/miknasa.git
cd miknasa
swift test
bash Scripts/package.sh
open .build/release-Miknasa/Miknasa.app
```

`bash Scripts/qa.sh` opens a copy that sees only made-up files, so you can try everything safely. Ideas, translations, and fixes are welcome: start with [CONTRIBUTING.md](CONTRIBUTING.md) and [how it works](docs/ARCHITECTURE.md).

## License

[MIT](LICENSE). Made by [Mohammed Jabali · @jabaliov](https://github.com/jabaliov).

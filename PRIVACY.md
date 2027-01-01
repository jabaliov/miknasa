# Privacy

Miknasa has no account, no ads, no analytics, and no server.

**On your Mac only**

- Scan results stay in memory and are gone when you quit.
- Your settings, the folders you excluded, and a summary of your last 30 activities are saved in the app's settings file. You can clear the summaries in **History**.
- Mole and Czkawka are kept in `~/Library/Application Support/Miknasa`. Mole also writes its own list of results in `~/.config/mole`.

**The connections the app makes**

- **GitHub**, to download Mole and Czkawka and to look for new versions of them once a day.
- **formulae.brew.sh**, to confirm the checksum of a new Mole version.

They see your IP address, as with any website. Nothing about you or your files is sent. You can turn off automatic installation in **Settings > Scanning Tools**. Mole and Czkawka are separate projects with their own behavior.

**If you connect an assistant**

An assistant such as Claude receives the file names and paths of the scans it asks for, and sends them to its own service. Nothing is shared until you connect one.

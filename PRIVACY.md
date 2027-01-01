# Privacy

Miknasa has no account, no ads, no analytics, and no server.

**On your Mac only**

- The last clean up scan is kept in `~/Library/Application Support/Miknasa`, so you can return to it. It holds file names and paths, only your account can read it, and it is deleted after a week, the next time you open Miknasa. Other searches stay in memory and are gone when you quit.
- A list of what Miknasa moved to the Trash is kept in the same folder until those files leave the Trash. It is used to remind you to empty it, and to count what was deleted.
- The total you cleaned is kept there too, as two numbers: the size and the number of items. It has no file names. You can erase it with **History > Clear History and Total**.
- The share window makes its QR code and message on your Mac. Nothing is sent until you choose where to send it, and the message has no file names.
- Your settings, the folders you excluded, and a summary of your last 30 activities are saved in the app's settings file. You can clear the summaries in **History**.
- Mole and Czkawka are kept in `~/Library/Application Support/Miknasa`. Mole also writes its own list of results in `~/.config/mole`.

**The connections the app makes**

- **GitHub**, to download Mole and Czkawka and to look for new versions of them once a day.
- **formulae.brew.sh**, to confirm the checksum of a new Mole version.

They see your IP address, as with any website. Nothing about you or your files is sent. You can turn off automatic installation in **Settings > Scanning Tools**. Mole and Czkawka are separate projects with their own behavior.

**If you connect an assistant**

An assistant such as Claude receives the file names and paths of the scans it asks for, and sends them to its own service. Nothing is shared until you connect one.

# Security

## Report a problem

Please use [private vulnerability reporting](https://github.com/jabaliov/miknasa/security/advisories/new), not a public issue. Only the latest version gets fixes. Leave out real paths, logs, and passwords.

## Check a download

```bash
shasum -a 256 Miknasa.zip     # compare with Miknasa.zip.sha256 on the release page
codesign -d -r- /Applications/Miknasa.app
```

The second command should print this certificate fingerprint:

```
certificate leaf = H"47eb20240b799cb05483f1e277797fb619b94cbc"
```

The app is signed with the project's own certificate and isn't notarized by Apple. It isn't in Apple's sandbox, because a sandboxed app can't look through caches.

## Updates of the app

[Sparkle](https://sparkle-project.org) 2.11.2 installs updates. It is fetched by checksum when the app is built. Both the feed and the download must be signed with the project's Ed25519 key, and the download is checked before it is opened. The feed must also name this app. The private key is not in this repository.

Because the certificate is the project's own and not from Apple, macOS would refuse to load Sparkle inside the app. The app therefore turns off library validation. The cost: a program that already runs as you, and that macOS allows to change apps, could replace Sparkle inside Miknasa and use the folder access you gave Miknasa. A Developer ID certificate would remove this exception.

## How the app limits itself

The built-in scan considers only old regular files in narrow roots. Engine suggestions are untrusted: each path must be in its real form, owned by the user, inside an allowed area and outside exclusions. Links, hard links and changed identities are rejected. Folder contents are not hashed, so a change deep inside a reviewed folder may not be noticed. Plans are rechecked before each Trash request. A race between path checks and platform calls remains possible. Never use this build on untrusted writable trees. Folder access is requested by macOS as needed. No operation should require entering a password in Miknasa.

The tested engine releases are pinned by SHA-256. A newer release is accepted only within the same major version. Its binary must match the digest GitHub publishes. Mole's scripts have no such digest, so the checksum in Homebrew's formula must exist for the same version and address. Addresses are built in the app, never taken from a response. This trusts the upstream maintainers, GitHub and Homebrew: it detects altered downloads, not a malicious official release. Turn off automatic installation in Settings → Scanning Tools to decide each time.

The MCP server uses standard input and output only. File names it returns are untrusted text and could try to instruct an assistant. Moving to Trash therefore needs a setting no tool can change. Any program running as the user could start the server or edit the app's preferences. See [docs/MCP.md](docs/MCP.md).

A local receipt detects accidental managed-file drift, not a malicious local user able to replace the receipt. Homebrew is a separate trust boundary. External tools can maintain their own caches and have their own network and process behavior. Treat all engine output as sensitive.

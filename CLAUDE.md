# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

PlugDrop: a native macOS app that downloads WordPress plugins and themes over SSH, meant for the Mac App Store. It replaces the Python/Bash tool in https://github.com/edfrutos/wp-downloader. Source strings, comments and docs are in Spanish; the UI is translated into English. `README.md` tracks what is done and what is next.

## Commands

App, from the repo root (the ad hoc signature keeps the sandbox entitlements without a team):

```bash
xcodebuild -project PlugDrop.xcodeproj -scheme PlugDrop -destination 'generic/platform=macOS' -derivedDataPath build CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual build
```

Core package, from `DownloaderKit/`:

```bash
swift build
Scripts/test.sh                      # all tests, against a temporary sshd on 127.0.0.1
Scripts/test.sh --filter cancelar    # a single test
swift test                           # only the tests that need no server
swift run sshprobe                   # try a real server; prints usage without arguments
```

## Decisions

- **macOS 14 minimum, built with Xcode 27** (which supports macOS 12 and later).
- **Bundle ID**: `com.edefrutos.plugdrop`.
- **Free, public, MIT.**
- **Name**: PlugDrop. Avoid "WordPress" in the app name (trademark). The name still has to be reserved in App Store Connect.
- **Rewrite instead of wrapping the old tool**: the App Sandbox rules out system Python, `/usr/bin/ssh` and reading `~/.ssh`. The user must pick the key file and destination folder, and the app keeps access with security-scoped bookmarks.
- **Apple's `swift-nio-ssh` directly**: Citadel was rejected because it depends on a personal fork of that library. The cost is no RSA support, for user keys or host keys.

- **App Store listing** in Spanish (primary) and English, in `AppStore/`; `guia.md` has the submission steps. Update `PRIVACIDAD.md` and `PRIVACY.md` together whenever the app stores or sends something new.

## Architecture

The app (`PlugDrop/`) is SwiftUI over one `@Observable` `AppModel`, which owns the sites, the current connection and the download queue. The Xcode target uses a synchronized folder: files added under `PlugDrop/` join the target without editing `project.pbxproj`. CI builds the app and runs all the core tests with Xcode 27 on every push to `main`.

- `FileAccess` holds everything about sandbox permissions. The private key is never copied: only a security-scoped bookmark is stored, and the key is read on each connection.
- `HostQuestion` suspends the connection until the user answers the alert. Every path that abandons a connection must call `answerHostQuestion(false)`, or the continuation leaks.
- Passphrases: the public half of an encrypted key is readable, so its fingerprint identifies the key in the keychain and in the in-memory cache. "Remember" is offered only when the site knows that fingerprint, because deleting the last site using it is what removes the keychain entry. `PassphraseQuestion` follows the same rule as `HostQuestion`: abandon it with `cancelPassphrase()`.
- `{es,en}.lproj/Credits.rtf` hold the third-party licences shown in the About panel. Regenerate it with `python3 Scripts/credits.py` when dependencies change.
- Every UI string goes in `PlugDrop/Localizable.xcstrings` (Spanish keys, `es` and `en` values). SwiftUI literals localize themselves; a literal typed as `String` needs `String(localized:)`. `DownloaderKit` messages go through `localized(_:_:)`, which reads the app's catalog, so add those keys by hand with `extractionState` `manual`. Only `%@` works there, in the same order in both languages.
- The icon must fill the standard macOS shape (824×824 in 1024, see `Design/icono-1024.png`); otherwise macOS 26 and later draw it inside a grey plate.

Core package (`DownloaderKit/`):

- `SSHTransport`: generic SSH (keys, host identity, connection, commands). Knows nothing about WordPress.
- `CBcrypt`: Blowfish and bcrypt from OpenSSH, only to decrypt passphrase-protected keys. Only `SSHKeyFile` uses it.
- `WordPressAssets`: builds the remote commands to list and download assets on top of `SSHTransport`.
- `sshprobe`: terminal tool for checking a real server without the app.

Behaviour to preserve:

- `SSHConnection.run` succeeds only on exit status 0, so a dropped connection never looks like a complete download. Downloads go to a `.part` file that is renamed on success.
- An SSH channel close completes only when the server confirms it, which `sshd` delays while the command is alive. `CommandHandler.close` therefore doesn't wait; otherwise cancelling would hang.
- Host keys are verified before any credential is sent. `KnownHosts` reports changed keys separately from unknown ones; never auto-accept a changed key.
- Output is consumed with backpressure; don't buffer whole archives in memory.
- Everything interpolated into a remote command must go through `shellQuoted`.
- If the server has no `zip`, downloads fall back to `.tar.gz`, so check the extension of the returned URL.

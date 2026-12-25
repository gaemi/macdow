<p align="center"><img src="Resources/icon/preview/icon-128.png" width="96" alt="macdow icon"></p>

# macdow

Window switching for macOS that works the way Alt+Tab does on Windows.

**English** · [한국어](README.ko.md) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md)

![The macdow switcher listing four windows](docs/switcher.png)

On a Mac, `⌘ + Tab` switches between apps. If an app has three windows open, you get to the app first and then look for the window. macdow replaces that with a list of **windows**: hold `⌘`, press `Tab`, and every open window is there with a preview, most recently used first. Let go of `⌘` and you are in the window you picked.

- One entry per window, not per app
- Most recently used first, so a quick `⌘ + Tab` goes back to the window you just left
- A preview of each window, with its app icon and title above it
- Native Swift and AppKit, no dependencies, about 15 MB of memory and no CPU use while idle
- In English, Korean, Japanese, Chinese, German, French and Spanish, following the system language

macOS 14 or later, Apple Silicon only. So far it has been run on macOS 27.2 on one machine; see [what has and has not been checked](#what-has-and-has-not-been-checked).

## Keys

| Key | What it does |
| --- | --- |
| `⌘ + Tab` | Open the switcher on the previous window. Keep `⌘` held and press `Tab` again to move on |
| `⌘ + ⇧ + Tab` | Move backwards |
| `` ⌘ + ` `` | The same, limited to the windows of the app in front |
| Release `⌘` | Switch to the selected window |
| `← → ↑ ↓` | Move the selection |
| `Return` / `Space` | Switch to the selected window |
| `Esc` | Cancel |
| `W` / `M` / `F` | Close / minimize / toggle full screen for the selected window |
| `H` / `Q` | Hide / quit the selected window's app |
| Pointer | Hover selects, click switches |

A quick tap of `⌘ + Tab` switches straight to the previous window without showing anything.

The hold key can be changed to `⌥` or `⌃` in the settings.

## Install

### Download

1. Download `macdow-<version>.zip` from the [latest release](https://github.com/gaemi/macdow/releases/latest) and unzip it.
2. Move `macdow.app` to the Applications folder.
3. Open it. The download is not notarized by Apple (the project has no paid developer account), so macOS refuses the first time. Then either:
   - open System Settings › Privacy & Security, scroll to the message about macdow and choose **Open Anyway**, or
   - run `xattr -dr com.apple.quarantine /Applications/macdow.app` in Terminal and open it again.
4. Grant the [permissions](#permissions) it asks for.

To check the download first: `shasum -a 256 -c macdow-<version>.zip.sha256`, with both files in the same folder.

**Updating a download.** macOS ties the permissions to the app's code signature, and a download is signed without a developer identity, so each version counts as a different app. After replacing the app, reset the permissions and grant them again:

```sh
tccutil reset Accessibility io.github.gaemi.macdow
tccutil reset ScreenCapture io.github.gaemi.macdow
```

A copy you build yourself does not have this problem.

### Building from source

Building takes about a minute and needs only the Command Line Tools (`xcode-select --install`), not Xcode.

```sh
git clone https://github.com/gaemi/macdow.git && cd macdow
scripts/setup-signing.sh         # once: creates a signing identity for this Mac (see below)
scripts/build-app.sh --install   # builds build/macdow.app and copies it to /Applications
open /Applications/macdow.app
```

### Permissions

macdow asks for two permissions the first time it runs.

| Permission | Needed | Used for |
| --- | --- | --- |
| Accessibility | Yes | Reading other apps' window lists, bringing the chosen window forward, closing and minimizing |
| Screen Recording | No | Window previews. Without it each entry shows the app icon |

After Screen Recording is granted, macOS asks once more, when the first preview is made, whether macdow may access the screen directly instead of through the system's window picker. Choose Allow.

While macdow uses `⌘ + Tab` it turns the system's own `⌘ + Tab` off, and turns it back on when it quits.

If another window switcher is running on the same shortcut, both react to it. Quit the other one.

### Keeping the permissions across rebuilds

macOS ties these permissions to the app's code signature. An ad-hoc signature is different for every build, so without a stable identity the permissions have to be granted again after each rebuild.

`scripts/setup-signing.sh` creates a self-signed certificate in a keychain of its own under `~/Library/Application Support/macdow-dev/`. It does not touch the login keychain, the keychain search list or any trust setting. From then on `scripts/build-app.sh` signs with it automatically, and falls back to an ad-hoc signature when it is missing.

The certificate means something on your Mac only. `MACDOW_SIGN_IDENTITY` chooses another identity for one build: a Developer ID for a build meant for other people, or `-` for the ad-hoc signature the downloads have.

```sh
MACDOW_SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
scripts/setup-signing.sh --remove    # deletes the local identity
```

## Settings

Menu bar icon › Settings…. If the icon is hidden, opening macdow again shows the settings.

| Setting | Choices | Default |
| --- | --- | --- |
| Hold key | `⌘` `⌥` `⌃` | `⌘` |
| Switch within the app (`` hold + ` ``) | on / off | on |
| Size | Small / Medium / Large | Small |
| Theme | System / Light / Dark | System |
| Show on | Active screen / Screen with the pointer / Screen with the menu bar | Active screen |
| Display delay | 0 to 1000 ms | 100 ms |
| Select the window under the pointer | on / off | on |
| Minimized windows, windows of hidden apps, full-screen windows | Show / Show at the end / Hide | Show |
| Apps without windows | Show / Show at the end / Hide | Show at the end |
| Show icon in the menu bar | on / off | on |
| Start at login | on / off | off |

## Languages

The interface is in English, Korean (한국어), Japanese (日本語), Simplified Chinese (简体中文), Traditional Chinese (繁體中文), German (Deutsch), French (Français) and Spanish (Español). macdow follows the system language and falls back to English; a different language for macdow alone can be chosen in System Settings › General › Language & Region › Applications.

English is the source text, and Korean is the language macdow is used in every day by its author. The other translations were made without a native speaker reviewing them, so corrections are welcome, as are new languages: see [CONTRIBUTING.md](CONTRIBUTING.md#translations).

## Design

The layout follows the Windows switcher: icon and title above, preview below, a ring around the selected entry. The look follows Apple's current design guidance for macOS.

- **One sheet of glass.** The panel is a single system glass surface (`NSGlassEffectView` on macOS 26 and later, the earlier blur material before that). Tiles and the selection are ordinary content on top of it, never glass on glass.
- **Concentric corners.** Each rounded shape's radius is the radius of the shape around it minus the gap between them: panel 30, tile 16, preview 8.
- **Colour for the selection only**, in the user's accent colour. Text uses the system label colours and the system's body, title 3 and title 2 sizes.
- **Sized to the display.** A preview is 11.5 % (Small), 15.5 % (Medium) or 21 % (Large) of the display's shorter side, and the panel sits in the middle of the area the menu bar and the Dock leave free.
- **Accessibility settings.** With Reduce Transparency the panel is opaque; with Increase Contrast outlines are thicker and darker. Nothing is animated.

## Which windows are listed

The rule is modelled on Alt+Tab in Windows: an app's own top-level windows are listed, tool windows are not. On macOS that comes down to three checks ([`WindowRules.swift`](Sources/MacdowCore/WindowRules.swift)):

1. It is a window to the accessibility API, and at least as large as a title bar with its three buttons.
2. It sits at the ordinary window level. Above that level only something that fills a whole display is listed, as a game or a slideshow does.
3. It is a standard window or a dialog. Floating panels are left out. A window that does not say what kind it is has to have window buttons.

An app with no window is listed at the end. Choosing it brings the app forward and, where the app allows it, opens a window, as clicking its Dock icon would.

Tabs of one window are one entry.

## How it works

**Swift and AppKit, with no dependencies.** A window switcher spends its time talking to other apps' windows through Accessibility, the WindowServer and Carbon hot keys. Those are native APIs, so anything else would wrap the same calls in a larger runtime. SwiftUI is not used either: a panel that takes keys without activating its app and layer-backed tiles are AppKit features.

Measured on the 1.0.0 release build (M1 Pro, macOS 27.2):

| | |
| --- | --- |
| Executable | 704 KB |
| Memory footprint after launch | 15 MB |
| CPU while idle | 0.0 % |
| Wake-ups per second while idle | 0 |

Memory grows with use as previews are cached, one tile-sized image per window: a build shortly before 1.0.0 stood at 21 MB after the switcher had been used 13 times.

What keeps it light:

- **No polling.** The window list is kept current by accessibility notifications. Timers run only while the switcher is open.
- **Previews are kept at tile size.** Windows are captured at one pixel per point and scaled down; the capture is then released.
- **Background processes without windows are not re-read**, so an unresponsive one cannot cost a timeout each time.

What keeps it dependable:

- **`⌘ + Tab` is always handed back.** Turning the system shortcut off outlives the process that did it. macdow turns it back on when it quits, on termination signals and on crash signals, and leaves a mark on disk so that the next launch repairs it if all of those were missed.
- **Focus is checked.** Bringing a specific window forward relies on private calls that could stop working in a later macOS without reporting an error. 0.3 seconds after a switch macdow checks that the window really has focus, and if not asks again through the public API.
- **Private calls are looked up at run time.** If one disappears, the feature behind it is lost and the app still starts.
- **A stuck app is isolated.** Each app is read on its own queue with a one-second limit.
- **The release of `⌘` cannot be missed.** While the switcher is open the real state of the key is checked directly as well.
- **A second launch defers only to an instance that answers**, so a relaunch that overlaps the previous instance quitting does not leave none running.
- **Window titles stay out of the log.** They are written only in a run started with `--verbose`. macdow has no networking code.

macdow uses private macOS APIs for the things the public ones cannot do: taking over `⌘ + Tab`, focusing one particular window, capturing windows on other Spaces, and finding windows on Spaces that are not showing. It therefore cannot be distributed through the Mac App Store, and a future macOS may break parts of it.

## Development

```sh
scripts/test.sh                                # unit tests
swift build --build-system native              # debug build
.build/debug/macdow --hold option --verbose    # run on ⌥ + Tab, next to an installed copy
.build/debug/macdow --dump                     # print the tracked windows and quit
.build/debug/macdow --demo 5                   # show the switcher for 5 seconds without keys, then quit
.build/debug/macdow --demo 5 --only TextEdit   # the same, listing one app's windows
.build/debug/macdow --switch-to TextEdit       # switch to that app's first entry and quit
.build/debug/macdow --show settings            # open the settings (or: permissions) right away
kill -USR1 <pid>                               # with --verbose: print the tracked windows
swift scripts/make-icon.swift                  # regenerate Resources/AppIcon.icns
```

App names are the localized ones the system shows. An executable started from a terminal runs with that terminal's permissions, and the bare executable has no translations to read, so it is always in English; run `build/macdow.app/Contents/MacOS/macdow -AppleLanguages '(ja)'` to see another language. `--build-system native` is there because SwiftPM's default build system does not start with only the Command Line Tools installed.

Environment variables for paths that are otherwise rarely taken:

| Variable | Effect |
| --- | --- |
| `MACDOW_FOCUS=public` | Skips the private focus calls and uses the public API only |
| `MACDOW_FOCUS=unconfirmed` | Behaves as if the private calls had stopped working, to exercise the check and retry |
| `MACDOW_DISPLAY=reduceTransparency,increaseContrast` | Shows the switcher as it looks with those accessibility settings on |

```
Sources/MacdowCore/        logic that needs no system API (unit tested)
  Settings.swift           the options
  Ordering.swift           filtering, ordering, initial selection
  GridLayout.swift         sizes, tile layout, arrow-key movement
  WindowRules.swift        which windows are listed
Sources/macdow/
  Private.swift            private API wrappers
  Localization.swift       interface text lookup
  WindowTracker.swift      apps, windows and the order they were used in
  WindowActions.swift      focus, close, minimize, full screen, hide, quit
  Hotkeys.swift            global shortcuts, modifier and Esc event taps
  SwitcherController.swift one switching session, from press to release
  SwitcherPanel.swift      the panel, scrolling, pointer
  TileView.swift           one entry
  Thumbnails.swift         window capture and cache
  …                        settings, permissions, menu bar item, login item
Resources/
  Info.plist               bundle settings, including the version
  <language>.lproj/        interface text, one table per language
scripts/                   build, test, signing, release
.github/workflows/         CI on every push, release on a version tag
```

How to contribute, add a translation or cut a release is in [CONTRIBUTING.md](CONTRIBUTING.md). Changes are listed in [CHANGELOG.md](CHANGELOG.md), and security reports are covered in [SECURITY.md](SECURITY.md).

## What has and has not been checked

Checked on macOS 27.2 on one Mac (M1 Pro) with its built-in display, mostly with synthetic key presses. On a single external display (1920 × 1080) only the look of the switcher and of the settings window was checked.

- 28 unit tests (settings, ordering, layout, window rules, and that every translation has every text).
- The installed app running on its own permissions takes over `⌘ + Tab` and shows previews, and keeps its permissions across rebuilds signed with the local identity.
- Switching to another window of the same app and to another app, on each focus path (private calls, public API only, check and retry).
- Restoring a minimized window, switching to and from a full-screen Space, finding windows on a hidden Space after a restart.
- Switching within the app, `Esc`, arrow keys and `Return`, hover and click, `W` / `M` / `F`.
- Apps without windows: one that can be reopened comes forward with a window; one the system refuses to reopen is activated without an error.
- A second launch in three cases: the first instance answers, disappears without answering, or is alive but does not answer.
- The system's `⌘ + Tab` being turned back on by something else is undone when the next app quits.
- The settings window in all eight languages and the permissions window in three, for text that is cut off or does not fit.
- The download that the CI workflow builds (Xcode 26.6, macOS 26 SDK) starts on macOS 27.2, lists windows and shows the switcher. On macOS 26 itself only the unit tests have run.
- Checked on an earlier build and not repeated since: `H` / `Q`, unhiding a hidden app, scrolling with 26 windows, repair of `⌘ + Tab` after a forced kill.

Not checked: two or more displays at once, the download being opened on another Mac, macOS 14 to 26 (including the blur material used there in place of glass), secure input (a password field in focus), start at login, the real relaunch macOS performs after Screen Recording is granted, games and slideshows above the ordinary window level, the Medium and Large sizes on screen, and the wording of the translations other than Korean.

## Licence and credits

Copyright (C) 2026 Gaemi

macdow is free software: you can redistribute it and modify it under the terms of the GNU General Public License, version 3 only, as published by the Free Software Foundation. It comes with no warranty. See [LICENSE](LICENSE).

The way a window is brought forward and made key, and the way windows on other Spaces are found, follow [yabai](https://github.com/koekeishiya/yabai) (MIT). Its licence notice is in [NOTICE](NOTICE) and is copied into the app bundle.

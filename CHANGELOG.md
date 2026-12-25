# Changelog

All notable changes to macdow are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html) as described in [CONTRIBUTING.md](CONTRIBUTING.md#versions-and-releases).

## [Unreleased]

## [1.0.0] - 2026-12-25

First public release.

### Added

- A switcher that lists windows instead of apps, most recently used first, with a preview, the app icon and the title of each window.
- `⌘ + Tab` and `⌘ + ⇧ + Tab` to move through all windows, and `` ⌘ + ` `` for the windows of the app in front. The hold key can be `⌘`, `⌥` or `⌃`.
- A quick tap that goes straight back to the previous window without showing the switcher.
- Keys while the switcher is open: arrows, `Return`, `Space`, `Esc`, and `W` / `M` / `F` / `H` / `Q` to close, minimize, toggle full screen, hide the app or quit it. Hover selects and click switches.
- Windows on other Spaces, full-screen windows, minimized windows, windows of hidden apps and apps without windows, each of which can be shown, shown at the end or hidden.
- Settings for size, theme, which display the switcher appears on, the delay before it appears, the menu bar icon and starting at login.
- Liquid Glass on macOS 26 and later, with an opaque panel under Reduce Transparency and stronger outlines under Increase Contrast.
- The interface in English, Korean, Japanese, Simplified Chinese, Traditional Chinese, German, French and Spanish, following the system language.
- The system's own `⌘ + Tab` is turned off while macdow uses that shortcut and is handed back when macdow quits or crashes.

### Known limits

- Apple Silicon only. Run so far on macOS 27.2 only, although the app targets macOS 14 and later.
- The download is not notarized, so macOS asks for confirmation on first launch, and permissions have to be granted again after each update. See [Install](https://github.com/gaemi/macdow#install).

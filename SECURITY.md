# Security

macdow holds two sensitive permissions: Accessibility, which lets it read and control other apps' windows, and optionally Screen Recording, which lets it capture them for the previews. It contains no networking code and keeps window images in memory only. A flaw that lets something else borrow those permissions, or that exposes window contents, is a security issue.

## Reporting

Please report it privately: on GitHub, open the repository's **Security** tab and choose **Report a vulnerability**. Do not open a public issue for it.

Say which version you used (it is at the bottom of the settings window), which macOS version, and how to reproduce the problem.

## Supported versions

Fixes go into the latest release only.

## Downloads

Release builds are made by [the release workflow](.github/workflows/release.yml) from the tagged commit and are signed ad hoc, not with a Developer ID, and not notarized. Each release comes with a SHA-256 checksum. If you would rather not trust a download, [build from source](README.md#building-from-source): it takes about a minute.

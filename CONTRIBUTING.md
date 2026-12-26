# Contributing to macdow

Bug reports, fixes, translations and small improvements are welcome. For anything larger, open an issue first so the direction can be agreed before you write the code.

macdow aims to stay small: low memory use, nothing running while idle, no dependencies. A change that adds a feature should not cost those.

## Building and testing

Only the Command Line Tools are needed (`xcode-select --install`); Xcode works too.

```sh
scripts/test.sh                                # unit tests
swift build --build-system native              # debug build
.build/debug/macdow --hold option --verbose    # run on ⌥ + Tab, next to an installed copy
scripts/build-app.sh                           # build/macdow.app, release configuration
```

The [README](README.md#development) lists the other launch options and how the source is laid out.

The unit tests cover the logic in `Sources/MacdowCore`. Everything that touches other apps' windows can only be checked by hand, so say in the pull request what you tried and on which macOS version and Mac. A few habits that avoid accidents while testing on your own desktop:

- Try `W`, `M`, `F`, `H` and `Q` on throwaway TextEdit documents, with `` hold + ` `` so that only TextEdit's windows are listed.
- `--switch-to <app>` and `--demo <seconds> --only <app>` exercise a switch and the panel without any key presses.
- Quit the installed copy before running a second one on the same hold key. Two instances both react to the shortcut.

## Code

- Swift and AppKit only. No packages.
- Keep logic that needs no system API in `MacdowCore`, where it can be tested.
- Private macOS APIs go in `Sources/macdow/Private.swift`, are looked up at run time, and must fail soft: if a symbol is missing the app still starts.
- Comments say why the code is the way it is, not what it does.
- Code taken or adapted from another project needs a compatible licence and a credit in [NOTICE](NOTICE).

## Translations

The interface text is in `Resources/<language>.lproj/Localizable.strings`. The key of each line is the English text used in the source, and English is what is shown when a language has no table.

To add a language:

1. Copy `Resources/en.lproj` to `Resources/<language>.lproj` and translate the right-hand side of each line. Use the names macOS itself uses for things like Accessibility, Screen Recording and System Settings in that language.
2. Add the language to `CFBundleLocalizations` in `Resources/Info.plist`.
3. Run `scripts/test.sh`. It fails if a table is missing a key, has one the source no longer uses, or drops a placeholder.
4. Look at it: `scripts/build-app.sh`, then `build/macdow.app/Contents/MacOS/macdow --hold option --show settings -AppleLanguages '(<language>)'`, and the same with `--show permissions`.

Corrections to the existing translations are just as welcome. Apart from Korean, none has been reviewed by a native speaker.

When you add or change text in the source, wrap it in `L("…")` and add the line to every table. The English table repeats the key.

## Versions and releases

Versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html), read for an app rather than a library:

| Part | Goes up when |
| --- | --- |
| Major | Something a user relies on changes or goes away: a default key, a setting that is not carried over, a dropped macOS version |
| Minor | A feature, a setting or a language is added |
| Patch | A bug is fixed, or something internal changes that users should not notice |

The version is `CFBundleShortVersionString` in `Resources/Info.plist`. The build number is the number of commits and is filled in by `scripts/build-app.sh`. A release is the commit tagged `v<version>`.

To release:

1. Move the entries under `[Unreleased]` in [CHANGELOG.md](CHANGELOG.md) to a new `## [<version>] - <date>` section and commit that.
2. Run `scripts/release.sh <version>`. It runs the tests, sets the version, commits and creates the tag.
3. `git push origin main v<version>`.

Pushing the tag starts [the release workflow](.github/workflows/release.yml), which checks that the tag, the version and the changelog agree, runs the tests, builds the app and publishes `macdow-<version>.zip` with its checksum and that version's changelog section as the release notes. Every push and pull request runs [the same build](.github/workflows/ci.yml) without publishing.

Both workflows run on GitHub's `macos-26` runner. When that runner is not picking jobs up, `scripts/local-runner.sh` lends the repository this Mac instead: while it runs, pushes to `main` and version tags build here, one single-use runner per job, and pull requests still go to GitHub. A build made that way uses whatever toolchain this Mac has, so say so in the release notes if a release was built locally.

Release builds are signed ad hoc. With a Developer ID, `MACDOW_SIGN_IDENTITY` in `scripts/build-app.sh` is the place to plug it in; notarization would be a further step in the workflow.

## Licence

macdow is licensed under the GNU General Public License, version 3 only. By contributing you agree that your contribution is licensed under the same terms.

#!/bin/zsh
# Builds build/macdow.app (arm64, release).
#
#   scripts/build-app.sh             build only
#   scripts/build-app.sh --install   build, then copy to /Applications
#   scripts/build-app.sh --zip       build, then write build/macdow-<version>.zip and its checksum
#
# Signing: macOS ties the Accessibility and Screen Recording grants to the app's code signature.
# An ad-hoc signature changes with every build, so the grants would have to be given again after
# each rebuild. Run scripts/setup-signing.sh once: it creates a local self-signed identity, and
# every build after that is signed with it and keeps its grants.
#
# MACDOW_SIGN_IDENTITY overrides the choice: an identity from the keychain search list (a
# Developer ID, for a build meant for other Macs), or "-" for an ad-hoc signature, which is what
# the release workflow uses. Without either, the build is signed ad hoc.
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --arch arm64 --build-system native 2>&1 | grep -v "^warning: '--build-system native'"

plist() { /usr/libexec/PlistBuddy -c "$1" "$2" }
bundle_id=$(plist "Print :CFBundleIdentifier" Resources/Info.plist)
version=$(plist "Print :CFBundleShortVersionString" Resources/Info.plist)
# The build number is the number of commits, so it only ever goes up.
build_number=$(git rev-list --count HEAD 2>/dev/null || echo 1)

app=build/macdow.app
rm -rf $app
mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp .build/arm64-apple-macosx/release/macdow $app/Contents/MacOS/macdow
cp Resources/Info.plist $app/Contents/Info.plist
plist "Set :CFBundleVersion $build_number" $app/Contents/Info.plist
cp Resources/AppIcon.icns $app/Contents/Resources/AppIcon.icns
cp -R Resources/*.lproj $app/Contents/Resources/
# The licence and the notice for the code macdow derives from travel with the binary.
cp LICENSE NOTICE $app/Contents/Resources/

local_dir="$HOME/Library/Application Support/macdow-dev"
local_keychain="$local_dir/signing.keychain-db"
if [[ -n "${MACDOW_SIGN_IDENTITY:-}" ]]; then
  codesign --force --sign "$MACDOW_SIGN_IDENTITY" --identifier $bundle_id $app
  signed_with=$MACDOW_SIGN_IDENTITY
  [[ $signed_with == - ]] && signed_with="ad hoc"
elif [[ -f $local_keychain && -f $local_dir/signing.password ]]; then
  # The keychain locks again at every login.
  security unlock-keychain -p "$(<$local_dir/signing.password)" "$local_keychain"
  codesign --force --keychain "$local_keychain" --sign "macdow local signing" --identifier $bundle_id $app
  signed_with="macdow local signing"
else
  codesign --force --sign - --identifier $bundle_id $app
  signed_with="ad hoc (grants will not survive the next build; see scripts/setup-signing.sh)"
fi
codesign --verify --strict $app
echo "signed: $signed_with"
echo "built $app $version ($build_number), $(du -sh $app | cut -f1)"

case "${1:-}" in
  --install)
    pkill -x macdow 2>/dev/null || true
    rm -rf /Applications/macdow.app
    cp -R $app /Applications/macdow.app
    echo "installed /Applications/macdow.app"
    ;;
  --zip)
    zip=build/macdow-$version.zip
    rm -f $zip $zip.sha256
    ditto -c -k --keepParent $app $zip
    (cd build && shasum -a 256 ${zip:t} > ${zip:t}.sha256)
    echo "packaged $zip ($(du -h $zip | cut -f1))"
    ;;
esac

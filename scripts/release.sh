#!/bin/zsh
# Prepares a release, or checks one.
#
#   scripts/release.sh 1.2.3            set the version, commit, and tag v1.2.3
#   scripts/release.sh --check v1.2.3   check that a tag agrees with the tree (used by the workflow)
#   scripts/release.sh --notes 1.2.3    print that version's section of CHANGELOG.md
#
# The version lives in Resources/Info.plist. A release is the commit tagged v<version>; pushing
# the tag makes .github/workflows/release.yml build it and publish it on GitHub.
set -euo pipefail
cd "${0:A:h}/.."

plist=Resources/Info.plist
current() { /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $plist }
# The section of CHANGELOG.md under "## [<version>]", without the blank lines around it.
notes() {
  awk -v v="$1" 'index($0, "## [" v "]") == 1 { on = 1; next } /^## \[/ || /^\[[^]]+\]: / { on = 0 } on' CHANGELOG.md \
    | awk 'NF { for (i = 0; i < blank; i++) print ""; blank = 0; print; seen = 1; next } seen { blank++ }'
}
fail() { print -u2 "release: $1"; exit 1 }
valid() { [[ $1 =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || fail "'$1' is not a version like 1.2.3" }

case "${1:-}" in
  --check)
    version=${${2:?tag}#v}
    valid $version
    [[ $(current) == $version ]] || fail "tag $2 does not match the version in $plist ($(current))"
    [[ -n $(notes $version) ]] || fail "CHANGELOG.md has no section for $version"
    echo "release: $version is consistent"
    ;;
  --notes)
    notes ${2:?version}
    ;;
  "")
    fail "usage: scripts/release.sh <version>"
    ;;
  *)
    version=$1
    valid $version
    [[ -z $(git status --porcelain) ]] || fail "the working tree has uncommitted changes"
    [[ $(git branch --show-current) == main ]] || fail "releases are cut from main"
    git rev-parse -q --verify "refs/tags/v$version" >/dev/null && fail "v$version already exists"
    [[ -n $(notes $version) ]] || fail "add a '## [$version]' section to CHANGELOG.md first"
    scripts/test.sh
    if [[ $(current) != $version ]]; then
      /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" $plist
      git commit -q -m "Release $version" $plist
    fi
    git tag -a "v$version" -m "macdow $version"
    echo "release: tagged v$version. Publish it with: git push origin main v$version"
    ;;
esac

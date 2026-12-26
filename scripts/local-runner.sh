#!/bin/zsh
# Runs this repository's CI and release jobs on this Mac, for when GitHub's macOS runners are not
# picking jobs up. Needs `gh` signed in with admin rights on the repository.
#
#   scripts/local-runner.sh        run one job, then stop
#   scripts/local-runner.sh 2      run two jobs (a release is two: CI for main, Release for the tag)
#
# While it runs, the repository variable MACOS_RUNNER points the workflows at this Mac; push, or
# re-run a job, from another terminal. When it stops, the variable is removed and jobs go back to
# GitHub's runners. Pull requests never come here.
#
# Each job gets a runner that is registered for that one job and then forgotten. The runner starts
# with an empty environment, because the logs of a public repository are public. Jobs build with
# this Mac's toolchain, which is not necessarily the one GitHub's runner has.
set -euo pipefail
cd "${0:A:h}/.."

jobs=${1:-1}
label=macdow-local
variable=MACOS_RUNNER
dir=${MACDOW_RUNNER_DIR:-$HOME/Library/Caches/macdow-runner}
fail() { print -u2 "local-runner: $1"; exit 1 }

[[ $jobs == <1-> ]] || fail "usage: scripts/local-runner.sh [number of jobs]"
[[ $dir != *' '* ]] || fail "the runner directory must not have a space in its path: $dir"
command -v gh >/dev/null || fail "gh is not installed"
# owner/name from the origin URL, whichever host alias it uses.
setopt extendedglob
origin=$(git remote get-url origin)
repo=${MACDOW_REPO:-}
[[ -n $repo || ${origin%.git} != (#b)*[:/]([^/:]##/[^/]##) ]] || repo=$match[1]
[[ -n $repo ]] || fail "cannot tell the repository from $origin; set MACDOW_REPO=owner/name"
api() { gh api "$@" }

# Whatever is queued for this label would be picked up first, so it has to be a job we expect.
for run in $(api "repos/$repo/actions/runs?status=queued" --jq '.workflow_runs[].id'); do
  if api "repos/$repo/actions/runs/$run/jobs" --jq '.jobs[] | select(.status == "queued") | .labels[]' | grep -qx $label; then
    fail "run $run is already waiting for the label $label: look at it, then cancel it or let it finish"
  fi
done

# The runner itself: the latest release, checked against the digest GitHub publishes for it.
release=$(api repos/actions/runner/releases/latest \
  --jq '.tag_name as $t | .assets[] | select(.name | test("^actions-runner-osx-arm64-[0-9.]+\\.tar\\.gz$")) | "\($t) \(.digest) \(.browser_download_url)"')
read -r version digest url <<< "$release"
[[ $digest == sha256:* ]] || fail "no checksum for the runner download"
if [[ "$(cat $dir/.macdow-version 2>/dev/null)" != $version ]]; then
  print "local-runner: installing runner $version in $dir"
  rm -rf $dir && mkdir -p $dir
  curl -fsSL -o $dir/runner.tar.gz $url
  print "${digest#sha256:}  $dir/runner.tar.gz" | shasum -a 256 -c - >/dev/null || fail "the runner download does not match its checksum"
  tar -xzf $dir/runner.tar.gz -C $dir && rm $dir/runner.tar.gz
  print $version > $dir/.macdow-version
fi

token() { api -X POST "repos/$repo/actions/runners/$1-token" --jq .token }
forget() {
  [[ -f $dir/.runner ]] || return 0
  (cd $dir && ./config.sh remove --token "$(token remove)" >/dev/null 2>&1) || rm -f $dir/.runner $dir/.credentials $dir/.credentials_rsaparams
}
cleanup() {
  trap - EXIT INT TERM
  forget
  gh variable delete $variable --repo $repo 2>/dev/null || true
  print "local-runner: stopped; jobs go to GitHub's runners again"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

forget
gh variable set $variable --repo $repo --body $label
print "local-runner: $repo now sends push and tag jobs to this Mac. Waiting for $jobs job(s); Ctrl-C to stop."

for (( i = 1; i <= jobs; i++ )); do
  (cd $dir && ./config.sh --unattended --ephemeral --replace --url "https://github.com/$repo" \
      --token "$(token registration)" --name $label --labels $label --no-default-labels --work _work >/dev/null)
  (cd $dir && env -i HOME=$HOME USER=$USER LOGNAME=$USER TMPDIR=${TMPDIR:-/tmp} LANG=en_US.UTF-8 \
      PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin ./run.sh)
done

#!/bin/zsh
# Archives the phone and the Mac from the checked-out commit and uploads both to App Store
# Connect, for TestFlight, while Xcode Cloud has no product (see CLAUDE.md, Git and publishing).
# Usage: scripts/upload-testflight.sh <build number>, one higher than the last upload.
# Signing is automatic. With an App Store Connect API key (scripts/asc-key.sh) nothing asks for a
# password or an Apple Account; without one it falls back to the account signed in to Xcode.
# Archives from a detached copy of the commit (a git worktree), so edits made in the checkout
# while it runs cannot reach the build (build 12 of the Mac failed on a half-made edit, while
# its phone half had already gone up). Archives both apps before uploading either, so a failed
# archive uploads nothing. Once both are up, fast-forwards `testflight` to the commit (never a
# force-push), as CLAUDE.md asks, and prints git's whole answer if that push is refused.
set -o pipefail
source ${0:A:h}/asc-key.sh
build=${1:?usage: scripts/upload-testflight.sh <build number>}
repo=${0:A:h:h}
out=$(mktemp -d -t semperine-upload)
cd "$repo"
[[ -z $(git status --porcelain) ]] || { echo "Commit or stash first: the upload should match a commit."; exit 1; }
sha=$(git rev-parse HEAD)
echo "Uploading ${sha:0:8} as build $build; logs in $out"
git worktree add --quiet --detach $out/src $sha
trap 'git -C "$repo" worktree remove --force $out/src 2>/dev/null' EXIT
cd $out/src
for scheme platform name in SemperineiOS iOS phone Semperine macOS mac; do
  echo "== $name archive"
  xcodebuild -scheme $scheme -configuration Release -destination "generic/platform=$platform" \
    -archivePath $out/$name.xcarchive CURRENT_PROJECT_VERSION=$build -allowProvisioningUpdates $asc_auth \
    archive > $out/$name-archive.log 2>&1 || { echo "$name archive failed:"; tail -30 $out/$name-archive.log; exit 1; }
done
for name in phone mac; do
  echo "== $name upload"
  xcodebuild -exportArchive -archivePath $out/$name.xcarchive -exportOptionsPlist scripts/upload-options.plist \
    -exportPath $out/$name-export -allowProvisioningUpdates $asc_auth \
    > $out/$name-upload.log 2>&1 || { echo "$name upload failed:"; tail -30 $out/$name-upload.log; exit 1; }
  tail -2 $out/$name-upload.log
done
echo "Both uploaded as build $build. App Store Connect processes them before TestFlight shows them."

cd "$repo"
echo "== testflight"
for attempt in 1 2 3; do
  git fetch --quiet origin testflight 2>/dev/null
  if [[ $(git rev-parse origin/testflight 2>/dev/null) == $sha ]]; then echo "testflight is at ${sha:0:8}."; exit 0; fi
  if ! git merge-base --is-ancestor origin/testflight $sha 2>/dev/null; then
    echo "testflight ($(git rev-parse --short origin/testflight)) is not behind ${sha:0:8}; not pushing (no force-pushes)."
    exit 1
  fi
  # Braces matter: in zsh `$sha:r…` is the :r modifier, which turned this refspec into
  # `<sha>efs/heads/testflight` and failed every push after builds 15 and 16.
  git push origin ${sha}:refs/heads/testflight > $out/push.log 2>&1 && { tail -1 $out/push.log; echo "testflight is at ${sha:0:8}."; exit 0; }
  echo "Push $attempt was refused:"; cat $out/push.log
  sleep 10
done
echo "testflight was not moved; push ${sha:0:8} to it by hand."
exit 1

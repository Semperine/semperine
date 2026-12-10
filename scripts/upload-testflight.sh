#!/bin/zsh
# Archives the phone and the Mac from the checked-out commit and uploads both to App Store
# Connect, for TestFlight, while Xcode Cloud has no product (see CLAUDE.md, Git and publishing).
# Usage: scripts/upload-testflight.sh <build number>, one higher than the last upload.
# Signing is automatic. With an App Store Connect API key (scripts/asc-key.sh) nothing asks for a
# password or an Apple Account; without one it falls back to the account signed in to Xcode.
# Uploads nothing if an archive fails.
set -o pipefail
source ${0:A:h}/asc-key.sh
build=${1:?usage: scripts/upload-testflight.sh <build number>}
repo=${0:A:h:h}
out=$(mktemp -d -t semperine-upload)
cd "$repo"
[[ -z $(git status --porcelain) ]] || { echo "Commit or stash first: the upload should match a commit."; exit 1; }
echo "Uploading $(git rev-parse --short HEAD) as build $build; logs in $out"
for scheme platform name in SemperineiOS iOS phone Semperine macOS mac; do
  echo "== $name archive"
  xcodebuild -scheme $scheme -configuration Release -destination "generic/platform=$platform" \
    -archivePath $out/$name.xcarchive CURRENT_PROJECT_VERSION=$build -allowProvisioningUpdates $asc_auth \
    archive > $out/$name-archive.log 2>&1 || { echo "$name archive failed:"; tail -30 $out/$name-archive.log; exit 1; }
  echo "== $name upload"
  xcodebuild -exportArchive -archivePath $out/$name.xcarchive -exportOptionsPlist scripts/upload-options.plist \
    -exportPath $out/$name-export -allowProvisioningUpdates $asc_auth \
    > $out/$name-upload.log 2>&1 || { echo "$name upload failed:"; tail -30 $out/$name-upload.log; exit 1; }
  tail -2 $out/$name-upload.log
done
echo "Both uploaded as build $build. App Store Connect processes them before TestFlight shows them."

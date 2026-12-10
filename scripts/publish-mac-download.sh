#!/bin/zsh
# Builds the public Mac download from the checked-out commit: archives, signs with Developer ID,
# notarizes, staples and zips it as Semperine.zip, ready to attach to a release (CLAUDE.md, the
# owner's step 4). Needs the API key (scripts/asc-key.sh), which notarytool uses to wait for Apple.
# Usage: scripts/publish-mac-download.sh <build number>. Prints the zip's path.
set -o pipefail
build=${1:?usage: scripts/publish-mac-download.sh <build number>}
repo=${0:A:h:h}
source ${0:A:h}/asc-key.sh
(( ${#notary_auth} )) || { echo "No API key: see scripts/asc-key.sh."; exit 1; }
out=$(mktemp -d -t semperine-download)
cd "$repo"
[[ -z $(git status --porcelain) ]] || { echo "Commit or stash first: the download should match a commit."; exit 1; }
echo "Building $(git rev-parse --short HEAD) as build $build; logs in $out"
xcodebuild -scheme Semperine -configuration Release -destination 'generic/platform=macOS' \
  -archivePath $out/mac.xcarchive CURRENT_PROJECT_VERSION=$build -allowProvisioningUpdates $asc_auth \
  archive > $out/archive.log 2>&1 || { echo "Archive failed:"; tail -30 $out/archive.log; exit 1; }
xcodebuild -exportArchive -archivePath $out/mac.xcarchive -exportOptionsPlist scripts/developer-id-options.plist \
  -exportPath $out/export -allowProvisioningUpdates $asc_auth \
  > $out/export.log 2>&1 || { echo "Developer ID export failed:"; tail -30 $out/export.log; exit 1; }
app=$out/export/Semperine.app
ditto -c -k --keepParent $app $out/notarize.zip
echo "Notarizing (Apple can take minutes or hours)"
xcrun notarytool submit $out/notarize.zip $notary_auth --wait > $out/notary.log 2>&1
grep -q "status: Accepted" $out/notary.log || { echo "Notarization failed:"; tail -15 $out/notary.log; exit 1; }
xcrun stapler staple $app > /dev/null || { echo "Stapling failed"; exit 1; }
spctl -a -t exec $app || { echo "Gatekeeper refuses the app"; exit 1; }
ditto -c -k --keepParent $app $out/Semperine.zip
echo $out/Semperine.zip

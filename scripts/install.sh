#!/bin/bash
# Builds the Release app and installs it to /Applications.
# With an Apple Development certificate in the login keychain it signs for that team and lets
# Xcode keep the team provisioning profile current, so macOS sees the same app after every
# rebuild and entitlements that need a profile (iCloud) can be added. With no certificate it
# falls back to ad-hoc signing.
set -euo pipefail
cd "$(dirname "$0")/.."

signing=(CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" PROVISIONING_PROFILE_SPECIFIER="")
# Ad-hoc builds cannot carry the iCloud entitlement, so they use the set without it.
entitlements="Semperine/Semperine-CI.entitlements"
provisioning=()
if security find-identity -v -p codesigning | grep -q "Apple Development"; then
  # The team is the certificate's organizational unit.
  team=$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject \
    | sed -E 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/')
  signing=(CODE_SIGN_IDENTITY="Apple Development" CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$team")
  provisioning=(-allowProvisioningUpdates)
  entitlements="Semperine/Semperine.entitlements"
  echo "Signing with an Apple Development certificate, team $team."
else
  echo "No Apple Development certificate found. Signing ad-hoc."
fi

xcodebuild -scheme Semperine -configuration Release -arch arm64 -derivedDataPath build/DerivedData \
  ${provisioning[@]+"${provisioning[@]}"} "${signing[@]}" \
  CODE_SIGN_ENTITLEMENTS="$(pwd)/$entitlements" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  build > build-log-release.txt 2>&1 || { grep -E "error:|BUILD FAILED" build-log-release.txt | sort -u | head -20; exit 1; }

pkill -f "Semperine.app/Contents/MacOS/Semperine" || true
sleep 1
rm -rf /Applications/Semperine.app
ditto build/DerivedData/Build/Products/Release/Semperine.app /Applications/Semperine.app
codesign --verify --deep --strict /Applications/Semperine.app
open /Applications/Semperine.app
echo "Installed and launched Semperine."

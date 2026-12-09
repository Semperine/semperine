#!/bin/sh
# Licensed under GPL-3.0. See LICENSE.
#
# The Mac and the phone share one look. Colours and sizes live once in NookDesign; the few
# things that each app must carry in its own folder are kept as copies, and this checks that
# the copies still match. Run it before a commit that touches either app's icon or accent.

cd "$(dirname "$0")/.." || exit 1
status=0

same() {
    if ! diff -rq "$1" "$2" >/dev/null 2>&1; then
        echo "differs: $1 and $2"
        status=1
    fi
}

# The app icon: the orb, the same bundle for the phone, the Mac and the Mac's debug build.
same SemperineiOS/logo.icon Semperine/logo.icon
same SemperineiOS/logo.icon Semperine/logo-dev.icon
# The Allo font faces and their licence.
for f in Allo-Regular.otf Allo-Medium.otf Allo-SemiBold.otf Allo-Bold.otf Allo-OFL.txt; do
    same SemperineiOS/Fonts/$f Semperine/Fonts/$f
done
# The accent colour asset, the same values as NookDesign.Surface.accent.
same SemperineiOS/Assets.xcassets/AccentColor.colorset Semperine/Assets.xcassets/AccentColor.colorset

[ $status -eq 0 ] && echo "The Mac and the phone match."
exit $status

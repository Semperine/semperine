#!/bin/sh
# Licensed under GPL-3.0. See LICENSE.
#
# Xcode Cloud runs this after cloning. The Mac app has one Metal file
# (Onboarding/Components/ViewTransition.metal). Xcode Cloud ships with the Metal toolchain, and
# asking it to download the toolchain again failed with code 70 (2026-12-08), so the script only
# reports what is there. It tries a download only when the toolchain is missing, and never stops
# the build: if the toolchain is missing, the archive's Metal step names the problem.

if [ "$CI_PRODUCT_PLATFORM" = "macOS" ]; then
    if xcodebuild -showComponent metalToolchain; then
        echo "Metal toolchain is installed."
    else
        echo "Metal toolchain not found; trying a download."
        xcodebuild -downloadComponent MetalToolchain || echo "Metal toolchain download failed; the archive goes on."
    fi
fi
exit 0

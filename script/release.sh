#!/bin/bash
# Builds the Release bundle (arm64 and x86_64), zips it and, with --publish,
# attaches the zip to a GitHub Release. Built bundles are never committed.
#
#   script/release.sh [--sign "Developer ID Application: <you>"] [--notary-profile NAME] [--publish]
#
#   --sign ID             sign with this Developer ID instead of ad hoc. A
#                         downloaded bundle signed ad hoc is refused by macOS on
#                         other Macs, so sign one meant for other people.
#   --notary-profile NAME notarize the signed bundle with the notarytool
#                         keychain profile NAME and staple the ticket.
#   --publish             create the GitHub Release v<MARKETING_VERSION> (with
#                         gh, from the current commit) and upload the zip.
#
# The zip is written to build/Release-assets/Python-Runner-IsiX-Plugin-<version>.isixplugin.zip.
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XCCONFIG="$PROJECT_DIR/Config/PythonRunner.xcconfig"
PRODUCT_NAME="$(sed -n 's/^PRODUCT_NAME *= *//p' "$XCCONFIG")"
VERSION="$(sed -n 's/^MARKETING_VERSION *= *//p' "$XCCONFIG")"
IDENTITY=""
NOTARY_PROFILE=""
PUBLISH=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --sign) IDENTITY="$2"; shift 2 ;;
        --notary-profile) NOTARY_PROFILE="$2"; shift 2 ;;
        --publish) PUBLISH=1; shift ;;
        -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
done
if [[ -n "$NOTARY_PROFILE" && -z "$IDENTITY" ]]; then
    echo "--notary-profile needs --sign: only a Developer ID signature can be notarized" >&2
    exit 2
fi
if [[ "$PUBLISH" == 1 && -z "$NOTARY_PROFILE" ]]; then
    echo "Publishing requires a notarized build." >&2
    exit 2
fi
if [[ "$PUBLISH" == 1 && -n "$(git -C "$PROJECT_DIR" status --porcelain)" ]]; then
    echo "The working tree has changes: commit them first, so the release matches its tag." >&2
    exit 1
fi

BUNDLE="$("$PROJECT_DIR/script/build.sh" --configuration Release | tail -1)"
if [[ -n "$IDENTITY" ]]; then
    codesign --force --timestamp --options runtime --sign "$IDENTITY" "$BUNDLE"
    /usr/bin/python3 "$PROJECT_DIR/script/verify_bundle.py" "$BUNDLE" --archs "arm64 x86_64"
fi

ASSETS="$PROJECT_DIR/build/Release-assets"
ZIP="$ASSETS/$PRODUCT_NAME-$VERSION.isixplugin.zip"
mkdir -p "$ASSETS"
rm -f "$ZIP"
/usr/bin/ditto -c -k --keepParent "$BUNDLE" "$ZIP"

if [[ -n "$NOTARY_PROFILE" ]]; then
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$BUNDLE"
    rm -f "$ZIP"
    /usr/bin/ditto -c -k --keepParent "$BUNDLE" "$ZIP"
fi
shasum -a 256 "$ZIP"

if [[ "$PUBLISH" == 1 ]]; then
    gh release create "v$VERSION" "$ZIP" --target "$(git -C "$PROJECT_DIR" rev-parse HEAD)" \
        --title "Python-Runner-IsiX-Plugin $VERSION for IsiX DICOM Viewer" --generate-notes
fi
echo "$ZIP"

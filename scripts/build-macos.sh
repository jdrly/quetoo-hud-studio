#!/bin/zsh
# Build "build/Quetoo HUD Studio.app" on this Mac (arm64, macOS 15+).
#
#   scripts/build-macos.sh              release build, ad-hoc signed (local use)
#   scripts/build-macos.sh --dev        faster unoptimised build
#   scripts/build-macos.sh --sign       sign with the Developer ID Application identity
#   scripts/build-macos.sh --notarize   --sign, then notarize, staple and zip for release
#
# Environment:
#   BLOOD            blood binary (default: PATH, then ~/.blood/bin/blood)
#   SIGN_IDENTITY    codesign identity (default: the only Developer ID Application identity)
#   NOTARY_PROFILE   notarytool keychain profile, required by --notarize
#   VERSION, BUILD_NUMBER   bundle versions (default: package.blood version, 1)
set -euo pipefail

die() { print -u2 -r -- "build-macos: $*"; exit 1; }

ROOT=${0:A:h:h}
APP_NAME="Quetoo HUD Studio"
BUNDLE_ID="io.github.jdrly.quetoo-hud-studio"
EXECUTABLE="quetoo-hud-studio"
OUT="$ROOT/build"
APP="$OUT/$APP_NAME.app"
ZIP="$OUT/$APP_NAME.zip"
export MACOSX_DEPLOYMENT_TARGET=15.0

dev=0 sign=0 notarize=0
for arg in "$@"; do
  case $arg in
    --dev) dev=1 ;;
    --sign) sign=1 ;;
    --notarize) sign=1 notarize=1 ;;
    -h|--help) sed -n '2,14s/^# \{0,1\}//p' "${0:A}"; exit 0 ;;
    *) die "unknown flag: $arg (see --help)" ;;
  esac
done

[[ $(uname -sm) == "Darwin arm64" ]] || die "needs macOS on Apple silicon"
(( dev && notarize )) && die "--dev cannot be notarized"
(( notarize )) && [[ -z ${NOTARY_PROFILE:-} ]] && die "--notarize needs NOTARY_PROFILE"

BLOOD=${BLOOD:-$(whence -p blood || print -r -- "$HOME/.blood/bin/blood")}
[[ -x $BLOOD ]] || die "blood not found: see docs/blood-macos-setup.md"

identity="-"
if (( sign )); then
  identity=${SIGN_IDENTITY:-}
  if [[ -z $identity ]]; then
    found=(${(f)"$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2}')"})
    (( ${#found} == 1 )) || die "found ${#found} Developer ID Application identities: set SIGN_IDENTITY"
    identity=$found[1]
  fi
fi

VERSION=${VERSION:-$(sed -nE 's/^ *version: "([^"]+)".*/\1/p' "$ROOT/package.blood")}
[[ -n $VERSION ]] || die "no version in package.blood"
BUILD_NUMBER=${BUILD_NUMBER:-1}

mkdir -p "$OUT"
work=$(mktemp -d "$OUT/.stage.XXXXXX")
trap 'rm -rf "$work"' EXIT
stage="$work/$APP_NAME.app"
mkdir -p "$stage/Contents/MacOS" "$stage/Contents/Resources"

flags=()
(( dev )) && flags=(--dev)
(cd "$ROOT" && "$BLOOD" build hud_studio.main $flags -o "$stage/Contents/MacOS/$EXECUTABLE")

cp -R "$ROOT/assets/fonts" "$ROOT/assets/scenes" "$stage/Contents/Resources/"

plist="$stage/Contents/Info.plist"
plutil -create xml1 "$plist"
put() { plutil -insert "$1" "$2" "$3" "$plist"; }
put CFBundleInfoDictionaryVersion -string 6.0
put CFBundlePackageType -string APPL
put CFBundleDevelopmentRegion -string en
put CFBundleExecutable -string "$EXECUTABLE"
put CFBundleIdentifier -string "$BUNDLE_ID"
put CFBundleName -string "$APP_NAME"
put CFBundleDisplayName -string "$APP_NAME"
put CFBundleShortVersionString -string "$VERSION"
put CFBundleVersion -string "$BUILD_NUMBER"
put LSMinimumSystemVersion -string "$MACOSX_DEPLOYMENT_TARGET"
put LSApplicationCategoryType -string public.app-category.graphics-design
put NSHighResolutionCapable -bool true
plutil -lint -s "$plist"

# The hardened runtime is on for every build, so local runs exercise what notarization requires.
stamp=--timestamp=none
(( sign )) && stamp=--timestamp
codesign --force --options runtime $stamp --sign "$identity" "$stage"
codesign --verify --strict "$stage"

if (( notarize )); then
  ditto -c -k --keepParent "$stage" "$work/upload.zip"
  xcrun notarytool submit "$work/upload.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  # stapler fails unless Apple accepted the upload.
  xcrun stapler staple "$stage"
  spctl --assess --type execute "$stage"
  ditto -c -k --keepParent "$stage" "$work/release.zip"
  mv -f "$work/release.zip" "$ZIP"
fi

rm -rf "$APP"
mv "$stage" "$APP"
print -r -- "built: $APP"
(( notarize )) && print -r -- "release: $ZIP"
exit 0

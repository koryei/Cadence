#!/bin/bash
# Builds Cadence.app from the Swift package. Needs a Mac with Apple silicon and
# Apple's Xcode or its command line tools. Installs nothing.
set -euo pipefail

usage() {
    cat <<'TEXT'
Usage: scripts/build_app.sh (--engine PATH | --without-engine) [options]

  --engine PATH      the speech engine, as built by engine/build.sh
  --without-engine   build an app that cannot transcribe, for automated checks
  --sign IDENTITY    certificate to sign with (default: "-", for this Mac only)
  --keychain FILE    where to find that certificate (default: your keychains)
  --version VERSION  version number (default: 0.0.0)
  --test-app         call it "Cadence Test", so that it can be installed next to Cadence
  --output FOLDER    where to put Cadence.app (default: build)
TEXT
}

fail() { echo "error: $*" >&2; exit 1; }

engine="" without_engine=false identity="-" keychain="" version="0.0.0" output="build"
name="Cadence" identifier="io.github.koryei.cadence"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --without-engine) without_engine=true; shift; continue ;;
        # macOS keeps permissions by identifier, so trying a test app leaves those of the
        # real one alone. Both use the same folder, and only one can run at a time.
        --test-app) name="Cadence Test" identifier+=".test"; shift; continue ;;
        -h | --help) usage; exit ;;
        --engine | --sign | --keychain | --version | --output)
            [[ $# -ge 2 && -n "$2" ]] || fail "$1 needs a value" ;;
        *) usage >&2; fail "unknown option $1" ;;
    esac
    case "$1" in
        --engine) engine="$2" ;;
        --sign) identity="$2" ;;
        --keychain) keychain="$2" ;;
        --version) version="$2" ;;
        --output) output="$2" ;;
    esac
    shift 2
done

[[ "$(uname -s)" == Darwin ]] || fail "this only works on a Mac"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || fail "the version must look like 1.2.3"
if $without_engine; then
    [[ -z "$engine" ]] || fail "choose either --engine or --without-engine"
else
    [[ -n "$engine" ]] || { usage >&2; fail "say where the engine is, or use --without-engine"; }
    [[ -f "$engine" && -x "$engine" ]] || fail "there is no program at $engine"
    # An engine for another kind of processor would only fail once someone dictates.
    lipo -archs "$engine" | grep -qw arm64 || fail "the engine is not built for Apple silicon"
    engine="$(cd "$(dirname "$engine")" && pwd)/$(basename "$engine")"
fi
mkdir -p "$output"
output="$(cd "$output" && pwd)"
cd "$(dirname "$0")/.."

# Apple's command line tools for macOS 27 lack a part that SwiftUI needs with their
# newest SDK. They also bring the macOS 26 SDK, which works. Xcode is not affected.
tools="$(xcode-select -p)"
if [[ -z "${SDKROOT:-}" && -d "$tools/SDKs/MacOSX26.sdk" &&
    ! -e "$tools/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]]; then
    export SDKROOT="$tools/SDKs/MacOSX26.sdk"
fi

swift build -c release --arch arm64 --product Cadence
binary="$(swift build -c release --arch arm64 --show-bin-path)/Cadence"

# Assemble elsewhere, so that a failure never leaves half an app behind.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
app="$work/Cadence.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
cp "$binary" "$app/Contents/MacOS/Cadence"
strip -x "$app/Contents/MacOS/Cadence"
cp packaging/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleName -string "$name" "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$identifier" "$app/Contents/Info.plist"
cp -R packaging/fonts "$app/Contents/Resources/Fonts"
cp -R packaging/licences "$app/Contents/Resources/Licences"
cp packaging/known-words.txt "$app/Contents/Resources/known-words.txt"
mkdir "$work/Cadence.iconset"
for size in 16 32 128 256 512; do
    sips -z $size $size packaging/icon.png --out "$work/Cadence.iconset/icon_${size}x$size.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) packaging/icon.png \
        --out "$work/Cadence.iconset/icon_${size}x$size@2x.png" >/dev/null
done
iconutil --convert icns --output "$app/Contents/Resources/Cadence.icns" "$work/Cadence.iconset"

# The hardened runtime stops other programs from loading code into Cadence and
# borrowing its Accessibility permission. Inner parts must be signed first.
signing=(--force --sign "$identity" --options runtime)
[[ -z "$keychain" ]] || signing+=(--keychain "$keychain")
if ! $without_engine; then
    cp "$engine" "$app/Contents/Helpers/whisper_blood"
    codesign "${signing[@]}" "$app/Contents/Helpers/whisper_blood"
fi
codesign "${signing[@]}" --entitlements packaging/Cadence.entitlements "$app"
codesign --verify --strict --deep "$app"

# Only ever replaces an app that this script built.
target="$output/$name.app"
if [[ -e "$target" ]]; then
    found="$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null || true)"
    [[ "$found" == "$identifier" ]] || fail "$target exists and is not Cadence"
    rm -rf "$target"
fi
mv "$app" "$target"
echo "Built $target"

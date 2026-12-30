#!/usr/bin/env bash
# Builds Cadence's speech engine: whisper.blood at one fixed commit, plus the patches in
# engine/patches/. Downloads only the engine's source code. Never installs anything.
set -euo pipefail

REPO_URL="https://github.com/Heman10x-NGU/whisper.blood"
COMMIT="504c2b633eeab9fbd8d55aac74b3d63343b93179"
BLOOD_VERSION="0.0.22"

usage() {
  cat <<'USAGE'
usage: engine/build.sh [--check] [--diagnostics] [--blood PATH]

  --check       apply the patches and type-check them, without building (works on Linux)
  --diagnostics build the engine that measures itself, apart from the one we ship
                (see engine/diagnostics/README.md)
  --blood PATH  the Blood 0.0.22 compiler to use (default: the `blood` found on PATH)
USAGE
}
die() { echo "error: $*" >&2; exit 1; }

check_only=false
diagnostics=false
blood="blood"
while [ $# -gt 0 ]; do
  case "$1" in
    --check) check_only=true ;;
    --diagnostics) diagnostics=true ;;
    --blood) [ $# -ge 2 ] || die "--blood needs a path"; blood="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option '$1'" ;;
  esac
  shift
done

command -v git >/dev/null || die "git is not installed"
found=$(command -v "$blood") || die "cannot run the Blood compiler '$blood'. Pass its path with --blood PATH"
# Absolute, because the build runs in another directory.
blood="$(cd "$(dirname "$found")" && pwd)/$(basename "$found")"
version=$("$blood" -V 2>&1) || die "'$blood -V' failed: $version"
printf '%s\n' "$version" | grep -qwF "$BLOOD_VERSION" || die "Blood $BLOOD_VERSION is required, but $blood reports: $version"

if ! $check_only; then
  [ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] ||
    die "building needs a Mac with Apple silicon. Use --check on other systems"
  command -v clang >/dev/null || die "clang was not found. It comes with Apple's Xcode or its command line tools"
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
source_repo="$root/vendor/whisper.blood"
# Made again on every run from the fixed commit, so never edit files in it.
patched="$root/vendor/whisper.blood-patched"
output="$root/build/engine/whisper_blood"
patches=("$root"/engine/patches/*.patch)
if $diagnostics; then
  # Its own folder and file name, so that it can never replace or change the shipped engine.
  patched="$root/vendor/whisper.blood-diagnostics"
  output="$root/build/engine/whisper_blood_diagnostics"
  patches+=("$root"/engine/diagnostics/*.patch)
fi

# Fetch the commit unless an earlier run already did. The hash also proves the content is right.
mkdir -p "$source_repo"
[ -e "$source_repo/.git" ] || git init -q "$source_repo"
if ! git -C "$source_repo" cat-file -e "$COMMIT^{commit}" 2>/dev/null; then
  echo "Fetching whisper.blood at $COMMIT"
  git -C "$source_repo" fetch -q --depth 1 "$REPO_URL" "$COMMIT" || die "could not fetch $COMMIT from $REPO_URL"
fi

rm -rf "$patched"
mkdir -p "$patched"
git -C "$source_repo" archive "$COMMIT" | tar -x -C "$patched"
for patch in "${patches[@]}"; do
  [ -e "$patch" ] || die "no patches found at $patch"
  echo "Applying $(basename "$patch")"
  # The ceiling hides Cadence's own repository; inside it, git would skip these paths silently.
  (cd "$patched" && GIT_CEILING_DIRECTORIES="$root/vendor" git apply "$patch") || die "$(basename "$patch") does not apply"
done

cd "$patched"
"$blood" check || die "the patched engine does not type-check"
if $check_only; then
  echo "The patches apply and type-check. Nothing was built."
  exit 0
fi
"$blood" build wb.main --release -o whisper_blood || die "the build failed"
mkdir -p "$(dirname "$output")"
mv -f whisper_blood "$output"
echo "Built $output"

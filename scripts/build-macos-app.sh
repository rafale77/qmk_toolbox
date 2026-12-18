#!/usr/bin/env bash
#
# build-macos-app.sh — build the QMK Toolbox macOS app with xcodebuild.
#
# The result lands in:
#   macos/build/Release/QMK Toolbox.app
#
# Usage:
#   scripts/build-macos-app.sh [--with-flashutils] [--clean] [--arch ARCH] [-c <config>]
#
# Options:
#   --with-flashutils   rebuild + stage the flash tools first
#                       (arm64: scripts/build-flashutils-arm64.sh,
#                        x86_64: scripts/build-flashutils-x86_64.sh)
#   --clean             wipe the build dir before building
#   --arch ARCH         target architecture: arm64 (default) or x86_64.
#                       The x86_64 build mirrors the arm64 one; before
#                       building it copies the x86_64 toolset from
#                       Resources-x86_64/ over the arm64 tools in Resources/,
#                       because the Xcode project's CopyFiles / Embed
#                       Libraries phases read the toolset from there.
#   -c, --config NAME   build configuration (default: Release)
#
# Environment:
#   FLASHUTILS_BUILD_DIR   passed through to build-flashutils-*.sh
#   FORCE=1                passed through (rebuild flash tools even if
#                          outputs already exist; only with --with-flashutils)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="$REPO_ROOT/macos/QMK Toolbox.xcodeproj"
TARGET="QMK Toolbox"
BUILD_DIR="$REPO_ROOT/macos/build"
RES="$REPO_ROOT/macos/QMK Toolbox/Resources"
RES_X64="$REPO_ROOT/macos/QMK Toolbox/Resources-x86_64"
CONFIGURATION="Release"
ARCH="arm64"

WITH_FLASHUTILS=0
DO_CLEAN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --with-flashutils) WITH_FLASHUTILS=1; shift ;;
    --clean)           DO_CLEAN=1; shift ;;
    --arch)
      ARCH="${2:-}"
      case "$ARCH" in
        arm64|x86_64) shift 2 ;;
        *) echo "error: --arch must be arm64 or x86_64 (got '${ARCH:-}')" >&2; exit 1 ;;
      esac ;;
    -c|--config)       CONFIGURATION="$2"; shift 2 ;;
    -h|--help)         sed -n '2,28p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$1' (try --help)" >&2; exit 1 ;;
  esac
done

if [[ ! -d "$PROJECT" ]]; then
  echo "error: Xcode project not found at: $PROJECT" >&2
  exit 1
fi

if [[ $DO_CLEAN -eq 1 ]]; then
  echo "==> Cleaning $BUILD_DIR"
  rm -rf "$BUILD_DIR"
fi

if [[ $WITH_FLASHUTILS -eq 1 ]]; then
  if [[ "$ARCH" == "x86_64" ]]; then
    echo "==> Rebuilding x86_64 flash tools"
    "$SCRIPT_DIR/build-flashutils-x86_64.sh"
  else
    echo "==> Rebuilding arm64 flash tools"
    "$SCRIPT_DIR/build-flashutils-arm64.sh"
  fi
fi

if [[ "$ARCH" == "x86_64" ]]; then
  [[ -d "$RES_X64" ]] || {
    echo "error: $RES_X64 not found." >&2
    echo "       Run scripts/build-flashutils-x86_64.sh (or pass --with-flashutils) first." >&2
    exit 1
  }
  echo "==> Staging x86_64 flash tools into Resources/"
  cp -f "$RES_X64"/* "$RES/"
fi

# Warn if Resources/ still holds a toolset that doesn't match --arch — e.g.
# left over from an --arch x86_64 build. The app itself links nothing from
# there (the bundled tools do), so a mismatch only shows up at flash time.
if [[ -f "$RES/avrdude" ]]; then
  RES_ARCH="$(lipo -info "$RES/avrdude" 2>/dev/null | sed 's/.*architecture: //' || true)"
  if [[ "$RES_ARCH" != "$ARCH" && -n "$RES_ARCH" ]]; then
    echo "warning: Resources/ tools are $RES_ARCH, building for $ARCH." >&2
    echo "         restore with: git checkout -- \"macos/QMK Toolbox/Resources\"" >&2
  fi
fi

echo "==> Building $TARGET ($CONFIGURATION, $ARCH)"
if [[ "$ARCH" == "x86_64" ]]; then
  xcodebuild \
    -project "$PROJECT" \
    -target "$TARGET" \
    -configuration "$CONFIGURATION" \
    ARCHS=x86_64 \
    ONLY_ACTIVE_ARCH=NO \
    build
else
  xcodebuild \
    -project "$PROJECT" \
    -target "$TARGET" \
    -configuration "$CONFIGURATION" \
    build
fi

APP="$BUILD_DIR/$CONFIGURATION/$TARGET.app"
if [[ -d "$APP" ]]; then
  SIZE="$(du -sh "$APP" | cut -f1)"
  echo ""
  echo "==> Build succeeded"
  echo "    App:    $APP ($SIZE)"
  echo "    Arch:   $(lipo -info "$APP/Contents/MacOS/$TARGET" 2>/dev/null | sed 's/.*architecture: //' || echo '?')"
  [[ -d "$BUILD_DIR/$CONFIGURATION/$TARGET.app.dSYM" ]] && \
    echo "    dSYM:   $BUILD_DIR/$CONFIGURATION/$TARGET.app.dSYM"
  if [[ "$ARCH" == "x86_64" ]]; then
    echo ""
    echo "    Note: Resources/ now holds the x86_64 toolset."
    echo "          Restore the arm64 tools with:"
    echo "            git checkout -- \"macos/QMK Toolbox/Resources\""
  fi
else
  echo "error: xcodebuild reported success but $APP does not exist" >&2
  exit 1
fi
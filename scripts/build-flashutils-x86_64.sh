#!/usr/bin/env bash
#
# build-flashutils-x86_64.sh — build the Intel (x86_64) flash tools and their
# support dylibs, then stage them into macos/QMK Toolbox/Resources-x86_64 so
# the x86_64 app build has a native toolset (mirrors
# scripts/build-flashutils-arm64.sh, which does the same for Apple Silicon).
#
# The x86_64 app build (scripts/build-macos-app.sh --arch x86_64) copies this
# set over the arm64 tools in Resources/ before invoking xcodebuild, because
# the Xcode project's CopyFiles / Embed Libraries phases read from Resources/.
#
# This replicates the arm64 bundle layout with x86_64 binaries:
#
#   Contents/Frameworks/  libusb-1.0.0.dylib  libusb-0.1.4.dylib
#                         (install names rewritten to
#                          @executable_path/../Frameworks/<name>)
#   Contents/Resources/   avrdude (v8.3, slim — FTDI/HIDAPI backends and
#                         the avrintel/urbootlist databases off, which is
#                         all the app needs: usbasp, usbtiny, avr109,
#                         avrisp), dfu-programmer (v1.1.0),
#                         dfu-util (0.11), bootloadHID (2012-12-08),
#                         wb32-dfu-updater_cli, picotool (2.3.1) — built
#                         here, dynamically linked against the dylibs above
#                        teensy_loader_cli, hid_bootloader_cli — built here
#                        from the qmk_flashutils-pinned sources via Apple's
#                        IOKit HID manager (zero external dependencies)
#                        mdloader — taken from the official qmk_flashutils
#                        macosX64 release (zero external dependencies)
#
# The dylib/tool file names are kept identical to the arm64/x86_64 originals
# so the Xcode project (Embed Libraries + CopyFiles phases) needs no changes.
#
# Requirements (Homebrew):  cmake autoconf automake libtool pkgconf bison
#
# Usage:
#   scripts/build-flashutils-x86_64.sh [target ...]
#
# Targets (default: all):
#   libusb usbcompat                   build + finalize the support dylibs
#   avrdude dfuprog dfuutil bootloadhid wb32 picotool
#   teensy hidboot                     build the tools
#   static                            fetch official x64 tools w/o deps
#   stage                             copy x86_64 binaries into
#                                     macos/QMK Toolbox/Resources-x86_64
#   strip                             strip debug symbols from staged binaries
#   sign                              ad-hoc codesign every staged binary
#   verify                            print arch/linkage/version of staged files
#
# Environment:
#   FLASHUTILS_BUILD_DIR   scratch dir (default: ~/Projects/flashutils-x86_64-build)
#   FORCE=1                rebuild even if outputs already exist
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
RES_X64="$REPO_ROOT/macos/QMK Toolbox/Resources-x86_64"

BUILD="${FLASHUTILS_BUILD_DIR:-$HOME/Projects/flashutils-x86_64-build}"
SRC="$BUILD/src"
STAGE="$BUILD/stage"
OUT="$BUILD/out"
BLD="$BUILD/build"
LOGS="$BUILD/logs"

# bison is keg-only in Homebrew; avrdude's CMake needs it (the system /usr/bin
# bison 2.3 is too old for its grammar).
export PATH="/opt/homebrew/opt/bison/bin:/opt/homebrew/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-12.0}"
export PKG_CONFIG_PATH="$STAGE/lib/pkgconfig"
# NOTE: deliberately no -arch flags in these exports. picotool configures
# some of its helpers through ExternalProject sub-builds that don't inherit
# CMAKE_OSX_ARCHITECTURES; with -arch x86_64 sitting in LDFLAGS, their
# compiler-probe links ended up requesting a universal binary
# ("-arch arm64 -arch x86_64") from host-arch-only objects and failed to
# configure. The autotools/Makefile builds that do need the cross flags get
# them per invocation below instead. (Executing the x86_64 test binaries the
# configure scripts run needs Rosetta 2, which macOS provides.)
export CFLAGS="${CFLAGS:-} -I$STAGE/include"
export LDFLAGS="${LDFLAGS:-} -L$STAGE/lib"

# CMake 4 rejects projects declaring < 3.5; several upstreams still do.
POLICY="-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
ARCH_FLAGS="-DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET=$MACOSX_DEPLOYMENT_TARGET"
JOBS="$(sysctl -n hw.ncpu)"

# qmk_flashutils release used for the dependency-free static tools.
FLASHUTILS_TAG="${FLASHUTILS_TAG:-20260711}"

DYNAMIC_TOOLS=(avrdude dfu-programmer dfu-util bootloadHID wb32-dfu-updater_cli picotool teensy_loader_cli hid_bootloader_cli)
STATIC_TOOLS=(mdloader)
DYLIBS=(libusb-1.0.0.dylib libusb-0.1.4.dylib)

log() { echo "==> $*" >&2; }
die() { echo "error: $*" >&2; exit 1; }

mkdir -p "$SRC" "$STAGE/lib" "$OUT" "$BLD" "$LOGS"

# Run a build step with output captured to a log file; die with a tail on failure.
logged() {
	local name="$1"; shift
	log "$name (log: $LOGS/$name.log)"
	if "$@" >"$LOGS/$name.log" 2>&1; then
		return 0
	fi
	tail -30 "$LOGS/$name.log" >&2
	die "$name failed (see $LOGS/$name.log)"
}

git_clone() {
	local url="$1" dir="$2" tag="${3:-}"
	if [[ -d "$SRC/$dir/.git" && "${FORCE:-}" != "1" ]]; then
		log "source $dir already present, skipping clone"
		return
	fi
	rm -rf "$SRC/$dir"
	if [[ -n "$tag" ]]; then
		git clone --depth 1 --branch "$tag" "$url" "$SRC/$dir"
	else
		git clone --depth 1 "$url" "$SRC/$dir"
	fi
}

# Clone a repo pinned to an exact commit (qmk_flashutils .repos submodules).
git_clone_sha() {
	local url="$1" dir="$2" sha="$3"
	if [[ -d "$SRC/$dir/.git" && "${FORCE:-}" != "1" ]]; then
		log "source $dir already present, skipping clone"
		return
	fi
	rm -rf "$SRC/$dir"
	mkdir -p "$SRC/$dir"
	git -C "$SRC/$dir" init -q
	git -C "$SRC/$dir" remote add origin "$url"
	git -C "$SRC/$dir" fetch --depth 1 origin "$sha"
	git -C "$SRC/$dir" checkout -q FETCH_HEAD
}

fetch() {
	local url="$1" dest="$2"
	[[ -f "$dest" && "${FORCE:-}" != "1" ]] && return
	log "fetching $url"
	curl -fsSL --retry 3 -o "$dest" "$url"
}

# Finalize a freshly built dylib: give it the bundle-relative install name the
# tools expect, then publish it under its final (0.3.4-era) file name plus a
# symlink under the canonical upstream name.
finalize_dylib() {
	local built="$1" final_name="$2" link_name="$3"
	[[ -f "$built" ]] || die "expected dylib not found: $built"
	cp -f "$built" "$OUT/$final_name"
	install_name_tool -id "@executable_path/../Frameworks/$final_name" "$OUT/$final_name"
	cp -f "$OUT/$final_name" "$STAGE/lib/$final_name"
	ln -sf "$final_name" "$STAGE/lib/$link_name"
	log "finalized $final_name (link: $link_name)"
}

# ---------------------------------------------------------------- dylibs ----

build_libusb() {
	git_clone https://github.com/libusb/libusb libusb v1.0.30
	if [[ -f "$OUT/libusb-1.0.0.dylib" && "${FORCE:-}" != "1" ]]; then
		log "libusb already built, skipping"
	else
		# libusb is autotools-based.
		[[ -f "$SRC/libusb/configure" ]] ||
			logged libusb-autoreconf sh -c "cd '$SRC/libusb' && autoreconf -i"
		logged libusb-configure env CFLAGS="$CFLAGS -arch x86_64" LDFLAGS="$LDFLAGS -arch x86_64" \
			sh -c "cd '$SRC/libusb' && ./configure --prefix='$STAGE' --disable-static"
		logged libusb-make make -C "$SRC/libusb" -j"$JOBS"
		logged libusb-install make -C "$SRC/libusb" install
		finalize_dylib "$(find "$SRC/libusb" -name 'libusb-1.0*.dylib' -type f | head -1)" \
			libusb-1.0.0.dylib libusb-1.0.dylib
	fi
}

build_usbcompat() {
	git_clone https://github.com/libusb/libusb-compat-0.1 libusb-compat
	if [[ -f "$OUT/libusb-0.1.4.dylib" && "${FORCE:-}" != "1" ]]; then
		log "libusb-compat already built, skipping"
	else
		[[ -f "$SRC/libusb-compat/configure" ]] ||
			logged usbcompat-autoreconf sh -c "cd '$SRC/libusb-compat' && autoreconf -i"
		logged usbcompat-configure env CFLAGS="$CFLAGS -arch x86_64" LDFLAGS="$LDFLAGS -arch x86_64" \
			sh -c "cd '$SRC/libusb-compat' && ./configure --prefix='$STAGE' --disable-static"
		logged usbcompat-make make -C "$SRC/libusb-compat" -j"$JOBS"
		logged usbcompat-install make -C "$SRC/libusb-compat" install
		finalize_dylib "$(find "$SRC/libusb-compat" -path '*/.libs/*' -name 'libusb-0.1*.dylib' -type f | head -1)" \
			libusb-0.1.4.dylib libusb-0.1.dylib
	fi
}

# ----------------------------------------------------------------- tools ----

build_avrdude() {
	git_clone https://github.com/avrdudes/avrdude avrdude v8.3
	if [[ -f "$OUT/avrdude" && "${FORCE:-}" != "1" ]]; then
		log "avrdude already built, skipping"
	else
		# Pre-seed the HAVE_* cache entries so avrdude links the staged dylibs
		# instead of hunting for static archives. The FTDI/HIDAPI backends are
		# switched off — the app only uses usbasp/usbtiny/avr109/avrisp, which
		# all go through libusb(-compat) — so the bundle no longer ships the
		# libftdi1 and libhidapi dylibs.
		# The cache must be fresh: a previous configure can have these pinned
		# to dylib paths, and find_library would otherwise re-enable them.
		rm -rf "$BLD/avrdude"
		# Excise the two auto-generated databases the app never touches:
		#   avrintel.c   — AVRINTEL/urclock part database (~1.5MB of compiled
		#                  read-only data on 7.3, more on 8.x)
		#   urbootlist.c — urboot bootloader templates (~5.7MB on 8.x x86_64)
		# The app only uses usbasp/usbtiny/avr109/avrisp; the stubs provide
		# the only symbols the rest of avrdude references (audited with nm
		# over every object file). Idempotent: re-copying and re-sedding an
		# already-patched tree is a no-op.
		cp -f "$SCRIPT_DIR/avrdude-avrintel-stub.c" "$SRC/avrdude/src/avrintel.c"
		cp -f "$SCRIPT_DIR/avrdude-urbootlist-stub.c" "$SRC/avrdude/src/urbootlist.c"
		sed -i '' 's/extern const Avrintel uP_table\[431\];/extern const Avrintel uP_table[1];/' "$SRC/avrdude/src/libavrdude-avrintel.h"
		logged avrdude-cmake cmake -S "$SRC/avrdude" -B "$BLD/avrdude" $POLICY \
			-DCMAKE_BUILD_TYPE=MinSizeRel $ARCH_FLAGS \
			-DCMAKE_PREFIX_PATH="$STAGE" \
			-DCMAKE_C_FLAGS="-I$STAGE/include -I$STAGE/include/libusb-1.0" \
			-DCMAKE_EXE_LINKER_FLAGS="-L$STAGE/lib" \
			-DCMAKE_REQUIRED_INCLUDES="$STAGE/include;$STAGE/include/libusb-1.0" \
			-DUSE_STATIC_LIBS=OFF \
			-DHAVE_LIBUSB="$STAGE/lib/libusb-0.1.4.dylib" \
			-DHAVE_LIBUSB_1_0="$STAGE/lib/libusb-1.0.0.dylib" \
			-DHAVE_LIBHIDAPI=OFF \
			-DHAVE_LIBFTDI=OFF \
			-DHAVE_LIBFTDI1=OFF
		logged avrdude-make cmake --build "$BLD/avrdude" -- -j"$JOBS"
		local bin
		bin="$(find "$BLD/avrdude" -name avrdude -type f -perm +111 | head -1)"
		[[ -n "$bin" ]] || die "avrdude binary not found"
		cp -f "$bin" "$OUT/avrdude"
		log "built $OUT/avrdude"
	fi
}

build_dfuprog() {
	# Use the release tarball: the git tree lacks ChangeLog etc., which makes
	# automake fail during autoreconf.
	local tar="$SRC/dfu-programmer-1.1.0.tar.gz"
	fetch "https://github.com/dfu-programmer/dfu-programmer/releases/download/v1.1.0/dfu-programmer-1.1.0.tar.gz" "$tar"
	if [[ -f "$OUT/dfu-programmer" && "${FORCE:-}" != "1" ]]; then
		log "dfu-programmer already built, skipping"
	else
		rm -rf "$SRC/dfu-programmer-1.1.0"
		tar xzf "$tar" -C "$SRC"
		logged dfuprog-configure env CFLAGS="$CFLAGS -arch x86_64" LDFLAGS="$LDFLAGS -arch x86_64" \
			sh -c "cd '$SRC/dfu-programmer-1.1.0' && ./configure --prefix='$BUILD/prefix-dfuprog'"
		logged dfuprog-make make -C "$SRC/dfu-programmer-1.1.0" -j"$JOBS"
		local bin
		bin="$(find "$SRC/dfu-programmer-1.1.0" -name 'dfu-programmer' -type f -perm +111 | head -1)"
		[[ -n "$bin" ]] || die "dfu-programmer binary not found"
		cp -f "$bin" "$OUT/dfu-programmer"
		log "built $OUT/dfu-programmer"
	fi
}

build_dfuutil() {
	local tar="$SRC/dfu-util-0.11.tar.gz"
	fetch "https://downloads.sourceforge.net/project/dfu-util/dfu-util-0.11.tar.gz" "$tar"
	if [[ -f "$OUT/dfu-util" && "${FORCE:-}" != "1" ]]; then
		log "dfu-util already built, skipping"
	else
		rm -rf "$SRC/dfu-util-0.11"
		tar xzf "$tar" -C "$SRC"
		logged dfuutil-configure env CFLAGS="$CFLAGS -arch x86_64" LDFLAGS="$LDFLAGS -arch x86_64" \
			sh -c "cd '$SRC/dfu-util-0.11' && ./configure --prefix='$BUILD/prefix-dfuutil'"
		logged dfuutil-make make -C "$SRC/dfu-util-0.11" -j"$JOBS"
		local bin
		bin="$(find "$SRC/dfu-util-0.11" -name 'dfu-util' -type f -perm +111 | head -1)"
		[[ -n "$bin" ]] || die "dfu-util binary not found"
		cp -f "$bin" "$OUT/dfu-util"
		log "built $OUT/dfu-util"
	fi
}

build_bootloadhid() {
	# Source tarball committed in the qmk_flashutils repo (.repos/).
	fetch "https://raw.githubusercontent.com/qmk/qmk_flashutils/main/.repos/bootloadHID.2012-12-08.tar.gz" \
		"$SRC/bootloadHID.2012-12-08.tar.gz"
	if [[ -f "$OUT/bootloadHID" && "${FORCE:-}" != "1" ]]; then
		log "bootloadHID already built, skipping"
	else
		rm -rf "$SRC/bootloadHID"
		mkdir -p "$SRC/bootloadHID"
		tar xzf "$SRC/bootloadHID.2012-12-08.tar.gz" -C "$SRC/bootloadHID" --strip-components=1
		# 2006-era Makefile: override the libusb-config-derived variables and
		# silence modern-clang pedantry (implicit declarations, -fcommon).
		logged bootloadhid-make make -C "$SRC/bootloadHID/commandline" \
			CFLAGS="-O2 -Wall -fcommon -Wno-implicit-function-declaration -Wno-implicit-int -arch x86_64 -I$STAGE/include" \
			USBFLAGS="" \
			USBLIBS="-L$STAGE/lib -lusb-0.1.4"
		[[ -f "$SRC/bootloadHID/commandline/bootloadHID" ]] || die "bootloadHID binary not found"
		cp -f "$SRC/bootloadHID/commandline/bootloadHID" "$OUT/bootloadHID"
		log "built $OUT/bootloadHID"
	fi
}

build_wb32() {
	git_clone https://github.com/WestberryTech/wb32-dfu-updater wb32-dfu-updater
	if [[ -f "$OUT/wb32-dfu-updater_cli" && "${FORCE:-}" != "1" ]]; then
		log "wb32-dfu-updater_cli already built, skipping"
	else
		# find_path locates libusb-1.0/libusb.h under CMAKE_PREFIX_PATH and
		# appends /libusb-1.0 itself; don't preseed the plural cache vars.
		# Always start from a clean build dir — a stale cache can pin
		# LIBUSB_INCLUDE_DIR as NOTFOUND.
		rm -rf "$BLD/wb32"
		logged wb32-cmake cmake -S "$SRC/wb32-dfu-updater" -B "$BLD/wb32" $POLICY \
			-DCMAKE_BUILD_TYPE=MinSizeRel $ARCH_FLAGS \
			-DCMAKE_PREFIX_PATH="$STAGE" \
			-DLIBUSB_LIBRARIES="$STAGE/lib/libusb-1.0.0.dylib"
		logged wb32-make cmake --build "$BLD/wb32" -- -j"$JOBS"
		local bin
		# building_output.cmake redirects outputs into the source tree.
		bin="$(find "$SRC/wb32-dfu-updater/bin" "$BLD/wb32" -name 'wb32-dfu-updater_cli' -type f -perm +111 2>/dev/null | head -1)"
		[[ -n "$bin" ]] || die "wb32-dfu-updater_cli binary not found"
		cp -f "$bin" "$OUT/wb32-dfu-updater_cli"
		log "built $OUT/wb32-dfu-updater_cli"
	fi
}

build_picotool() {
	git_clone https://github.com/raspberrypi/picotool picotool 2.3.1
	git_clone https://github.com/raspberrypi/pico-sdk pico-sdk 2.3.1
	if [[ -f "$OUT/picotool" && "${FORCE:-}" != "1" ]]; then
		log "picotool already built, skipping"
	else
		# USE_PRECOMPILED=ON copies the .elf files committed in the picotool
		# repo instead of cross-compiling them with an ARM toolchain; the
		# pico-sdk is only needed for headers, so no submodules either.
		rm -rf "$BLD/picotool"
		logged picotool-cmake cmake -S "$SRC/picotool" -B "$BLD/picotool" $POLICY \
			-DCMAKE_BUILD_TYPE=MinSizeRel $ARCH_FLAGS \
			-DPICO_SDK_PATH="$SRC/pico-sdk" \
			-DUSE_PRECOMPILED=ON \
			-DPICOTOOL_NO_LIBUSB=OFF \
			-DBUILD_SHARED_LIBS=OFF \
			-DCMAKE_INSTALL_PREFIX="$STAGE" \
			-DCMAKE_PREFIX_PATH="$STAGE" \
			-DLIBUSB_INCLUDE_DIR="$STAGE/include/libusb-1.0" \
			-DLIBUSB_LIBRARIES="$STAGE/lib/libusb-1.0.0.dylib"
		logged picotool-make cmake --build "$BLD/picotool" --target install -- -j"$JOBS"
		local bin
		bin="$(find "$STAGE/bin" "$BLD/picotool" -name picotool -type f -perm +111 2>/dev/null | head -1)"
		[[ -n "$bin" ]] || die "picotool binary not found"
		cp -f "$bin" "$OUT/picotool"
		log "built $OUT/picotool"
	fi
}

build_teensy() {
	# qmk_flashutils pins this exact commit in .repos/teensyloader.
	git_clone_sha https://github.com/PaulStoffregen/teensy_loader_cli teensyloader 03fca4156c244c7ad36bd368cf6e24531dbd566a
	if [[ -f "$OUT/teensy_loader_cli" && "${FORCE:-}" != "1" ]]; then
		log "teensy_loader_cli already built, skipping"
	else
		# The native macOS build talks to HalfKay devices through Apple's IOKit
		# HID manager — no external dylib dependencies. -arch x86_64 goes on
		# the make command line: the global CFLAGS export must stay arch-free
		# (see the note above), and the Makefile's CFLAGS ?= would otherwise
		# take the env value and build for the host arch.
		logged teensy-make make -C "$SRC/teensyloader" OS=MACOSX CFLAGS="$CFLAGS -arch x86_64"
		cp -f "$SRC/teensyloader/teensy_loader_cli" "$OUT/teensy_loader_cli"
		log "built $OUT/teensy_loader_cli"
	fi
}

build_hidboot() {
	# qmk_flashutils pins this exact LUFA commit in .repos/hid_bootloader_cli.
	git_clone_sha https://github.com/abcminiuser/lufa lufa 90d65ba059d91078a34b9c26c8772ee14b556a13
	if [[ -f "$OUT/hid_bootloader_cli" && "${FORCE:-}" != "1" ]]; then
		log "hid_bootloader_cli already built, skipping"
	else
		# Same IOKit-based macOS build as teensy_loader_cli (and the same
		# command-line -arch x86_64 — see the note in build_teensy).
		logged hidboot-make make -C "$SRC/lufa/Bootloaders/HID/HostLoaderApp" OS=MACOSX CFLAGS="$CFLAGS -arch x86_64"
		cp -f "$SRC/lufa/Bootloaders/HID/HostLoaderApp/hid_bootloader_cli" "$OUT/hid_bootloader_cli"
		log "built $OUT/hid_bootloader_cli"
	fi
}

build_static() {
	local tar="$SRC/qmk_flashutils-${FLASHUTILS_TAG}-macosX64.tar.zst"
	fetch "https://github.com/qmk/qmk_flashutils/releases/download/${FLASHUTILS_TAG}/qmk_flashutils-${FLASHUTILS_TAG}-macosX64.tar.zst" "$tar"
	if [[ ! -d "$SRC/fu-x64" || "${FORCE:-}" == "1" ]]; then
		rm -rf "$SRC/fu-x64"
		mkdir -p "$SRC/fu-x64"
		tar --zstd -xf "$tar" -C "$SRC/fu-x64"
	fi
	for t in "${STATIC_TOOLS[@]}"; do
		[[ -f "$SRC/fu-x64/$t" ]] || die "official tool missing from archive: $t"
		cp -f "$SRC/fu-x64/$t" "$OUT/$t"
	done
	log "copied official x64 tools: ${STATIC_TOOLS[*]}"
}

# ------------------------------------------------------------- stage etc ----

stage() {
	local f missing=0
	for f in "${DYNAMIC_TOOLS[@]}" "${STATIC_TOOLS[@]}" "${DYLIBS[@]}"; do
		[[ -f "$OUT/$f" ]] || { echo "missing build output: $f" >&2; missing=1; }
	done
	[[ "$missing" == "0" ]] || die "run the remaining build targets first"
	mkdir -p "$RES_X64"
	for f in "${DYNAMIC_TOOLS[@]}" "${STATIC_TOOLS[@]}" "${DYLIBS[@]}"; do
		cp -f "$OUT/$f" "$RES_X64/$f"
	done
	log "staged ${#DYNAMIC_TOOLS[@]} tools + ${#STATIC_TOOLS[@]} static tools + ${#DYLIBS[@]} dylibs into $(basename "$RES_X64")/"
}

# Remove debug symbols and unneeded sections from every staged binary.
# Run after stage and before sign: stripping invalidates signatures.
strip_binaries() {
	local f
	for f in "${DYNAMIC_TOOLS[@]}" "${STATIC_TOOLS[@]}" "${DYLIBS[@]}"; do
		strip -S -x "$RES_X64/$f"
	done
	log "stripped all staged binaries"
}

sign() {
	local f
	for f in "${DYNAMIC_TOOLS[@]}" "${STATIC_TOOLS[@]}" "${DYLIBS[@]}"; do
		codesign --force --sign - "$RES_X64/$f"
	done
	log "ad-hoc signed all staged binaries"
}

verify() {
	local f
	for f in "${DYNAMIC_TOOLS[@]}" "${STATIC_TOOLS[@]}" "${DYLIBS[@]}"; do
		printf '%-24s %s\n' "$f" "$(lipo -info "$RES_X64/$f" 2>/dev/null | sed 's/.*architecture: //')"
	done
	echo
	for f in "${DYNAMIC_TOOLS[@]}"; do
		echo "== $f"
		otool -L "$RES_X64/$f" | tail -n +2 | grep -v "/usr/lib\|/System/Library" | sed 's/^/   /'
	done
}

main() {
	local targets=("$@")
	[[ ${#targets[@]} -gt 0 ]] || targets=(libusb usbcompat avrdude dfuprog dfuutil bootloadhid wb32 picotool teensy hidboot static stage strip sign verify)
	for t in "${targets[@]}"; do
		case "$t" in
		libusb) build_libusb ;;
		usbcompat) build_usbcompat ;;
		avrdude) build_avrdude ;;
		dfuprog) build_dfuprog ;;
		dfuutil) build_dfuutil ;;
		bootloadhid) build_bootloadhid ;;
		wb32) build_wb32 ;;
		picotool) build_picotool ;;
		teensy) build_teensy ;;
		hidboot) build_hidboot ;;
		static) build_static ;;
		stage) stage ;;
		strip) strip_binaries ;;
		sign) sign ;;
		verify) verify ;;
		all) main libusb usbcompat avrdude dfuprog dfuutil bootloadhid wb32 picotool teensy hidboot static stage strip sign verify; exit 0 ;;
		*) die "unknown target: $t" ;;
		esac
	done
}

main "$@"
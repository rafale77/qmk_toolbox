# QMK Toolbox

[![Latest Release](https://img.shields.io/github/v/release/qmk/qmk_toolbox?color=3D87CE&label=Latest&sort=semver&style=for-the-badge)](https://github.com/qmk/qmk_toolbox/releases/latest)
[![GitHub Workflow Status](https://img.shields.io/github/actions/workflow/status/qmk/qmk_toolbox/build.yml?logo=github&style=for-the-badge)](https://github.com/qmk/qmk_toolbox/actions?query=workflow%3ACI+branch%3Amaster)
[![Discord](https://img.shields.io/discord/440868230475677696.svg?logo=discord&logoColor=white&color=7289DA&style=for-the-badge)](https://discord.gg/qmk)

This is a collection of flashing tools packaged into one app. It supports auto-detection and auto-flashing of firmware to keyboards.

|Windows|macOS|
|-------|-----|
|[![Windows](https://i.imgur.com/jHaX9bV.png)](https://i.imgur.com/jHaX9bV.png)|[![macOS](https://i.imgur.com/8hZEfDD.png)](https://i.imgur.com/8hZEfDD.png)|

## Flashing

QMK Toolbox supports the following bootloaders:

 - ARM DFU (APM32, Kiibohd, STM32, STM32duino) via [dfu-util](http://dfu-util.sourceforge.net/)
 - Atmel/LUFA/QMK DFU via [dfu-programmer](http://dfu-programmer.github.io/)
 - Atmel SAM-BA (Massdrop) via [Massdrop Loader](https://github.com/massdrop/mdloader)
 - BootloadHID (Atmel, PS2AVRGB) via [bootloadHID](https://www.obdev.at/products/vusb/bootloadhid.html)
 - Caterina (Arduino, Pro Micro) via [avrdude](http://nongnu.org/avrdude/)
 - HalfKay (Teensy, Ergodox EZ) via [Teensy Loader](https://pjrc.com/teensy/loader_cli.html)
 - LUFA/QMK HID via [hid_bootloader_cli](https://github.com/abcminiuser/lufa)
 - WB32 DFU (WB32) via [wb32-dfu-updater_cli](https://github.com/WestberryTech/wb32-dfu-updater)
 - LUFA Mass Storage
 - RP2040/RP2350 (Raspberry Pi Pico) via [picotool](https://github.com/raspberrypi/picotool)

And the following ISP flashers:

 - AVRISP (Arduino ISP)
 - USBasp (AVR ISP)
 - USBTiny (AVR Pocket)

If there's an interest in any others, they can be added if their commands are known.

## HID Console

The Toolbox also listens to HID messages on usage page `0xFF31` and usage `0x0074`, compatible with PJRC's [`hid_listen`](https://www.pjrc.com/teensy/hid_listen.html).

If you have `CONSOLE_ENABLE = yes` in your keyboard's `rules.mk`, you can print messages with `xprintf()`, useful for debugging:

![Hello world from Console](https://i.imgur.com/bY8l233.png)

See the [QMK Docs](https://docs.qmk.fm/#/newbs_testing_debugging?id=debugging) for more information.

## Installation

### System Requirements

* macOS 12 (Monterey) or higher
* Windows 10 May 2020 Update (20H1) or higher

### Dependencies

When using the QMK Toolbox on Windows, it will prompt at first run to install the necessary drivers.

If you run into any issues with "Device not found" when flashing, then you may need to use [Zadig](https://docs.qmk.fm/#/driver_installation_zadig) to fix the issue.

### Download

The [current version](https://github.com/qmk/qmk_toolbox/releases) of QMK Toolbox is **0.3.4**.

* **Windows:** [standalone](https://github.com/qmk/qmk_toolbox/releases/latest/download/qmk_toolbox.exe), [installer](https://github.com/qmk/qmk_toolbox/releases/latest/download/qmk_toolbox_install.exe)
* **macOS (Apple Silicon)**: [standalone](https://github.com/qmk/qmk_toolbox/releases/latest/download/QMK.Toolbox.app.zip), [installer](https://github.com/qmk/qmk_toolbox/releases/latest/download/QMK.Toolbox.pkg)
* **macOS (Intel)**: [standalone](https://github.com/qmk/qmk_toolbox/releases/latest/download/QMK.Toolbox.x64.app.zip), [installer](https://github.com/qmk/qmk_toolbox/releases/latest/download/QMK.Toolbox.x64.pkg)

For Homebrew users, it is also available as a Cask:

```sh
brew install qmk-toolbox
```

## Building (Apple Silicon)

The macOS app is built with Xcode:

```sh
xcodebuild -project "macos/QMK Toolbox.xcodeproj" -target "QMK Toolbox" -configuration Release build
```

The flash tools bundled under `macos/QMK Toolbox/Resources` were x86_64-only,
so flashing needed Rosetta on Apple Silicon. `scripts/build-flashutils-arm64.sh`
rebuilds them natively:

```sh
brew install cmake autoconf automake libtool pkgconf bison
scripts/build-flashutils-arm64.sh   # build, stage into Resources, ad-hoc sign
```

It builds avrdude 7.3, dfu-programmer 1.1.0, dfu-util 0.11, bootloadHID,
wb32-dfu-updater_cli and picotool 2.3.1 as arm64 binaries, dynamically linked
against bundled arm64 dylibs (libusb-1.0, libusb-0.1, libftdi1, libhidapi)
that the Xcode project embeds into `Contents/Frameworks`. mdloader,
teensy_loader_cli and hid_bootloader_cli have no external dependencies, so
they are taken from the official [qmk_flashutils](https://github.com/qmk/qmk_flashutils)
macosARM64 release. The x86_64 originals are backed up under
`~/Projects/flashutils-arm64-build/backup-x86_64` before being replaced.

## Building (Intel x64)

The x86_64 build mirrors the Apple Silicon one. `scripts/build-flashutils-x86_64.sh`
rebuilds the same flash tools as x86_64 binaries and stages them into
`macos/QMK Toolbox/Resources-x86_64`:

```sh
brew install cmake autoconf automake libtool pkgconf bison
scripts/build-flashutils-x86_64.sh   # build, stage into Resources-x86_64, ad-hoc sign
```

It cross-compiles on an Apple Silicon host (the autotools configure scripts
execute their test binaries through Rosetta 2). mdloader is taken from the
official qmk_flashutils macosX64 release; everything else is built from the
same pinned sources as the arm64 script.

Then build the app for x86_64:

```sh
scripts/build-macos-app.sh --arch x86_64
```

The Xcode project's CopyFiles / Embed Libraries phases read the toolset from
`Resources/`, so the script first copies `Resources-x86_64/*` over the arm64
tools there and builds with `ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO`. To switch the
working tree back to the arm64 toolset afterwards:

```sh
git checkout -- "macos/QMK Toolbox/Resources"
```

CI mirrors this end to end: `build_macos_x64` / `sign_macos_x64` build, sign,
notarize and publish `QMK.Toolbox.x64.app.zip` and `QMK.Toolbox.x64.pkg`
alongside the arm64 artifacts.

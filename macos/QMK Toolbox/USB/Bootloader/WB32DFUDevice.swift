import Foundation

class WB32DFUDevice: BootloaderDevice {
    override init(usbDevice: USBDevice) {
        super.init(usbDevice: usbDevice)
        name = "WB32 DFU"
        type = .wb32Dfu
        resettable = true
        readable = true
    }

    override func flash(_ mcu: String, file: String) {
        if file.lowercased().hasSuffix(".bin") {
            runProcess("wb32-dfu-updater_cli", args: ["--toolbox-mode", "--dfuse-address", "0x08000000", "--download", file])
        } else {
            runProcess("wb32-dfu-updater_cli", args: ["--toolbox-mode", "--download", file])
        }
    }

    override func reset(_ mcu: String) {
        runProcess("wb32-dfu-updater_cli", args: ["--reset"])
    }

    override func readFirmware(_ mcu: String, to file: String) {
        // An explicit upload size is required: wb32-dfu-updater otherwise
        // defaults to 0 and writes an empty file. 128 KiB covers any QMK
        // firmware; a chip with less flash makes the tool report a read
        // error. Note that on a read-protected chip the tool disables
        // protection (after a 30 s countdown) and the read fails; QMK
        // boards ship unprotected.
        runProcess("wb32-dfu-updater_cli", args: ["--upload", file, "--upload-size", "0x20000"])
    }
}

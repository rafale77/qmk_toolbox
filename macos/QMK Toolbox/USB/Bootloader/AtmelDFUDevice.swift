import Foundation

class AtmelDFUDevice: BootloaderDevice {
    override init(usbDevice: USBDevice) {
        super.init(usbDevice: usbDevice)
        if revisionBCD == 0x0936 {
            name = "QMK DFU"
            type = .qmkDfu
        } else {
            name = "Atmel DFU"
            type = .atmelDfu
        }
        eepromFlashable = true
        resettable = true
        readable = true
    }

    override var firmwareExtension: String { "hex" }

    override func flash(_ mcu: String, file: String) {
        runProcess("dfu-programmer", args: [mcu, "erase", "--force"])
        runProcess("dfu-programmer", args: [mcu, "flash", "--force", file])
        runProcess("dfu-programmer", args: [mcu, "reset"])
    }

    override func flashEEPROM(_ mcu: String, file: String) {
        if type == .atmelDfu {
            runProcess("dfu-programmer", args: [mcu, "erase", "--force"])
        }
        runProcess("dfu-programmer", args: [mcu, "flash", "--force", "--suppress-validation", "--eeprom", file])
        if type == .atmelDfu {
            print(message: "Please reflash device with firmware now", type: .bootloader)
        }
    }

    override func reset(_ mcu: String) {
        runProcess("dfu-programmer", args: [mcu, "reset"])
    }

    override func readFirmware(_ mcu: String, to file: String) {
        // dfu-programmer dumps Intel hex to stdout; capture it and save it
        // to a file. Only non-blank pages are dumped, so the result stays
        // compact and can be re-flashed with the Flash button.
        guard !mcu.isEmpty else {
            print(message: "Please select a microcontroller", type: .error)
            return
        }

        guard let data = runProcessCaptureOutput("dfu-programmer", args: [mcu, "read"]) else { return }

        do {
            try data.write(to: URL(fileURLWithPath: file))
            print(message: "Firmware saved to \(file)", type: .commandOutput)
        } catch let error {
            print(message: "Could not save file: \(error.localizedDescription)", type: .error)
        }
    }
}

import Foundation

class AtmelDFUDevice: BootloaderDevice, @unchecked Sendable {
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

    override func flash(_ mcu: String, file: String) -> Bool {
        guard runProcess("dfu-programmer", args: [mcu, "erase", "--force"]) else { return false }
        guard runProcess("dfu-programmer", args: [mcu, "flash", "--force", file]) else { return false }
        return runProcess("dfu-programmer", args: [mcu, "reset"])
    }

    override func flashEEPROM(_ mcu: String, file: String) -> Bool {
        if type == .atmelDfu {
            guard runProcess("dfu-programmer", args: [mcu, "erase", "--force"]) else { return false }
        }
        let succeeded = runProcess("dfu-programmer", args: [mcu, "flash", "--force", "--suppress-validation", "--eeprom", file])
        if type == .atmelDfu {
            print(message: "Please reflash device with firmware now", type: .bootloader)
        }
        return succeeded
    }

    override func reset(_ mcu: String) -> Bool {
        return runProcess("dfu-programmer", args: [mcu, "reset"])
    }

    override func readFirmware(_ mcu: String, to file: String) -> Bool {
        // dfu-programmer dumps Intel hex to stdout; capture it and save it
        // to a file. Only non-blank pages are dumped, so the result stays
        // compact and can be re-flashed with the Flash button.
        guard !mcu.isEmpty else {
            print(message: "Please select a microcontroller", type: .error)
            return false
        }

        guard let data = runProcessCaptureOutput("dfu-programmer", args: [mcu, "read"]) else { return false }

        do {
            try data.write(to: URL(fileURLWithPath: file))
            print(message: "Firmware saved to \(file)", type: .commandOutput)
            return true
        } catch let error {
            print(message: "Could not save file: \(error.localizedDescription)", type: .error)
            return false
        }
    }
}

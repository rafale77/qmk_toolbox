import Foundation

// dfu-util bootloaders that share the same invocation shape: APM32, STM32,
// GD32V and Kiibohd. They differ only in name, VID:PID, and whether flash
// is addressed with -s (Kiibohd takes none and resets with -e instead).
class DFUUtilDevice: BootloaderDevice, @unchecked Sendable {
    private let deviceID: String

    // The -s argument, e.g. "0x08000000:leave"; nil for bootloaders that
    // don't take one.
    private let flashAddress: String?

    init(usbDevice: USBDevice, name: String, type: BootloaderType, deviceID: String, flashAddress: String?) {
        self.deviceID = deviceID
        self.flashAddress = flashAddress
        super.init(usbDevice: usbDevice)
        self.name = name
        self.type = type
        resettable = true
        readable = true
    }

    private var baseArgs: [String] {
        var args = ["-a", "0", "-d", deviceID]
        if let flashAddress {
            args += ["-s", flashAddress]
        }
        return args
    }

    override func flash(_ mcu: String, file: String) -> Bool {
        guard file.lowercased().hasSuffix(".bin") else {
            print(message: "Only firmware files in .bin format can be flashed with dfu-util!", type: .error)
            return false
        }

        return runProcess("dfu-util", args: baseArgs + ["-D", file])
    }

    override func reset(_ mcu: String) -> Bool {
        if flashAddress != nil {
            return runProcess("dfu-util", args: baseArgs)
        }
        return runProcess("dfu-util", args: ["-a", "0", "-d", deviceID, "-e"])
    }

    override func readFirmware(_ mcu: String, to file: String) -> Bool {
        // Same invocation as flash, reading flash back instead of writing.
        // Fails on read-protected (RDP) chips, which is non-destructive.
        return runProcess("dfu-util", args: baseArgs + ["-U", file])
    }
}

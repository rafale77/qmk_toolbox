import Foundation

class HalfKayDevice: BootloaderDevice, @unchecked Sendable {
    override init(usbDevice: USBDevice) {
        super.init(usbDevice: usbDevice)
        name = "HalfKay"
        type = .halfKay
        resettable = true
    }

    override func flash(_ mcu: String, file: String) -> Bool {
        return runProcess("teensy_loader_cli", args: ["-mmcu=\(mcu)", file, "-v"])
    }

    override func reset(_ mcu: String) -> Bool {
        return runProcess("teensy_loader_cli", args: ["-mmcu=\(mcu)", "-bv"])
    }
}

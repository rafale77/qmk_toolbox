import Foundation

class STM32DuinoDevice: BootloaderDevice, @unchecked Sendable {
    override init(usbDevice: USBDevice) {
        super.init(usbDevice: usbDevice)
        name = "STM32Duino"
        type = .stm32duino
        readable = true
    }

    override func flash(_ mcu: String, file: String) -> Bool {
        guard file.lowercased().hasSuffix(".bin") else {
            print(message: "Only firmware files in .bin format can be flashed with dfu-util!", type: .error)
            return false
        }

        return runProcess("dfu-util", args: ["-a", "2", "-d", "1EAF:0003", "-R", "-D", file])
    }

    override func readFirmware(_ mcu: String, to file: String) -> Bool {
        // Same invocation as flash, reading flash back instead of writing.
        return runProcess("dfu-util", args: ["-a", "2", "-d", "1EAF:0003", "-R", "-U", file])
    }
}

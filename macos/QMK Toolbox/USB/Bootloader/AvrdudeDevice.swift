import Foundation

// avrdude-based bootloaders: USB programmers (usbasp, usbtiny) and
// serial-attached ones (avrisp, avr109/Caterina). They differ only in the
// -c programmer name and whether a serial port (-P) is needed.
class AvrdudeDevice: BootloaderDevice, @unchecked Sendable {
    private let programmer: String
    private let usesSerialPort: Bool
    private var serialPort: String?

    init(usbDevice: USBDevice, name: String, type: BootloaderType, programmer: String, usesSerialPort: Bool) {
        self.programmer = programmer
        self.usesSerialPort = usesSerialPort
        super.init(usbDevice: usbDevice)
        self.name = name
        self.type = type
        eepromFlashable = true
        if usesSerialPort {
            serialPort = discoverSerialPort()
        }
    }

    override func flash(_ mcu: String, file: String) -> Bool {
        runAvrdude(mcu, update: "flash:w:\(file):i")
    }

    override func flashEEPROM(_ mcu: String, file: String) -> Bool {
        runAvrdude(mcu, update: "eeprom:w:\(file):i")
    }

    private func runAvrdude(_ mcu: String, update: String) -> Bool {
        var args = ["-p", mcu, "-c", programmer, "-U", update]
        if usesSerialPort {
            guard let serialPort else {
                print(message: "No serial port found for \(name)", type: .error)
                return false
            }
            args += ["-P", serialPort]
        }
        args += ["-C", "avrdude.conf"]
        return runProcess("avrdude", args: args)
    }

    override var description: String {
        if let serialPort {
            return "\(super.description) [\(serialPort)]"
        }
        return super.description
    }
}

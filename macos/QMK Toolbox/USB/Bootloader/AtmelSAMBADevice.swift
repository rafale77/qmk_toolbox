import Foundation

class AtmelSAMBADevice: BootloaderDevice {
    private var serialPort: String?

    override init(usbDevice: USBDevice) {
        super.init(usbDevice: usbDevice)
        name = "Atmel SAM-BA"
        type = .atmelSamBa
        resettable = true
        readable = true
        while serialPort == nil {
            serialPort = findSerialPort()
        }
    }

    override func flash(_ mcu: String, file: String) {
        runProcess("mdloader", args: ["-p", serialPort!, "-D", file, "--restart"])
    }

    override func reset(_ mcu: String) {
        runProcess("mdloader", args: ["-p", serialPort!, "--restart"])
    }

    override func readFirmware(_ mcu: String, to file: String) {
        // Upload reads raw binary from the user program area. The Massdrop
        // chips all have 256 KiB of flash with the bootloader occupying the
        // first 16 KiB (per mdloader's documented example), so read the
        // remainder: 0x4000 + 0x3C000 = 0x40000, mdloader's flash size cap.
        runProcess("mdloader", args: ["-p", serialPort!, "-U", file, "-a", "0x4000", "-s", "0x3C000"])
    }

    override var description: String {
        "\(super.description) [\(serialPort!)]"
    }
}

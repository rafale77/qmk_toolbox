import Foundation

// Raspberry Pi RP2040/RP2350 in BOOTSEL mode, flashed with picotool
// (matching the 0.5.0 app's PicotoolDevice).
class PicotoolDevice: BootloaderDevice, @unchecked Sendable {
    override init(usbDevice: USBDevice) {
        super.init(usbDevice: usbDevice)
        switch productID {
        case 0x0003:
            name = "Picotool (RP2040)"
        case 0x000F:
            name = "Picotool (RP2350)"
        default:
            name = "Picotool"
        }
        type = .picotool
        resettable = true
        readable = true
    }

    override var firmwareExtension: String { "uf2" }

    override func flash(_ mcu: String, file: String) -> Bool {
        // picotool takes .uf2 or .bin, not .hex.
        guard ["uf2", "bin"].contains((file as NSString).pathExtension.lowercased()) else {
            print(message: "picotool requires .uf2 or .bin firmware", type: .error)
            return false
        }
        guard runProcess("picotool", args: ["load", file]) else { return false }
        return runProcess("picotool", args: ["reboot"])
    }

    override func reset(_ mcu: String) -> Bool {
        return runProcess("picotool", args: ["reboot"])
    }

    override func readFirmware(_ mcu: String, to file: String) -> Bool {
        // picotool save writes the installed program; the output type
        // follows the file extension (uf2 here), then reboot back into
        // the application.
        guard runProcess("picotool", args: ["save", file]) else { return false }
        return runProcess("picotool", args: ["reboot"])
    }
}
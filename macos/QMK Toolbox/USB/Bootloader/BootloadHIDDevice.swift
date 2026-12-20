import Foundation

class BootloadHIDDevice: BootloaderDevice, @unchecked Sendable {
    override init(usbDevice: USBDevice) {
        super.init(usbDevice: usbDevice)
        name = "BootloadHID"
        type = .bootloadHid
        resettable = true
    }

    override func flash(_ mcu: String, file: String) -> Bool {
        return runProcess("bootloadHID", args: ["-r", file])
    }

    override func reset(_ mcu: String) -> Bool {
        return runProcess("bootloadHID", args: ["-r"])
    }
}

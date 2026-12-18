import Foundation
import IOKit.serial

protocol BootloaderDeviceDelegate: AnyObject {
    func bootloaderDevice(_ device: BootloaderDevice, didReceiveCommandOutput data: String, type: MessageType)
}

class BootloaderDevice: USBDeviceProtocol, CustomStringConvertible {
    weak var delegate: BootloaderDeviceDelegate?

    let usbDevice: USBDevice

    var name: String = ""

    var type: BootloaderType = .none

    var eepromFlashable: Bool = false

    var resettable: Bool = false

    // Whether this bootloader can read the currently flashed firmware back
    // out of the device (see readFirmware).
    var readable: Bool = false

    // File extension for firmware read back from this bootloader; the
    // controller uses it to suggest and finalize the saved file name.
    var firmwareExtension: String { "bin" }

    var service: io_service_t {
        usbDevice.service
    }

    var manufacturer: String? {
        usbDevice.manufacturer
    }

    var product: String? {
        usbDevice.product
    }

    var vendorID: UInt16 {
        usbDevice.vendorID
    }

    var productID: UInt16 {
        usbDevice.productID
    }

    var revisionBCD: UInt16 {
        usbDevice.revisionBCD
    }

    init(usbDevice: USBDevice) {
        self.usbDevice = usbDevice
    }

    func flash(_ mcu: String, file: String) {}

    func flashEEPROM(_ mcu: String, file: String) {}

    func reset(_ mcu: String) {}

    // Reads the firmware currently flashed on the device and saves it to
    // 'file'. Only implemented for bootloaders whose protocol supports
    // reading flash back; gate on 'readable' before calling.
    func readFirmware(_ mcu: String, to file: String) {}

    func runProcess(_ command: String, args: [String]) {
        print(message: "\(command) \(args.joined(separator: " "))", type: .command)

        let task = Process()
        task.executableURL = Bundle.main.url(forResource: command, withExtension: nil)
        task.currentDirectoryURL = Bundle.main.resourceURL
        task.arguments = args

        let outPipe = Pipe()
        task.standardOutput = outPipe
        let outHandle = outPipe.fileHandleForReading
        outHandle.waitForDataInBackgroundAndNotify()
        let errPipe = Pipe()
        task.standardError = errPipe
        let errHandle = errPipe.fileHandleForReading
        errHandle.waitForDataInBackgroundAndNotify()

        var outObserver: NSObjectProtocol!
        outObserver = NotificationCenter.default.addObserver(forName: .NSFileHandleDataAvailable, object: outHandle, queue: nil) { notification -> Void in
            let data = outHandle.availableData

            guard data.count > 0 else {
                NotificationCenter.default.removeObserver(outObserver!)
                return
            }

            self.printOutput(String(decoding: data, as: UTF8.self))
            outHandle.waitForDataInBackgroundAndNotify()
        }

        var errObserver: NSObjectProtocol!
        errObserver = NotificationCenter.default.addObserver(forName: .NSFileHandleDataAvailable, object: errHandle, queue: nil) { notification -> Void in
            let data = errHandle.availableData

            guard data.count > 0 else {
                NotificationCenter.default.removeObserver(errObserver!)
                return
            }

            self.printErrorOutput(String(decoding: data, as: UTF8.self))
            errHandle.waitForDataInBackgroundAndNotify()
        }

        do {
            try task.run()
            task.waitUntilExit()
        } catch let error {
            print(message: error.localizedDescription, type: .error)
            return
        }
    }

    // Like runProcess, but returns the process's standard output as data
    // instead of logging it, for tools that dump firmware to stdout (e.g.
    // dfu-programmer read). Standard error is still streamed to the log.
    func runProcessCaptureOutput(_ command: String, args: [String]) -> Data? {
        print(message: "\(command) \(args.joined(separator: " "))", type: .command)

        let task = Process()
        task.executableURL = Bundle.main.url(forResource: command, withExtension: nil)
        task.currentDirectoryURL = Bundle.main.resourceURL
        task.arguments = args

        let outPipe = Pipe()
        task.standardOutput = outPipe
        let errPipe = Pipe()
        task.standardError = errPipe
        let errHandle = errPipe.fileHandleForReading
        errHandle.waitForDataInBackgroundAndNotify()

        var errObserver: NSObjectProtocol!
        errObserver = NotificationCenter.default.addObserver(forName: .NSFileHandleDataAvailable, object: errHandle, queue: nil) { notification -> Void in
            let data = errHandle.availableData

            guard data.count > 0 else {
                NotificationCenter.default.removeObserver(errObserver!)
                return
            }

            self.printErrorOutput(String(decoding: data, as: UTF8.self))
            errHandle.waitForDataInBackgroundAndNotify()
        }

        do {
            try task.run()
            // Blocks until the process closes stdout (i.e. exits), so the
            // captured data is complete when this returns.
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            NotificationCenter.default.removeObserver(errObserver!)
            return data
        } catch let error {
            print(message: error.localizedDescription, type: .error)
            return nil
        }
    }

    func printOutput(_ output: String) {
        print(message: output, type: .commandOutput)
    }

    func printErrorOutput(_ output: String) {
        print(message: output, type: .commandError)
    }

    func print(message: String, type: MessageType) {
        delegate?.bootloaderDevice(self, didReceiveCommandOutput: message, type: type)
    }

    var description: String {
        usbDevice.description
    }

    func findSerialPort() -> String? {
        let serialMatcher = IOServiceMatching(kIOSerialBSDServiceValue)
        var serialIterator: io_iterator_t = 0

        guard IOServiceGetMatchingServices(kIOMainPortDefault, serialMatcher, &serialIterator) == KERN_SUCCESS else { return nil }

        repeat {
            let port = IOIteratorNext(serialIterator)
            guard port != 0 else { break }

            let parentVendorID = usbDevice.vendorID(service: port)
            let parentProductID = usbDevice.productID(service: port)

            if parentVendorID == vendorID && parentProductID == productID {
                return usbDevice.stringProperty(kIOCalloutDeviceKey, service: port)
            }
        } while true

        return nil
    }
}

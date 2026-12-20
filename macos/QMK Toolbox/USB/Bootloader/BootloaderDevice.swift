import Foundation
import IOKit.serial

@MainActor
protocol BootloaderDeviceDelegate: AnyObject {
    func bootloaderDevice(_ device: BootloaderDevice, didReceiveCommandOutput data: String, type: MessageType)
}

// @unchecked Sendable: instances are effectively immutable after init
// (name/type/capability flags and the delegate are set once, on the main
// thread), which is what lets flash run on a background queue while
// output is forwarded to the main-actor delegate.
class BootloaderDevice: USBDeviceProtocol, CustomStringConvertible, @unchecked Sendable {
    // The delegate protocol is main-actor isolated; this device is used
    // from background queues while flashing, so the property itself must
    // stay nonisolated. Access is main-thread only: assigned by
    // USBListener (main actor) and called via print()'s main hop.
    nonisolated(unsafe) weak var delegate: BootloaderDeviceDelegate?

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

    // Each action returns whether it succeeded, so callers can report a
    // failed flash instead of claiming success unconditionally. The default
    // implementations are unimplemented, hence false.
    func flash(_ mcu: String, file: String) -> Bool { false }

    func flashEEPROM(_ mcu: String, file: String) -> Bool { false }

    func reset(_ mcu: String) -> Bool { false }

    // Reads the firmware currently flashed on the device and saves it to
    // 'file'. Only implemented for bootloaders whose protocol supports
    // reading flash back; gate on 'readable' before calling.
    func readFirmware(_ mcu: String, to file: String) -> Bool { false }

    // NotificationCenter's addObserver handler is @Sendable in Swift 6,
    // so the observer token can't be captured as a mutable local. A small
    // box holds it instead; at most one data-available event per handle
    // is ever in flight, so no extra synchronization is needed. The
    // handle itself is recovered from the notification, so the handler
    // captures only Sendable values.
    private final class ObserverTokenBox: @unchecked Sendable {
        var token: NSObjectProtocol?
    }

    private func observeHandle(_ handle: FileHandle, onData: @escaping @Sendable (Data) -> Void) -> NSObjectProtocol {
        let box = ObserverTokenBox()
        box.token = NotificationCenter.default.addObserver(forName: .NSFileHandleDataAvailable, object: handle, queue: nil) { notification in
            guard let handle = notification.object as? FileHandle else { return }
            let data = handle.availableData
            guard data.count > 0 else {
                if let token = box.token {
                    NotificationCenter.default.removeObserver(token)
                }
                return
            }
            onData(data)
            handle.waitForDataInBackgroundAndNotify()
        }
        return box.token!
    }

    // Runs a bundled flash tool, streaming its output to the log. Returns
    // false if the tool could not be launched or exited non-zero.
    func runProcess(_ command: String, args: [String]) -> Bool {
        print(message: "\(command) \(args.joined(separator: " "))", type: .command)

        guard let executableURL = Bundle.main.url(forResource: command, withExtension: nil) else {
            print(message: "Bundled tool not found: \(command)", type: .error)
            return false
        }

        let task = Process()
        task.executableURL = executableURL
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

        let outObserver = observeHandle(outHandle) { [weak self] data in
            self?.printOutput(String(decoding: data, as: UTF8.self))
        }
        let errObserver = observeHandle(errHandle) { [weak self] data in
            self?.printErrorOutput(String(decoding: data, as: UTF8.self))
        }

        do {
            try task.run()
            task.waitUntilExit()
        } catch let error {
            NotificationCenter.default.removeObserver(outObserver)
            NotificationCenter.default.removeObserver(errObserver)
            print(message: error.localizedDescription, type: .error)
            return false
        }

        if task.terminationStatus != 0 {
            print(message: "\(command) exited with status \(task.terminationStatus)", type: .error)
            return false
        }
        return true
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

        let errObserver = observeHandle(errHandle) { [weak self] data in
            self?.printErrorOutput(String(decoding: data, as: UTF8.self))
        }

        do {
            try task.run()
            // Blocks until the process closes stdout (i.e. exits), so the
            // captured data is complete when this returns.
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            NotificationCenter.default.removeObserver(errObserver)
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
        // Flashing runs on a background queue and file-handle callbacks
        // fire on background threads, but the delegate is main-actor
        // isolated. Hop to main; the main queue is serial, so messages
        // keep their posting order.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.delegate?.bootloaderDevice(self, didReceiveCommandOutput: message, type: type)
        }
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

    // The serial service for a device typically enumerates slightly after
    // the USB device itself, so retry briefly. Give up rather than spin
    // forever if it never appears.
    func discoverSerialPort(maxAttempts: Int = 20, delay: TimeInterval = 0.1) -> String? {
        for _ in 0..<maxAttempts {
            if let port = findSerialPort() {
                return port
            }
            usleep(useconds_t(delay * 1_000_000))
        }
        return nil
    }
}

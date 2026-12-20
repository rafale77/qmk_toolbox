import Foundation

@MainActor
protocol HIDConsoleDeviceDelegate: AnyObject {
    func consoleDevice(_ device: HIDConsoleDevice, didReceiveReport report: String)
}

// @unchecked Sendable: all mutable state is confined to the main actor,
// so the instance is safe to send into the report callback's isolated
// region (which is what makes Unmanaged<HIDConsoleDevice> Sendable).
@MainActor
class HIDConsoleDevice: HIDDevice, @unchecked Sendable {
    weak var delegate: HIDConsoleDeviceDelegate?

    // Handed to the C report callback and never touched again from Swift.
    // The initializer inherits non-isolation from HIDDevice.init, so the
    // buffer itself must be nonisolated too.
    nonisolated(unsafe) private let reportBuffer: UnsafeMutablePointer<UInt8>

    // Read from the C report callback, so it must stay nonisolated.
    nonisolated private let reportBufferSize: Int

    private var lineBuffer = ConsoleLineBuffer()

    override init(_ device: IOHIDDevice) {
        reportBufferSize = IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as! Int
        reportBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: reportBufferSize)

        // Non-capturing, so it converts to a stable C function pointer.
        // passUnretained is safe: reports only arrive on the main run
        // loop and HIDListener holds the only strong reference, so the
        // device cannot deallocate while a callback is in flight. There
        // is no unregister API for input report callbacks; releasing
        // the IOHIDDevice (via ARC, when this deallocates) ends them.
        let inputReportCallback: IOHIDReportCallback = { context, result, sender, type, reportID, report, length in
            // Copy the report before leaving the callback: 'report' is
            // only valid here. The device is never scheduled on an
            // explicit run loop, so reports arrive on the main run loop.
            // 'Unmanaged' is Sendable, so capture it and materialize the
            // device inside the isolated region.
            let unmanaged = Unmanaged<HIDConsoleDevice>.fromOpaque(context!)
            let reportData = Data(bytes: report, count: unmanaged.takeUnretainedValue().reportBufferSize)
            MainActor.assumeIsolated {
                unmanaged.takeUnretainedValue().reportReceived(reportData)
            }
        }

        super.init(device)

        IOHIDDeviceRegisterInputReportCallback(hidDevice, reportBuffer, reportBufferSize, inputReportCallback, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        reportBuffer.deallocate()
    }

    func reportReceived(_ report: Data) {
        for line in lineBuffer.append(report) {
            delegate?.consoleDevice(self, didReceiveReport: line)
        }
    }
}

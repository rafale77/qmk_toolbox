import Foundation
import IOKit
import IOKit.usb

@MainActor
protocol USBListenerDelegate: AnyObject {
    func usbDeviceDidConnect(_ device: USBDevice)

    func usbDeviceDidDisconnect(_ device: USBDevice)

    func bootloaderDeviceDidConnect(_ device: BootloaderDevice)

    func bootloaderDeviceDidDisconnect(_ device: BootloaderDevice)

    func bootloaderDevice(_ device: BootloaderDevice, didReceiveCommandOutput data: String, type: MessageType)
}

@MainActor
class USBListener: BootloaderDeviceDelegate {
    weak var delegate: USBListenerDelegate?

    var devices: [USBDeviceProtocol] = []

    private var notificationPort: IONotificationPortRef?
    private var opaqueSelf: UnsafeMutableRawPointer?
    private var connectedIter: io_iterator_t = 0
    private var disconnectedIter: io_iterator_t = 0
    private var isStarted = false

    // Only called on the main thread (see BootloaderDevice.print), so
    // forwarding straight to the delegate is safe.
    func bootloaderDevice(_ device: BootloaderDevice, didReceiveCommandOutput data: String, type: MessageType) {
        delegate?.bootloaderDevice(device, didReceiveCommandOutput: data, type: type)
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        notificationPort = IONotificationPortCreate(kIOMainPortDefault)
        let runLoopSource = IONotificationPortGetRunLoopSource(notificationPort).takeUnretainedValue()
        CFRunLoopAddSource(RunLoop.current.getCFRunLoop(), runLoopSource, .defaultMode)

        // The notification port is attached to the main run loop, so the
        // callbacks always run on the main thread.
        let matchingCallback: IOServiceMatchingCallback = { context, iterator in
            let listener = Unmanaged<USBListener>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated {
                listener.deviceConnected(iterator)
            }
        }
        let removalCallback: IOServiceMatchingCallback = { context, iterator in
            let listener = Unmanaged<USBListener>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated {
                listener.deviceDisconnected(iterator)
            }
        }

        let unsafeSelf = Unmanaged.passRetained(self).toOpaque()
        opaqueSelf = unsafeSelf
        let usbMatcher = IOServiceMatching(kIOUSBDeviceClassName) as NSDictionary

        IOServiceAddMatchingNotification(notificationPort, kIOFirstMatchNotification, usbMatcher, matchingCallback, unsafeSelf, &connectedIter)
        deviceConnected(connectedIter)
        IOServiceAddMatchingNotification(notificationPort, kIOTerminatedNotification, usbMatcher, removalCallback, unsafeSelf, &disconnectedIter)
        deviceDisconnected(disconnectedIter)
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        devices = []

        // Releasing an iterator destroys its notification; remove the
        // run-loop source and destroy the port, then balance the
        // passRetained from start().
        if let notificationPort {
            if connectedIter != 0 {
                IOObjectRelease(connectedIter)
                connectedIter = 0
            }
            if disconnectedIter != 0 {
                IOObjectRelease(disconnectedIter)
                disconnectedIter = 0
            }
            CFRunLoopRemoveSource(RunLoop.current.getCFRunLoop(), IONotificationPortGetRunLoopSource(notificationPort).takeUnretainedValue(), .defaultMode)
            IONotificationPortDestroy(notificationPort)
            self.notificationPort = nil
        }
        if let opaqueSelf {
            Unmanaged<USBListener>.fromOpaque(opaqueSelf).release()
            self.opaqueSelf = nil
        }
    }

    func deviceConnected(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 {
            // Skip root hubs and other things that are not actual USB devices
            let className = IOObjectCopyClass(service).takeRetainedValue() as String
            if ![kIOUSBDeviceClassName, kIOUSBHostDeviceClassName].contains(className) {
                continue
            }

            // Skip if the device is already in the list (shouldn't ever happen?)
            if devices.contains(where: { $0.service == service }) {
                continue
            }

            let usbDevice = createDevice(service: service)
            devices.append(usbDevice)
            if usbDevice is BootloaderDevice {
                (usbDevice as! BootloaderDevice).delegate = self
                delegate?.bootloaderDeviceDidConnect(usbDevice as! BootloaderDevice)
            } else {
                delegate?.usbDeviceDidConnect(usbDevice as! USBDevice)
            }
        }
    }

    func deviceDisconnected(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 {
            let discardedItems = devices.filter { $0.service == service }
            devices = devices.filter({ d1 in
                !discardedItems.contains(where: { d2 in
                    d1.service == d2.service
                })
            })

            discardedItems.forEach { d in
                if d is BootloaderDevice {
                    delegate?.bootloaderDeviceDidDisconnect(d as! BootloaderDevice)
                } else {
                    delegate?.usbDeviceDidDisconnect(d as! USBDevice)
                }
            }
        }
    }

    func createDevice(service: io_service_t) -> USBDeviceProtocol {
        let usbDevice = USBDevice(service: service)
        let deviceType = BootloaderTypeResolver.deviceType(vendorID: usbDevice.vendorID, productID: usbDevice.productID, revisionBCD: usbDevice.revisionBCD)

        switch deviceType {
        case .apm32Dfu:
            return DFUUtilDevice(usbDevice: usbDevice, name: "APM32 DFU", type: .apm32Dfu, deviceID: "314B:0106", flashAddress: "0x08000000:leave")
        case .atmelDfu, .qmkDfu:
            return AtmelDFUDevice(usbDevice: usbDevice)
        case .atmelSamBa:
            return AtmelSAMBADevice(usbDevice: usbDevice)
        case .avrIsp:
            return AvrdudeDevice(usbDevice: usbDevice, name: "AVR ISP", type: .avrIsp, programmer: "avrisp", usesSerialPort: true)
        case .bootloadHid:
            return BootloadHIDDevice(usbDevice: usbDevice)
        case .caterina:
            return AvrdudeDevice(usbDevice: usbDevice, name: "Caterina", type: .caterina, programmer: "avr109", usesSerialPort: true)
        case .gd32vDfu:
            return DFUUtilDevice(usbDevice: usbDevice, name: "GD32V DFU", type: .gd32vDfu, deviceID: "28E9:0189", flashAddress: "0x08000000:leave")
        case .halfKay:
            return HalfKayDevice(usbDevice: usbDevice)
        case .kiibohdDfu:
            return DFUUtilDevice(usbDevice: usbDevice, name: "Kiibohd DFU", type: .kiibohdDfu, deviceID: "1C11:B007", flashAddress: nil)
        case .lufaHid, .qmkHid:
            return LUFAHIDDevice(usbDevice: usbDevice)
        case .lufaMs:
            return LUFAMSDevice(usbDevice: usbDevice)
        case .picotool:
            return PicotoolDevice(usbDevice: usbDevice)
        case .stm32Dfu:
            return DFUUtilDevice(usbDevice: usbDevice, name: "STM32 DFU", type: .stm32Dfu, deviceID: "0483:DF11", flashAddress: "0x08000000:leave")
        case .stm32duino:
            return STM32DuinoDevice(usbDevice: usbDevice)
        case .usbAsp:
            return AvrdudeDevice(usbDevice: usbDevice, name: "USBasp", type: .usbAsp, programmer: "usbasp", usesSerialPort: false)
        case .usbTinyIsp:
            return AvrdudeDevice(usbDevice: usbDevice, name: "USBTinyISP", type: .usbTinyIsp, programmer: "usbtiny", usesSerialPort: false)
        case .wb32Dfu:
            return WB32DFUDevice(usbDevice: usbDevice)
        case .none:
            return usbDevice
        }
    }

}

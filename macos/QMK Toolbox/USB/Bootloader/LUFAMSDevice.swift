import Foundation
import IOKit.storage

class LUFAMSDevice: BootloaderDevice, @unchecked Sendable {
    private var mountPoint: String?

    override init(usbDevice: USBDevice) {
        super.init(usbDevice: usbDevice)
        name = "LUFA MS"
        type = .lufaMs
        readable = true
        while mountPoint == nil {
            mountPoint = findMountPoint()
        }
    }

    override func flash(_ mcu: String, file: String) -> Bool {
        guard file.lowercased().hasSuffix(".bin") else {
            print(message: "Only firmware files in .bin format can be flashed with this bootloader!", type: .error)
            return false
        }

        let destFile = "\(mountPoint!)/FLASH.BIN"

        do {
            let fileManager = FileManager.default

            // The LUFA MS bootloader simply waits for FLASH.BIN to appear on the
            // volume, so no deletion is required. Only remove an existing stale
            // copy, since the copy step below would fail otherwise.
            if fileManager.fileExists(atPath: destFile) {
                print(message: "Deleting \(destFile)...", type: .command)
                try fileManager.removeItem(atPath: destFile)
            }

            print(message: "Copying \(file) to \(destFile)...", type: .command)
            try fileManager.copyItem(atPath: file, toPath: destFile)

            print(message: "Done, please eject drive now.", type: .command)
            return true
        } catch let error {
            print(message: "IO Error: \(error.localizedDescription)", type: .error)
            return false
        }
    }

    override func readFirmware(_ mcu: String, to file: String) -> Bool {
        // The volume is a flash-backed file interface: FLASH.BIN on it is
        // the firmware that was last written through this bootloader.
        let sourceFile = "\(mountPoint!)/FLASH.BIN"

        guard FileManager.default.fileExists(atPath: sourceFile) else {
            print(message: "No firmware file (FLASH.BIN) found on the device volume", type: .error)
            return false
        }

        do {
            if FileManager.default.fileExists(atPath: file) {
                try FileManager.default.removeItem(atPath: file)
            }
            try FileManager.default.copyItem(atPath: sourceFile, toPath: file)
            print(message: "Firmware saved to \(file)", type: .commandOutput)
            return true
        } catch let error {
            print(message: "IO Error: \(error.localizedDescription)", type: .error)
            return false
        }
    }

    func findMountPoint() -> String? {
        let massStorageMatcher = IOServiceMatching(kIOMediaClass) as NSMutableDictionary
        massStorageMatcher[kIOMediaRemovableKey] = true

        var massStorageIterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, massStorageMatcher as CFDictionary, &massStorageIterator) == KERN_SUCCESS else { return nil }

        repeat {
            let media = IOIteratorNext(massStorageIterator)
            guard media != 0 else { break }

            let parentVendorID = usbDevice.vendorID(service: media)
            let parentProductID = usbDevice.productID(service: media)

            if parentVendorID == vendorID && parentProductID == productID {
                if let session = DASessionCreate(kCFAllocatorDefault) {
                    if let disk = DADiskCreateFromIOMedia(kCFAllocatorDefault, session, media) {
                        if let desc = DADiskCopyDescription(disk) as? [String: CFTypeRef] {
                            if let mountPoint = desc[kDADiskDescriptionVolumePathKey as String] as? URL {
                                return mountPoint.path
                            }
                        }
                    }
                }
            }
        } while true

        return nil
    }

    override var description: String {
        "\(super.description) [\(mountPoint!)]"
    }
}

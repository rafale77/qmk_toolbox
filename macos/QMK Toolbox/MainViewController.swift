import Cocoa
import UniformTypeIdentifiers

class MainViewController: NSViewController, USBListenerDelegate {
    @IBOutlet var filepathBox: NSComboBox!
    @IBOutlet var mcuBox: MicrocontrollerSelector!
    @IBOutlet var logTextView: LogTextView!
    @IBOutlet var clearMenuItem: NSMenuItem!
    @IBOutlet var openButton: NSButton!

    @objc dynamic var windowState = WindowState.shared

    // MARK: Window Events

    override func viewDidLoad() {
        super.viewDidLoad()
        loadRecentDocuments()

        openButton.attributedTitle = NSAttributedString(string: "Open", attributes: [
            .foregroundColor: NSColor(named: "ThemeAccent") ?? NSColor.systemBlue,
            .font: openButton.font ?? NSFont.systemFont(ofSize: 12)
        ])

        logTextView.menu?.addItem(NSMenuItem.separator())
        logTextView.menu?.addItem(clearMenuItem)

        NotificationCenter.default.addObserver(self, selector: #selector(autoFlashEnabledChanged(_:)), name: NSNotification.Name("AutoFlashEnabledChanged"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(openedFile(_:)), name: NSNotification.Name("OpenedFile"), object: nil)

        let version = Bundle.main.infoDictionary!["CFBundleShortVersionString"] as! String
        logTextView.logInfo("QMK Toolbox \(version) (https://qmk.fm/toolbox)")
        logTextView.logInfo("Supported bootloaders:")
        logTextView.logInfo(" - ARM DFU (APM32, Kiibohd, STM32, STM32duino) and RISC-V DFU (GD32V) via dfu-util (http://dfu-util.sourceforge.net/)")
        logTextView.logInfo(" - Atmel/LUFA/QMK DFU via dfu-programmer (http://dfu-programmer.github.io/)")
        logTextView.logInfo(" - Atmel SAM-BA (Massdrop) via Massdrop Loader (https://github.com/massdrop/mdloader)")
        logTextView.logInfo(" - BootloadHID (Atmel, PS2AVRGB) via bootloadHID (https://www.obdev.at/products/vusb/bootloadhid.html)")
        logTextView.logInfo(" - Caterina (Arduino, Pro Micro) via avrdude (http://nongnu.org/avrdude/)")
        logTextView.logInfo(" - HalfKay (Teensy, Ergodox EZ) via Teensy Loader (https://pjrc.com/teensy/loader_cli.html)")
        logTextView.logInfo(" - LUFA/QMK HID via hid_bootloader_cli (https://github.com/abcminiuser/lufa)")
        logTextView.logInfo(" - WB32 DFU via wb32-dfu-updater_cli (https://github.com/WestberryTech/wb32-dfu-updater)")
        logTextView.logInfo(" - LUFA Mass Storage")
        logTextView.logInfo("Supported ISP flashers:")
        logTextView.logInfo(" - AVRISP (Arduino ISP)")
        logTextView.logInfo(" - USBasp (AVR ISP)")
        logTextView.logInfo(" - USBTiny (AVR Pocket)")

        usbListener = USBListener()
        usbListener.delegate = self
        usbListener.start()
    }

    override func viewWillDisappear() {
        usbListener.stop()
    }

    func loadRecentDocuments() {
        NSDocumentController.shared.recentDocumentURLs.forEach { url in
            filepathBox.addItem(withObjectValue: url.path)
        }

        if filepathBox.numberOfItems > 0 {
            filepathBox.selectItem(at: 0)
        }
    }

    func clearRecentDocuments(_ sender: Any) {
        NSDocumentController.shared.clearRecentDocuments(sender)
        filepathBox.removeAllItems()
        filepathBox.stringValue = ""
    }

    @objc func autoFlashEnabledChanged(_ notification: Notification) {
        guard let enabled = notification.object as? Bool else { return }
        logTextView.logInfo("Auto-Flash \(enabled ? "enabled" : "disabled")")
    }

    @objc func openedFile(_ notification: Notification) {
        guard let file = notification.object as? URL else { return }
        setFilePath(file)
    }

    // MARK: USB Devices & Bootloaders

    var usbListener: USBListener!

    func bootloaderDeviceDidConnect(_ device: BootloaderDevice) {
        logTextView.logBootloader("\(device.name) device connected: \(device)")

        if windowState.autoFlashEnabled {
            flashAll()
        } else {
            enableUI()
        }
    }

    func bootloaderDeviceDidDisconnect(_ device: BootloaderDevice) {
        logTextView.logBootloader("\(device.name) device disconnected: \(device)")

        if !windowState.autoFlashEnabled {
            enableUI()
        }
    }

    func bootloaderDevice(_ device: BootloaderDevice, didReceiveCommandOutput data: String, type: MessageType) {
        logTextView.log(data, type: type)
    }

    func usbDeviceDidConnect(_ device: USBDevice) {
        if windowState.showAllDevices {
            logTextView.logUSB("USB device connected: \(device)")
        }
    }

    func usbDeviceDidDisconnect(_ device: USBDevice) {
        if windowState.showAllDevices {
            logTextView.logUSB("USB device disconnected: \(device)")
        }
    }

    // MARK: UI Interaction

    func flashAll() {
        let file = filepathBox.stringValue

        guard file.count > 0 else {
            logTextView.logError("Please select a file")
            return
        }

        guard FileManager.default.fileExists(atPath: file) else {
            logTextView.logError("File does not exist")
            return
        }

        guard mcuBox.indexOfSelectedItem >= 0 else {
            logTextView.logError("Please select a microcontroller")
            return
        }

        let mcu = mcuBox.keyForSelectedItem()
        let bootloaders = findBootloaders()

        if !windowState.autoFlashEnabled {
            disableUI()
        }

        logTextView.logBootloader("Attempting to flash, please don't remove device")

        // Flashing blocks on Process.waitUntilExit, so run it off the main
        // thread; the completion log and UI re-enable hop back to main.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var succeeded = true
            for b in bootloaders {
                if !b.flash(mcu, file: file) {
                    succeeded = false
                }
            }
            DispatchQueue.main.async {
                self.logTextView.logBootloader(succeeded ? "Flash complete" : "Flash finished with errors — see the log above")
                if !self.windowState.autoFlashEnabled {
                    self.enableUI()
                }
            }
        }
    }

    func resetAll() {
        guard mcuBox.indexOfSelectedItem >= 0 else {
            logTextView.logError("Please select a microcontroller")
            return
        }

        let mcu = mcuBox.keyForSelectedItem()
        let bootloaders = findBootloaders()

        if !windowState.autoFlashEnabled {
            disableUI()
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var succeeded = true
            for b in bootloaders {
                if b.resettable && !b.reset(mcu) {
                    succeeded = false
                }
            }
            DispatchQueue.main.async {
                self.logTextView.logBootloader(succeeded ? "Reset complete" : "Reset finished with errors — see the log above")
                if !self.windowState.autoFlashEnabled {
                    self.enableUI()
                }
            }
        }
    }

    func clearEEPROMAll() {
        guard mcuBox.indexOfSelectedItem >= 0 else {
             logTextView.logError("Please select a microcontroller")
             return
         }

        let mcu = mcuBox.keyForSelectedItem()
        let bootloaders = findBootloaders()

        if !windowState.autoFlashEnabled {
            disableUI()
        }

        logTextView.logBootloader("Attempting to clear EEPROM, please don't remove device")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var succeeded = true
            for b in bootloaders {
                if b.eepromFlashable && !b.flashEEPROM(mcu, file: "reset.eep") {
                    succeeded = false
                }
            }
            DispatchQueue.main.async {
                self.logTextView.logBootloader(succeeded ? "EEPROM clear complete" : "EEPROM clear finished with errors — see the log above")
                if !self.windowState.autoFlashEnabled {
                    self.enableUI()
                }
            }
        }
    }

    func setHandednessAll(left: Bool) {
        guard mcuBox.indexOfSelectedItem >= 0 else {
            logTextView.logError("Please select a microcontroller")
            return
        }

        let mcu = mcuBox.keyForSelectedItem()
        let bootloaders = findBootloaders()

        if !windowState.autoFlashEnabled {
            disableUI()
        }

        logTextView.logBootloader("Attempting to set handedness, please don't remove device")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var succeeded = true
            for b in bootloaders {
                if b.eepromFlashable && !b.flashEEPROM(mcu, file: left ? "reset_left.eep" : "reset_right.eep") {
                    succeeded = false
                }
            }
            DispatchQueue.main.async {
                self.logTextView.logBootloader(succeeded ? "EEPROM write complete" : "Handedness write finished with errors — see the log above")
                if !self.windowState.autoFlashEnabled {
                    self.enableUI()
                }
            }
        }
    }

    func readFirmwareAll() {
        let readers = findBootloaders().filter { $0.readable }

        guard !readers.isEmpty else {
            logTextView.logError("No device supporting firmware read is connected")
            return
        }

        guard let window = self.view.window else { return }

        let savePanel = NSSavePanel()
        savePanel.canCreateDirectories = true
        savePanel.message = "Select where to save the firmware read from the device"
        savePanel.nameFieldStringValue = "firmware.\(readers.first!.firmwareExtension)"

        savePanel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = savePanel.url else { return }
            self.readFirmware(readers, to: url)
        }
    }

    func readFirmware(_ readers: [BootloaderDevice], to url: URL) {
        // The MCU selection is only needed by some bootloaders (e.g. Atmel
        // DFU); the rest read firmware by USB VID:PID alone.
        let mcu = mcuBox.indexOfSelectedItem >= 0 ? mcuBox.keyForSelectedItem() : ""

        if !windowState.autoFlashEnabled {
            disableUI()
        }

        logTextView.logBootloader("Attempting to read firmware, please don't remove device")

        let directory = url.deletingLastPathComponent().path
        let base = url.deletingPathExtension().lastPathComponent

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var succeeded = true
            for b in readers {
                // With several devices connected, keep each dump in its own file.
                let fileName = readers.count > 1 ? "\(base)-\(b.name).\(b.firmwareExtension)" : "\(base).\(b.firmwareExtension)"
                if !b.readFirmware(mcu, to: (directory as NSString).appendingPathComponent(fileName)) {
                    succeeded = false
                }
            }
            DispatchQueue.main.async {
                self.logTextView.logBootloader(succeeded ? "Firmware read complete" : "Firmware read finished with errors — see the log above")
                if !self.windowState.autoFlashEnabled {
                    self.enableUI()
                }
            }
        }
    }

    @IBAction
    func flashButtonClick(_ sender: Any) {
        flashAll()
    }

    @IBAction
    func resetButtonClick(_ sender: Any) {
        resetAll()
    }

    @IBAction
    func clearEEPROMButtonClick(_ sender: Any) {
        clearEEPROMAll()
    }

    @IBAction
    func setHandednessButtonClick(_ sender: NSView) {
        setHandednessAll(left: sender.tag == 0)
    }

    @IBAction
    func readButtonClick(_ sender: Any) {
        readFirmwareAll()
    }

    func findBootloaders() -> [BootloaderDevice] {
        usbListener.devices.filter { d in
            d is BootloaderDevice
        } as! [BootloaderDevice]
    }

    func enableUI() {
        let bootloaders = findBootloaders()
        windowState.canFlash = bootloaders.count > 0
        windowState.canReset = bootloaders.contains { $0.resettable }
        windowState.canClearEEPROM = bootloaders.contains { $0.eepromFlashable }
        windowState.canRead = bootloaders.contains { $0.readable }
    }

    func disableUI() {
        windowState.canFlash = false
        windowState.canReset = false
        windowState.canClearEEPROM = false
        windowState.canRead = false
    }

    @IBAction
    func openButtonClick(_ sender: Any) {
        guard let window = self.view.window else { return }

        let openPanel = NSOpenPanel()
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = false
        openPanel.message = "Select firmware to load"
        openPanel.allowedContentTypes = [
            UTType(filenameExtension: "bin")!,
            UTType(filenameExtension: "hex")!,
            UTType(filenameExtension: "uf2")!
        ]
        openPanel.beginSheetModal(for: window) { response in
            guard response == .OK, let file = openPanel.url else { return }
            self.setFilePath(file)
        }
    }

    @IBAction
    func updateFilePath(_ sender: Any) {
        if let filePath = URL(string: filepathBox.stringValue) {
            setFilePath(filePath)
        }
    }

    @IBAction
    func clearButtonClick(_ sender: Any) {
        logTextView.string = ""
    }

    func unwrapQmkUrl(_ url: URL) -> URL {
        let unwrappedPath = url.absoluteString.dropFirst(url.absoluteString.hasPrefix("qmk://") ? 6 : 4)
        return URL(string: String(unwrappedPath))!
    }

    func setFilePath(_ path: URL) {
        let url = path.scheme == "qmk" ? unwrapQmkUrl(path) : path
        guard ["hex", "bin", "uf2"].contains(url.pathExtension.lowercased()) else { return }

        if path.scheme == "qmk" {
            downloadFile(url)
        } else {
            loadLocalFile(url.path)
        }
    }

    func loadLocalFile(_ path: String) {
        if filepathBox.indexOfItem(withObjectValue: path) == NSNotFound {
            filepathBox.addItem(withObjectValue: path)
        }
        filepathBox.selectItem(withObjectValue: path)
        NSDocumentController.shared.noteNewRecentDocumentURL(URL(fileURLWithPath: path))
    }

    func downloadFile(_ url: URL) {
        logTextView.logInfo("Downloading the file: \(url.absoluteString)")

        var request = URLRequest(url: url)
        request.setValue("QMK Toolbox", forHTTPHeaderField: "User-Agent")
        let downloadTask = URLSession.shared.downloadTask(with: request) { urlOrNil, responseOrNil, errorOrNil in
            guard let fileUrl = urlOrNil else {
                DispatchQueue.main.async {
                    self.logTextView.logError("Could not download file: \(errorOrNil?.localizedDescription ?? "no temporary file returned")")
                }
                return
            }
            do {
                let downloadsUrl = try FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
                let destFileUrl = downloadsUrl.appendingPathComponent(url.lastPathComponent)
                if FileManager.default.fileExists(atPath: destFileUrl.path) {
                    try FileManager.default.removeItem(at: destFileUrl)
                }
                try FileManager.default.moveItem(at: fileUrl, to: destFileUrl)

                DispatchQueue.main.async {
                    self.logTextView.logInfo("File saved to: \(destFileUrl.path)")
                    self.loadLocalFile(destFileUrl.path)
                }
            } catch {
                DispatchQueue.main.async {
                    self.logTextView.logError("Could not download file: \(error.localizedDescription)")
                }
            }
        }
        downloadTask.resume()
    }
}

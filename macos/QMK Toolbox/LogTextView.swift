import Cocoa

class LogTextView: NSTextView {
    private static let font: NSFont = NSFont.userFixedPitchFont(ofSize: 12)
        ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    // Asset-catalog colors are resolved once and cached instead of being
    // looked up on every log line.
    private static var colorCache: [String: NSColor] = [:]

    private static func color(named name: String, fallback: NSColor) -> NSColor {
        if let cached = colorCache[name] {
            return cached
        }
        let resolved = NSColor(named: name) ?? fallback
        colorCache[name] = resolved
        return resolved
    }

    override func awakeFromNib() {
        // Nib loading happens on the main thread; awakeFromNib itself is
        // nonisolated in the SDK.
        MainActor.assumeIsolated {
            self.selectedTextAttributes = [
                .backgroundColor: NSColor(named: "LogBoxSelection")!,
                .foregroundColor: NSColor.white
            ]
        }
    }

    func logBootloader(_ message: String) {
        log(message, type: .bootloader)
    }

    func logCommand(_ message: String) {
        log(message, type: .command)
    }

    func logCommandError(_ message: String) {
        log(message, type: .commandError)
    }

    func logCommandOutput(_ message: String) {
        log(message, type: .commandOutput)
    }

    func logError(_ message: String) {
        log(message, type: .error)
    }

    func logHID(_ message: String) {
        log(message, type: .hid)
    }

    func logHIDOutput(_ message: String) {
        log(message, type: .hidOutput)
    }

    func logInfo(_ message: String) {
        log(message, type: .info)
    }

    func logUSB(_ message: String) {
        log(message, type: .usb)
    }

    func log(_ message: String, type: MessageType) {
        var trimmedMessage = message
        if trimmedMessage.last == "\n" {
            trimmedMessage.removeLast()
        }

        // Build the whole message as a single attributed string, then make
        // one text-storage append and one scroll instead of one per line.
        let attributed = NSMutableAttributedString()
        for line in trimmedMessage.split(separator: "\n") {
            appendLine(line, type: type, to: attributed)
        }

        guard attributed.length > 0 else { return }
        textStorage?.append(attributed)
        scrollToEndOfDocument(self)
    }

    private func appendLine(_ line: Substring, type: MessageType, to attributed: NSMutableAttributedString) {
        switch type {
        case .bootloader:
            attributed.append(Self.run("\(line)\n", color: Self.color(named: "LogMessageBootloader", fallback: .systemOrange)))
        case .command:
            attributed.append(Self.run("> \(line)\n", color: Self.color(named: "LogMessageDefault", fallback: .secondaryLabelColor)))
        case .commandError:
            attributed.append(Self.run("> ", color: Self.color(named: "LogMessageError", fallback: .systemRed)))
            attributed.append(Self.run("\(line)\n", color: Self.color(named: "LogMessageInfo", fallback: .labelColor)))
        case .commandOutput:
            attributed.append(Self.run("> ", color: Self.color(named: "LogMessageDefault", fallback: .secondaryLabelColor)))
            attributed.append(Self.run("\(line)\n", color: Self.color(named: "LogMessageInfo", fallback: .labelColor)))
        case .error:
            attributed.append(Self.run("\(line)\n", color: Self.color(named: "LogMessageError", fallback: .systemRed)))
        case .hid:
            attributed.append(Self.run("\(line)\n", color: Self.color(named: "LogMessageHID", fallback: .systemTeal)))
        case .hidOutput:
            attributed.append(Self.run("> ", color: Self.color(named: "LogMessageHID", fallback: .systemTeal)))
            attributed.append(Self.run("\(line)\n", color: Self.color(named: "LogMessageHIDOutput", fallback: .labelColor)))
        case .info:
            attributed.append(Self.run("* ", color: Self.color(named: "LogMessageDefault", fallback: .secondaryLabelColor)))
            attributed.append(Self.run("\(line)\n", color: Self.color(named: "LogMessageInfo", fallback: .labelColor)))
        case .usb:
            attributed.append(Self.run("\(line)\n", color: Self.color(named: "LogMessageDefault", fallback: .secondaryLabelColor)))
        }
    }

    private static func run(_ string: String, color: NSColor) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .foregroundColor: color,
            .font: font
        ])
    }
}

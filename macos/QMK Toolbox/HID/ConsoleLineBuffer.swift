import Foundation

/// Accumulates raw console HID reports and yields complete lines.
///
/// Reports are NUL-padded: bytes stop at the first 0. Lines may be split
/// across reports, and a single report may contain several lines, so the
/// string is only decoded once a terminating newline is seen (a UTF-8
/// sequence can straddle a report boundary).
struct ConsoleLineBuffer {
    private var currentLine = Data()

    mutating func append(_ report: Data) -> [String] {
        for byte in report {
            if byte == 0 { break }
            currentLine.append(byte)
        }

        var lines: [String] = []
        while let lineEnd = currentLine.firstIndex(of: UInt8(ascii: "\n")) {
            guard let line = String(data: currentLine[..<lineEnd], encoding: .utf8) else {
                // Keep the undecodable bytes queued rather than dropping
                // them or delivering garbage; retry on the next report.
                break
            }
            currentLine = currentLine[currentLine.index(after: lineEnd)...]
            lines.append(line)
        }
        return lines
    }
}

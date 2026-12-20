import Cocoa

@main
@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    @objc dynamic var windowState = WindowState.shared

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        NotificationCenter.default.post(name: NSNotification.Name("OpenedFile"), object: URL(fileURLWithPath: filename))
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        NotificationCenter.default.post(name: NSNotification.Name("OpenedFile"), object: url)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

import Cocoa

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: QRWindowController?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = MainMenu.build()

        let controller = Self.makeWindowController(pasteboard: .general)
        controller.showWindow(nil)
        windowController = controller
        NSApp.activate(ignoringOtherApps: true)
        NSLog("%@ started successfully.", AppConfig.appName)
    }

    /// The launch window: a fresh controller with the pasteboard's text already encoded.
    static func makeWindowController(pasteboard: NSPasteboard) -> QRWindowController {
        let controller = QRWindowController()
        controller.loadText(from: pasteboard)
        return controller
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

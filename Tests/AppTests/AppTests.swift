import Cocoa

public enum AppTests {
    private static func allItems(in menu: NSMenu) -> [NSMenuItem] {
        return menu.items.flatMap { item in [item] + (item.submenu.map(allItems(in:)) ?? []) }
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("AppConfig returns valid non-empty application name") {
            try expect(!AppConfig.appName.isEmpty, "App name should not be empty")
        }

        testRunner("AppConfig returns valid bundle identifier") {
            try expect(!AppConfig.bundleIdentifier.isEmpty, "Bundle identifier should not be empty")
            try expect(AppConfig.bundleIdentifier.contains("."), "Bundle identifier should be reverse-DNS style")
        }

        testRunner("AppConfig version is X.Y.Z and the build number is a whole number") {
            try expect(AppConfig.version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil,
                       "Version '\(AppConfig.version)' should be X.Y.Z")
            try expect(Int(AppConfig.buildNumber) != nil, "Build number '\(AppConfig.buildNumber)' should be a number")
        }

        testRunner("The VERSION and BUILD_NUMBER files the build reads are well formed") {
            // Tests run from the project root (scripts/test.sh cds there).
            let version = try String(contentsOfFile: "VERSION", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            try expect(version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil, "VERSION '\(version)'")
            let build = try String(contentsOfFile: "BUILD_NUMBER", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            try expect(Int(build).map { $0 > 0 } == true, "BUILD_NUMBER '\(build)'")
        }

        testRunner("Every menu item's action is handled by the app, the window, the text field or the controller") {
            let menu = MainMenu.build()
            let controller = QRWindowController()
            guard let window = controller.window else { throw TestFailure(description: "no window") }
            let responders: [NSObject] = [NSApplication.shared, window, controller.textView, controller]
            let items = allItems(in: menu).filter { $0.action != nil && $0.submenu == nil }
            try expect(items.count >= 15, "Expected the full menu, got \(items.count) items")
            for item in items {
                try expect(responders.contains { $0.responds(to: item.action) },
                           "Nothing handles '\(item.title)' (\(NSStringFromSelector(item.action!)))")
            }
            try expect(NSApp.windowsMenu?.title == "Window", "Window menu is registered")
        }

        testRunner("Menu items have the expected actions and unique shortcuts") {
            let items = allItems(in: MainMenu.build())
            func item(_ title: String) throws -> NSMenuItem {
                guard let found = items.first(where: { $0.title == title }) else { throw TestFailure(description: "no '\(title)' item") }
                return found
            }
            let expected: [(String, Selector, String)] = [
                ("Choose Logo…", #selector(QRWindowController.chooseLogo(_:)), "o"),
                ("Remove Logo", #selector(QRWindowController.removeLogo(_:)), ""),
                ("Save PNG…", #selector(QRWindowController.saveQRCode(_:)), "s"),
                ("Copy QR Code", #selector(QRWindowController.copyQRCode(_:)), "C"),
                ("Close", #selector(NSWindow.performClose(_:)), "w"),
                ("Quit \(AppConfig.appName)", #selector(NSApplication.terminate(_:)), "q"),
                ("Paste", #selector(NSText.paste(_:)), "v"),
                ("Undo", Selector(("undo:")), "z"),
                ("Redo", Selector(("redo:")), "Z")
            ]
            for (title, action, key) in expected {
                let found = try item(title)
                try expect(found.action == action, "'\(title)' action")
                try expect(found.keyEquivalent == key, "'\(title)' shortcut is '\(found.keyEquivalent)', expected '\(key)'")
            }
            let keys = items.filter { !$0.keyEquivalent.isEmpty }.map { "\($0.keyEquivalentModifierMask.rawValue)-\($0.keyEquivalent)" }
            try expect(Set(keys).count == keys.count, "No two menu items share a shortcut")
        }

        testRunner("The app quits when its window closes") {
            try expect(AppDelegate().applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared), "Quit on last window")
        }
    }
}

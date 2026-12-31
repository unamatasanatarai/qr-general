import Cocoa

/// Window controller behaviour. Nothing here orders a window, panel or alert on screen:
/// panel results are fed straight into the *PanelDidEnd handlers, and the clipboard test
/// uses a private, uniquely named pasteboard.
public enum QRWindowControllerTests {
    private static let url = "https://example.com/some/path?query=1"

    private static func makeController(text: String? = url) -> QRWindowController {
        let controller = QRWindowController()
        if let text = text {
            controller.textView.string = text
            controller.regenerate()
        }
        return controller
    }

    private static func segments(selecting index: Int) -> NSSegmentedControl {
        let control = NSSegmentedControl()
        control.segmentCount = 4
        control.selectedSegment = index
        return control
    }

    private static func bitmapImage(width: Int = 64, height: Int = 32) -> NSImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    private static func temporaryURL(_ name: String) -> URL {
        return FileManager.default.temporaryDirectory.appendingPathComponent("QRGeneralTests-\(UUID().uuidString)-\(name)")
    }

    private static func menuItem(_ action: Selector) -> NSMenuItem {
        return NSMenuItem(title: "", action: action, keyEquivalent: "")
    }

    private static func privatePasteboard() -> NSPasteboard {
        return NSPasteboard(name: NSPasteboard.Name("QRGeneralTests.\(UUID().uuidString)"))
    }

    /// Every visible view outside scroll views, so document views that scroll are not judged.
    private static func visibleViews(in view: NSView) -> [NSView] {
        return view.subviews.flatMap { child -> [NSView] in
            guard !child.isHidden, child.frame.width > 0, child.frame.height > 0 else { return [] }
            return child is NSScrollView ? [child] : [child] + visibleViews(in: child)
        }
    }

    /// Turns the main run loop (which also runs main-queue blocks) until `done` or the timeout.
    /// A no-op timer keeps run(until:) from returning at once when nothing else is attached.
    private static func spinMainRunLoop(timeout: TimeInterval, until done: () -> Bool) throws {
        let keepAlive = Timer(timeInterval: 0.05, repeats: true) { _ in }
        RunLoop.current.add(keepAlive, forMode: .default)
        defer { keepAlive.invalidate() }
        let deadline = Date().addingTimeInterval(timeout)
        while !done() {
            guard Date() < deadline else { throw TestFailure(description: "timed out after \(timeout) s") }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Every QRError has its own description and failure label") {
            let errors: [QRError] = [.emptyText, .textTooLong, .invalidSize, .sizeTooSmall(minimum: 42), .renderFailed]
            let descriptions = errors.map { $0.errorDescription ?? "" }
            try expect(!descriptions.contains(""), "Every error needs a description")
            try expect(Set(descriptions).count == errors.count, "Descriptions should be distinct")
            try expect(descriptions[3].contains("42"), "sizeTooSmall should mention the minimum")

            try expect(QRWindowController.failureMessage(for: QRError.textTooLong) == "Text Exceeds Capacity")
            try expect(QRWindowController.failureMessage(for: QRError.invalidSize) == "Invalid Size")
            try expect(QRWindowController.failureMessage(for: QRError.sizeTooSmall(minimum: 1)) == "Size Too Small")
            try expect(QRWindowController.failureMessage(for: QRError.renderFailed) == "Render Failed")
            try expect(QRWindowController.failureMessage(for: CocoaError(.fileNoSuchFile)) == "Render Failed")
        }

        testRunner("Failed generation shows a label only when there is text") {
            let controller = makeController(text: "")
            try expect(controller.emptyLabel.isHidden, "No label for empty text")

            controller.textView.string = url
            controller.sizeField.stringValue = "abc"
            controller.regenerate()
            try expect(!controller.emptyLabel.isHidden && controller.emptyLabel.stringValue == "Invalid Size", "Invalid size label")

            controller.sizeField.stringValue = "20"
            controller.regenerate()
            try expect(controller.emptyLabel.stringValue == "Size Too Small", "Too small label")
        }

        testRunner("Size presets set the size, and typed sizes select the matching preset") {
            let controller = makeController()
            for (index, value) in QRWindowController.sizePresetValues.enumerated() {
                controller.sizePresetSelected(segments(selecting: index))
                try expect(controller.requestedSize == value, "Preset \(index) should set \(value)")
            }
            controller.sizePresetSelected(segments(selecting: -1))
            try expect(controller.requestedSize == 4096, "No selection leaves the size alone")

            let note = Notification(name: NSControl.textDidChangeNotification)
            for (text, segment) in [("512", 0), ("2048", 2), ("777", -1), ("abc", -1)] {
                controller.sizeField.stringValue = text
                controller.controlTextDidChange(note)
                try expect(controller.sizePresets.selectedSegment == segment, "\(text) should select segment \(segment)")
            }
        }

        testRunner("Error-correction pills, popup and help label stay in sync") {
            let controller = makeController()
            var helpTexts = Set<String>()
            for (index, level) in QRErrorCorrection.allCases.enumerated() {
                controller.errorPillSelected(segments(selecting: index))
                try expect(controller.correctionPopUp.indexOfSelectedItem == index, "Popup should follow pill \(index)")
                try expect(controller.correctionPopUp.selectedItem?.representedObject as? String == level.rawValue)
                helpTexts.insert(controller.errorHelpLabel.stringValue)
            }
            try expect(helpTexts.count == 4, "Each level has its own help text")

            controller.errorPillSelected(segments(selecting: -1))
            try expect(controller.correctionPopUp.indexOfSelectedItem == 3, "No selection leaves the level alone")

            controller.correctionPopUp.selectItem(at: 1)
            controller.optionsChanged(controller.correctionPopUp)
            try expect(controller.errorPills.selectedSegment == 1, "Pills follow the popup")
            try expect(controller.hasQRCode, "Code regenerated")
        }

        testRunner("Moving the logo slider re-renders the preview, with or without a code") {
            let controller = makeController()
            controller.setLogo(bitmapImage())
            let before = controller.previewView.image
            controller.logoSlider.doubleValue = 40
            controller.optionsChanged(controller.logoSlider)
            try expect(controller.previewView.image !== before, "Fast path should replace the preview")
            try expect(controller.hasQRCode, "Code is kept")

            let empty = makeController(text: "")
            empty.optionsChanged(empty.logoSlider)
            try expect(!empty.hasQRCode && empty.previewView.image == nil, "No code, no preview")
        }

        testRunner("Clear empties the text and the code, and does nothing when already empty") {
            let controller = makeController()
            controller.clearText(nil)
            try expect(controller.textView.string.isEmpty, "Text cleared")
            try expect(!controller.hasQRCode, "Code cleared")
            controller.clearText(nil)
            try expect(controller.textView.string.isEmpty, "Still empty")
        }

        testRunner("Logos: set selects High, remove and empty images clear it") {
            let controller = makeController()
            controller.correctionPopUp.selectItem(at: 0)
            controller.setLogo(bitmapImage())
            try expect(controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Remove Logo enabled")
            try expect(controller.correctionPopUp.indexOfSelectedItem == 3 && controller.errorPills.selectedSegment == 3, "Logo selects High")
            try expect(controller.hasQRCode, "Code with logo")

            controller.removeLogo(nil)
            try expect(!controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Remove Logo disabled")

            controller.logoWell.image = bitmapImage()
            controller.logoWellChanged(controller.logoWell)
            try expect(controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Dropped image becomes the logo")
            controller.removeLogo(nil)
            controller.logoWellChanged(controller.logoWell)
            try expect(!controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Placeholder in the well is not a logo")

            controller.setLogo(NSImage())
            try expect(!controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Empty image is not a logo")

            let drawn = NSImage(size: NSSize(width: 20, height: 10), flipped: false) { rect in
                NSColor.red.setFill()
                rect.fill()
                return true
            }
            try expect(QRWindowController.rasterizedLogo(from: drawn) != nil, "Non-bitmap images are rasterized")
            try expect(QRWindowController.loadGeneralStar() != nil, "Star image is found")
        }

        testRunner("Choosing a logo file sets it; cancel and missing URLs change nothing") {
            let controller = makeController()
            let file = temporaryURL("logo.png")
            defer { try? FileManager.default.removeItem(at: file) }
            let rep = bitmapImage().representations[0] as! NSBitmapImageRep
            try rep.representation(using: .png, properties: [:])!.write(to: file)

            let removeItem = menuItem(#selector(QRWindowController.removeLogo(_:)))
            controller.openPanelDidEnd(.cancel, url: file)
            try expect(!controller.validateMenuItem(removeItem), "Cancel sets nothing")
            controller.openPanelDidEnd(.OK, url: nil)
            try expect(!controller.validateMenuItem(removeItem), "No URL sets nothing")
            controller.openPanelDidEnd(.OK, url: file)
            try expect(controller.validateMenuItem(removeItem), "Chosen file becomes the logo")
        }

        testRunner("Saving writes a full-size PNG; cancel writes nothing") {
            let controller = makeController()
            controller.sizeField.stringValue = "600"
            controller.regenerate()
            let file = temporaryURL("qr.png")
            defer { try? FileManager.default.removeItem(at: file) }

            controller.savePanelDidEnd(.cancel, url: file)
            try expect(!FileManager.default.fileExists(atPath: file.path), "Cancel writes nothing")
            controller.savePanelDidEnd(.OK, url: file)
            let rep = NSBitmapImageRep(data: try Data(contentsOf: file))
            try expect(rep?.pixelsWide == 600 && rep?.pixelsHigh == 600, "Saved PNG is 600 px")

            let empty = makeController(text: "")
            empty.saveQRCode(nil)
            try expect(empty.window?.attachedSheet == nil, "No save panel without a code")
            try expect(empty.sheetWindow === empty.window, "Window is free for a sheet")
        }

        testRunner("Copy puts PNG and TIFF on the pasteboard") {
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("QRGeneralTests.\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }
            let controller = makeController()
            try controller.copyQRCode(to: pasteboard)
            let png = pasteboard.data(forType: .png).flatMap(NSBitmapImageRep.init(data:))
            try expect(png?.pixelsWide == QRWindowController.defaultSize, "PNG at the requested size")
            try expect(pasteboard.data(forType: .tiff) != nil, "TIFF too")
            try expect(controller.copyButton.title == "✓ Copied!", "Button confirms the copy")
        }

        testRunner("Copy and Save menu items follow whether there is a code") {
            let controller = makeController()
            let save = menuItem(#selector(QRWindowController.saveQRCode(_:)))
            let copy = menuItem(#selector(QRWindowController.copyQRCode(_:)))
            let other = menuItem(#selector(NSText.selectAll(_:)))
            try expect(controller.validateMenuItem(save) && controller.validateMenuItem(copy), "Enabled with a code")
            try expect(controller.validateMenuItem(other), "Other items are always enabled")
            controller.clearText(nil)
            try expect(!controller.validateMenuItem(save) && !controller.validateMenuItem(copy), "Disabled without a code")
        }
        testRunner("The size field accepts 1...10000 whole pixels and nothing else") {
            let controller = makeController()
            let cases: [(String, Int?)] = [
                ("512", 512), (" 512 ", 512), ("+512", 512), ("1", 1), ("10000", 10000),
                ("0", nil), ("10001", nil), ("-5", nil), ("1e3", nil), ("512px", nil), ("5 12", nil), ("", nil), ("12.5", nil)
            ]
            for (text, expected) in cases {
                controller.sizeField.stringValue = text
                try expect(controller.requestedSize == expected, "'\(text)' should give \(String(describing: expected))")
            }
        }

        testRunner("The preview is capped at 1200 px while export uses the full requested size") {
            let controller = makeController()
            for (size, preview) in [(512, 512), (1200, 1200), (4096, 1200)] {
                controller.sizeField.stringValue = String(size)
                controller.regenerate()
                // NSImage(cgImage:size: .zero) has the CGImage's pixel size as its point size.
                let width = Int(controller.previewView.image?.size.width ?? -1)
                try expect(width == preview, "size \(size): preview should be \(preview) px, got \(width)")
                let full = try controller.renderFullSize()
                try expect(full.width == size && full.height == size, "size \(size): export should be full size")
            }
        }

        testRunner("Full-size export without a code, or with a size changed to garbage, throws") {
            let empty = makeController(text: "")
            try expectError(.emptyText) { _ = try empty.renderFullSize() }

            let controller = makeController()
            controller.sizeField.stringValue = "abc" // not regenerated yet: the old matrix is still there
            try expectError(.invalidSize) { _ = try controller.renderFullSize() }
        }

        testRunner("Placeholder, character count, buttons and logo label follow the state") {
            let controller = makeController(text: "")
            try expect(!controller.placeholderLabel.isHidden && controller.charCountLabel.stringValue.isEmpty, "Empty state")
            try expect(!controller.copyButton.isEnabled && !controller.saveButton.isEnabled, "Buttons off without a code")

            controller.textView.string = "hello 🍺"
            controller.regenerate()
            try expect(controller.placeholderLabel.isHidden, "Placeholder hides with text")
            try expect(controller.charCountLabel.stringValue == "7 chars", "Counts characters, not bytes: \(controller.charCountLabel.stringValue)")
            try expect(controller.copyButton.isEnabled && controller.saveButton.isEnabled, "Buttons on with a code")

            controller.logoSlider.doubleValue = 25
            controller.optionsChanged(controller.logoSlider)
            try expect(controller.logoScaleLabel.stringValue == "25%", "Slider label")

            controller.sizeField.stringValue = "0"
            controller.regenerate()
            try expect(!controller.copyButton.isEnabled && !controller.saveButton.isEnabled, "Buttons off when the size is invalid")
        }

        testRunner("Clipboard at launch: text is encoded and selected, anything else is ignored") {
            let pasteboard = privatePasteboard()
            defer { pasteboard.releaseGlobally() }

            pasteboard.clearContents()
            pasteboard.setString("first line\nsecond line\twith tab", forType: .string)
            let launched = AppDelegate.makeWindowController(pasteboard: pasteboard)
            try expect(launched.textView.string == "first line\nsecond line\twith tab", "Multi-line text is kept exactly")
            try expect(launched.hasQRCode, "Code is ready at launch")
            try expect(launched.textView.selectedRange() == NSRange(location: 0, length: (launched.textView.string as NSString).length),
                       "Loaded text is selected so typing replaces it")

            pasteboard.clearContents()
            pasteboard.setData(bitmapImage().tiffRepresentation, forType: .tiff)
            let imageOnly = AppDelegate.makeWindowController(pasteboard: pasteboard)
            try expect(imageOnly.textView.string.isEmpty && !imageOnly.hasQRCode, "Image-only clipboard is ignored")

            pasteboard.clearContents()
            let emptyLaunch = AppDelegate.makeWindowController(pasteboard: pasteboard)
            try expect(emptyLaunch.textView.string.isEmpty, "Empty clipboard leaves the field empty")
        }

        testRunner("Clipboard text that is too long shows the capacity message") {
            let pasteboard = privatePasteboard()
            defer { pasteboard.releaseGlobally() }
            pasteboard.clearContents()
            pasteboard.setString(String(repeating: "a", count: 3000), forType: .string)
            let controller = AppDelegate.makeWindowController(pasteboard: pasteboard)
            try expect(!controller.hasQRCode, "No code")
            try expect(controller.emptyLabel.stringValue == "Text Exceeds Capacity" && !controller.emptyLabel.isHidden, "Capacity message")
        }

        testRunner("Loading the clipboard replaces text that is already there") {
            let pasteboard = privatePasteboard()
            defer { pasteboard.releaseGlobally() }
            pasteboard.clearContents()
            pasteboard.setString("new", forType: .string)
            let controller = makeController(text: "old text")
            controller.loadText(from: pasteboard)
            try expect(controller.textView.string == "new", "Replaced, not appended")
        }

        testRunner("Clear can be undone and brings the code back") {
            let controller = makeController()
            controller.clearText(nil)
            try expect(controller.textView.string.isEmpty && !controller.hasQRCode, "Cleared")
            guard let undoManager = controller.textView.undoManager, undoManager.canUndo else {
                throw TestFailure(description: "Clear should be undoable")
            }
            undoManager.undo()
            try expect(controller.textView.string == url, "Text restored")
            try expect(controller.hasQRCode, "Code restored")
        }

        testRunner("Error paths throw instead of failing silently") {
            let empty = makeController(text: "")
            let pasteboard = privatePasteboard()
            defer { pasteboard.releaseGlobally() }
            pasteboard.clearContents()
            pasteboard.setString("untouched", forType: .string)
            try expectError(.emptyText) { try empty.copyQRCode(to: pasteboard) }
            try expect(pasteboard.string(forType: .string) == "untouched", "Failed copy leaves the pasteboard alone")
            try expectError(.emptyText) { try empty.writePNG(to: temporaryURL("never.png")) }

            let controller = makeController()
            let missingFolder = temporaryURL("missing-folder").appendingPathComponent("qr.png")
            do {
                try controller.writePNG(to: missingFolder)
                throw TestFailure(description: "Writing into a missing folder should fail")
            } catch is TestFailure {
                throw TestFailure(description: "Writing into a missing folder should fail")
            } catch {
                try expect(!FileManager.default.fileExists(atPath: missingFolder.path), "Nothing written")
            }

            let textFile = temporaryURL("notes.txt")
            defer { try? FileManager.default.removeItem(at: textFile) }
            try Data("not an image".utf8).write(to: textFile)
            try expectError(.unreadableImage(name: textFile.lastPathComponent)) { try controller.setLogo(contentsOf: textFile) }
            let missing = temporaryURL("gone.png")
            try expectError(.unreadableImage(name: missing.lastPathComponent)) { try controller.setLogo(contentsOf: missing) }
            try expect(QRError.unreadableImage(name: "notes.txt").errorDescription == "Could not open notes.txt as an image.", "Message names the file")
        }

        testRunner("Window: title, first responder, delegate and style") {
            let controller = makeController(text: nil)
            guard let window = controller.window else { throw TestFailure(description: "no window") }
            try expect(window.title == AppConfig.appName, "Title")
            try expect(window.initialFirstResponder === controller.textView, "Typing goes to the text field")
            try expect(window.delegate === controller, "Delegate")
            try expect(window.styleMask.isSuperset(of: [.titled, .closable, .miniaturizable, .resizable]), "Style")
            try expect(!window.isVisible, "Tests never show the window")
        }

        testRunner("Layout has no ambiguity and keeps every control inside the window at any size") {
            let controller = makeController()
            controller.setLogo(bitmapImage())
            guard let window = controller.window, let content = window.contentView,
                  let scroll = controller.textView.enclosingScrollView else { throw TestFailure(description: "no window") }
            for size in [NSSize(width: 620, height: 400), NSSize(width: 1200, height: 800),
                         NSSize(width: 700, height: 1000), NSSize(width: 1400, height: 500)] {
                window.setContentSize(size)
                content.layoutSubtreeIfNeeded()
                let bounds = content.bounds.insetBy(dx: -0.5, dy: -0.5)
                for view in visibleViews(in: content) {
                    try expect(!view.hasAmbiguousLayout, "\(size): \(type(of: view)) has an ambiguous layout")
                    let frame = view.convert(view.bounds, to: content)
                    try expect(bounds.contains(frame), "\(size): \(type(of: view)) at \(frame) sticks out of the window")
                }
                func inContent(_ view: NSView) -> NSRect { return view.convert(view.bounds, to: content) }
                let text = inContent(scroll), sizeField = inContent(controller.sizeField)
                let logoButtons = inContent(controller.logoSlider)
                try expect(text.minY > sizeField.maxY && sizeField.minY > logoButtons.maxY, "\(size): text, settings, logo stack top to bottom")
                let preview = inContent(controller.previewView)
                try expect(preview.minX > text.maxX, "\(size): preview sits right of the left panel")
                try expect(inContent(controller.saveButton).maxY <= preview.minY, "\(size): buttons sit below the preview")
            }
        }

        testRunner("The Copy button returns to its normal title after the confirmation") {
            let pasteboard = privatePasteboard()
            defer { pasteboard.releaseGlobally() }
            let controller = makeController()
            try controller.copyQRCode(to: pasteboard)
            try expect(controller.copyButton.title == "✓ Copied!", "Confirms")
            let copied = Date()
            try spinMainRunLoop(timeout: QRWindowController.copyConfirmation + 5) { controller.copyButton.title == "Copy" }
            try expect(Date().timeIntervalSince(copied) >= QRWindowController.copyConfirmation - 0.05, "Not before the confirmation time")
        }
    }
}

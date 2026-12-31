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

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Every QRError has its own description and failure label") {
            let errors: [QRError] = [.emptyText, .textTooLong, .invalidSize, .sizeTooSmall(minimum: 42), .renderFailed]
            let descriptions = errors.map { $0.errorDescription ?? "" }
            assert(!descriptions.contains(""), "Every error needs a description")
            assert(Set(descriptions).count == errors.count, "Descriptions should be distinct")
            assert(descriptions[3].contains("42"), "sizeTooSmall should mention the minimum")

            assert(QRWindowController.failureMessage(for: QRError.textTooLong) == "Text Exceeds Capacity")
            assert(QRWindowController.failureMessage(for: QRError.invalidSize) == "Invalid Size")
            assert(QRWindowController.failureMessage(for: QRError.sizeTooSmall(minimum: 1)) == "Size Too Small")
            assert(QRWindowController.failureMessage(for: QRError.renderFailed) == "Render Failed")
            assert(QRWindowController.failureMessage(for: CocoaError(.fileNoSuchFile)) == "Render Failed")
        }

        testRunner("Failed generation shows a label only when there is text") {
            let controller = makeController(text: "")
            assert(controller.emptyLabel.isHidden, "No label for empty text")

            controller.textView.string = url
            controller.sizeField.stringValue = "abc"
            controller.regenerate()
            assert(!controller.emptyLabel.isHidden && controller.emptyLabel.stringValue == "Invalid Size", "Invalid size label")

            controller.sizeField.stringValue = "20"
            controller.regenerate()
            assert(controller.emptyLabel.stringValue == "Size Too Small", "Too small label")
        }

        testRunner("Size presets set the size, and typed sizes select the matching preset") {
            let controller = makeController()
            for (index, value) in QRWindowController.sizePresetValues.enumerated() {
                controller.sizePresetSelected(segments(selecting: index))
                assert(controller.requestedSize == value, "Preset \(index) should set \(value)")
            }
            controller.sizePresetSelected(segments(selecting: -1))
            assert(controller.requestedSize == 4096, "No selection leaves the size alone")

            let note = Notification(name: NSControl.textDidChangeNotification)
            for (text, segment) in [("512", 0), ("2048", 2), ("777", -1), ("abc", -1)] {
                controller.sizeField.stringValue = text
                controller.controlTextDidChange(note)
                assert(controller.sizePresets.selectedSegment == segment, "\(text) should select segment \(segment)")
            }
        }

        testRunner("Error-correction pills, popup and help label stay in sync") {
            let controller = makeController()
            var helpTexts = Set<String>()
            for (index, level) in QRErrorCorrection.allCases.enumerated() {
                controller.errorPillSelected(segments(selecting: index))
                assert(controller.correctionPopUp.indexOfSelectedItem == index, "Popup should follow pill \(index)")
                assert(controller.correctionPopUp.selectedItem?.representedObject as? String == level.rawValue)
                helpTexts.insert(controller.errorHelpLabel.stringValue)
            }
            assert(helpTexts.count == 4, "Each level has its own help text")

            controller.errorPillSelected(segments(selecting: -1))
            assert(controller.correctionPopUp.indexOfSelectedItem == 3, "No selection leaves the level alone")

            controller.correctionPopUp.selectItem(at: 1)
            controller.optionsChanged(controller.correctionPopUp)
            assert(controller.errorPills.selectedSegment == 1, "Pills follow the popup")
            assert(controller.hasQRCode, "Code regenerated")
        }

        testRunner("Moving the logo slider re-renders the preview, with or without a code") {
            let controller = makeController()
            controller.setLogo(bitmapImage())
            let before = controller.previewView.image
            controller.logoSlider.doubleValue = 40
            controller.optionsChanged(controller.logoSlider)
            assert(controller.previewView.image !== before, "Fast path should replace the preview")
            assert(controller.hasQRCode, "Code is kept")

            let empty = makeController(text: "")
            empty.optionsChanged(empty.logoSlider)
            assert(!empty.hasQRCode && empty.previewView.image == nil, "No code, no preview")
        }

        testRunner("Clear empties the text and the code, and does nothing when already empty") {
            let controller = makeController()
            controller.clearText(nil)
            assert(controller.textView.string.isEmpty, "Text cleared")
            assert(!controller.hasQRCode, "Code cleared")
            controller.clearText(nil)
            assert(controller.textView.string.isEmpty, "Still empty")
        }

        testRunner("Logos: set selects High, remove and empty images clear it") {
            let controller = makeController()
            controller.correctionPopUp.selectItem(at: 0)
            controller.setLogo(bitmapImage())
            assert(controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Remove Logo enabled")
            assert(controller.correctionPopUp.indexOfSelectedItem == 3 && controller.errorPills.selectedSegment == 3, "Logo selects High")
            assert(controller.hasQRCode, "Code with logo")

            controller.removeLogo(nil)
            assert(!controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Remove Logo disabled")

            controller.logoWell.image = bitmapImage()
            controller.logoWellChanged(controller.logoWell)
            assert(controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Dropped image becomes the logo")
            controller.removeLogo(nil)
            controller.logoWellChanged(controller.logoWell)
            assert(!controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Placeholder in the well is not a logo")

            controller.setLogo(NSImage())
            assert(!controller.validateMenuItem(menuItem(#selector(QRWindowController.removeLogo(_:)))), "Empty image is not a logo")

            let drawn = NSImage(size: NSSize(width: 20, height: 10), flipped: false) { rect in
                NSColor.red.setFill()
                rect.fill()
                return true
            }
            assert(QRWindowController.rasterizedLogo(from: drawn) != nil, "Non-bitmap images are rasterized")
            assert(QRWindowController.loadGeneralStar() != nil, "Star image is found")
        }

        testRunner("Choosing a logo file sets it; cancel and missing URLs change nothing") {
            let controller = makeController()
            let file = temporaryURL("logo.png")
            defer { try? FileManager.default.removeItem(at: file) }
            let rep = bitmapImage().representations[0] as! NSBitmapImageRep
            try rep.representation(using: .png, properties: [:])!.write(to: file)

            let removeItem = menuItem(#selector(QRWindowController.removeLogo(_:)))
            controller.openPanelDidEnd(.cancel, url: file)
            assert(!controller.validateMenuItem(removeItem), "Cancel sets nothing")
            controller.openPanelDidEnd(.OK, url: nil)
            assert(!controller.validateMenuItem(removeItem), "No URL sets nothing")
            controller.openPanelDidEnd(.OK, url: file)
            assert(controller.validateMenuItem(removeItem), "Chosen file becomes the logo")
        }

        testRunner("Saving writes a full-size PNG; cancel writes nothing") {
            let controller = makeController()
            controller.sizeField.stringValue = "600"
            controller.regenerate()
            let file = temporaryURL("qr.png")
            defer { try? FileManager.default.removeItem(at: file) }

            controller.savePanelDidEnd(.cancel, url: file)
            assert(!FileManager.default.fileExists(atPath: file.path), "Cancel writes nothing")
            controller.savePanelDidEnd(.OK, url: file)
            let rep = NSBitmapImageRep(data: try Data(contentsOf: file))
            assert(rep?.pixelsWide == 600 && rep?.pixelsHigh == 600, "Saved PNG is 600 px")

            let empty = makeController(text: "")
            empty.saveQRCode(nil)
            assert(empty.window?.attachedSheet == nil, "No save panel without a code")
            assert(empty.sheetWindow === empty.window, "Window is free for a sheet")
        }

        testRunner("Copy puts PNG and TIFF on the pasteboard") {
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("QRGeneralTests.\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }
            let controller = makeController()
            controller.copyQRCode(to: pasteboard)
            let png = pasteboard.data(forType: .png).flatMap(NSBitmapImageRep.init(data:))
            assert(png?.pixelsWide == QRWindowController.defaultSize, "PNG at the requested size")
            assert(pasteboard.data(forType: .tiff) != nil, "TIFF too")
            assert(controller.copyButton.title == "✓ Copied!", "Button confirms the copy")
        }

        testRunner("Copy and Save menu items follow whether there is a code") {
            let controller = makeController()
            let save = menuItem(#selector(QRWindowController.saveQRCode(_:)))
            let copy = menuItem(#selector(QRWindowController.copyQRCode(_:)))
            let other = menuItem(#selector(NSText.selectAll(_:)))
            assert(controller.validateMenuItem(save) && controller.validateMenuItem(copy), "Enabled with a code")
            assert(controller.validateMenuItem(other), "Other items are always enabled")
            controller.clearText(nil)
            assert(!controller.validateMenuItem(save) && !controller.validateMenuItem(copy), "Disabled without a code")
        }
    }
}

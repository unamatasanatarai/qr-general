import Cocoa
import CoreImage

public enum QRRendererTests {
    private static func decode(_ image: CGImage) -> String? {
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let features = detector?.features(in: CIImage(cgImage: image)) ?? []
        return (features.first as? CIQRCodeFeature)?.messageString
    }

    private static func makeLogo() -> CGImage {
        let context = CGContext(
            data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.2, alpha: 1))
        context.fillEllipse(in: CGRect(x: 0, y: 0, width: 400, height: 200))
        return context.makeImage()!
    }

    /// Mirrors QRRenderer's pixel snapping of module edges.
    private static func edge(_ module: Int, size: Int, total: Int) -> Int {
        return Int((CGFloat(module) * CGFloat(size) / CGFloat(total)).rounded())
    }

    private static func solidLogo(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// Bounding box (minX, minY, maxX, maxY; top-left origin) of the clearly red pixels in the middle half,
    /// where the logo always is (at most 40% of the symbol).
    private static func redBox(in px: [UInt8], width: Int) -> (Int, Int, Int, Int)? {
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        for y in (width / 4)..<(width * 3 / 4) {
            for x in (width / 4)..<(width * 3 / 4) {
                let i = (y * width + x) * 4
                if px[i] > 200 && px[i + 1] < 60 && px[i + 2] < 60 {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        return maxX < 0 ? nil : (minX, minY, maxX, maxY)
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        let url = "https://example.com/some/path?query=1&other=ąęść"

        testRunner("Default render is 1000 x 1000 px") {
            let image = try QRRenderer.render(text: url, correction: .high, options: QRRenderOptions())
            try expect(image.width == 1000 && image.height == 1000, "Got \(image.width)x\(image.height)")
        }

        testRunner("Render honours arbitrary sizes") {
            for size in [57, 333, 1000, 2048] {
                let image = try QRRenderer.render(text: url, correction: .medium, options: QRRenderOptions(size: size))
                try expect(image.width == size && image.height == size, "Size \(size) gave \(image.width)x\(image.height)")
            }
        }

        testRunner("Matrix is upright: finder patterns at top-left, top-right, bottom-left") {
            let matrix = try QRRenderer.matrix(for: url, correction: .high)
            let last = matrix.count - 1
            try expect((0..<7).allSatisfy { matrix[0, $0] && matrix[$0, 0] }, "Top-left finder missing")
            try expect((0..<7).allSatisfy { matrix[0, last - $0] }, "Top-right finder missing")
            try expect((0..<7).allSatisfy { matrix[last, $0] }, "Bottom-left finder missing")
            try expect(!matrix[7, 7] && !matrix[7, last - 7] && !matrix[last - 7, 7], "Finder separators should be light")
        }

        testRunner("Rendered code decodes back to the original text") {
            let image = try QRRenderer.render(text: url, correction: .medium, options: QRRenderOptions())
            let decoded = decode(image)
            try expect(decoded == url, "Decoded \(decoded ?? "nil")")
        }

        testRunner("Code with a logo at the default size still decodes") {
            let options = QRRenderOptions(logo: makeLogo())
            let image = try QRRenderer.render(text: url, correction: .high, options: options)
            let decoded = decode(image)
            try expect(decoded == url, "Decoded \(decoded ?? "nil")")
        }

        testRunner("Code with the largest logo still decodes") {
            let options = QRRenderOptions(logo: makeLogo(), logoScale: QRRenderer.logoScaleRange.upperBound)
            let image = try QRRenderer.render(text: url, correction: .high, options: options)
            let decoded = decode(image)
            try expect(decoded == url, "Decoded \(decoded ?? "nil")")
        }

        testRunner("Empty text is rejected") {
            try expectError(.emptyText) { _ = try QRRenderer.matrix(for: "", correction: .high) }
        }

        testRunner("Text over capacity is rejected") {
            let tooLong = String(repeating: "x", count: 5000)
            try expectError(.textTooLong) { _ = try QRRenderer.matrix(for: tooLong, correction: .high) }
        }

        testRunner("Sizes below one pixel per module or above the maximum are rejected") {
            let matrix = try QRRenderer.matrix(for: url, correction: .high)
            let minimum = matrix.count + 8
            try expectError(.sizeTooSmall(minimum: minimum)) { _ = try QRRenderer.render(matrix, options: QRRenderOptions(size: minimum - 1)) }
            try expectError(.invalidSize) { _ = try QRRenderer.render(matrix, options: QRRenderOptions(size: QRRenderer.maximumSize + 1)) }
            _ = try QRRenderer.render(matrix, options: QRRenderOptions(size: minimum))
        }

        testRunner("Window regenerates from pasted text and saves PNG at full size") {
            let controller = QRWindowController()
            try expect(!controller.hasQRCode, "No code before text is entered")
            try expect(controller.requestedSize == QRWindowController.defaultSize, "Default size should be 1000")

            controller.textView.string = url
            controller.regenerate()
            try expect(controller.hasQRCode, "Code should be generated")

            controller.sizeField.stringValue = "1500"
            controller.regenerate()
            let full = try controller.renderFullSize()
            try expect(full.width == 1500 && full.height == 1500, "Full size render should use the requested size")
            let png = QRWindowController.pngData(for: full)
            let rep = png.flatMap(NSBitmapImageRep.init(data:))
            try expect(rep?.pixelsWide == 1500 && rep?.pixelsHigh == 1500, "PNG should be 1500 px")

            controller.sizeField.stringValue = "abc"
            controller.regenerate()
            try expect(!controller.hasQRCode, "Invalid size disables output")
        }

        testRunner("Window loads text from the pasteboard and ignores blank pasteboards") {
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("QRGeneralTests.\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }

            let controller = QRWindowController()
            pasteboard.clearContents()
            pasteboard.setString("   \n", forType: .string)
            controller.loadText(from: pasteboard)
            try expect(controller.textView.string.isEmpty, "Blank pasteboard text should be ignored")
            try expect(!controller.hasQRCode, "No code from blank pasteboard")

            pasteboard.clearContents()
            pasteboard.setString(url, forType: .string)
            controller.loadText(from: pasteboard)
            try expect(controller.textView.string == url, "Pasteboard text should fill the input")
            try expect(controller.hasQRCode, "Code should be generated from pasteboard text")
        }

        testRunner("Window is resizable with its starting size as the minimum") {
            let controller = QRWindowController()
            guard let window = controller.window else { throw QRError.invalidSize }
            try expect(window.styleMask.contains(.resizable), "Window should be resizable")
            try expect(window.contentMinSize == NSSize(width: 620, height: 400), "Minimum content size should be 620x400")
            try expect(window.contentRect(forFrameRect: window.frame).size == window.contentMinSize, "Window should start at its minimum size")
            try expect(window.frameAutosaveName.isEmpty, "Frame must not be autosaved so each launch resets the size")
        }

        testRunner("Enlarging the window grows only the QR preview; the left panel keeps its width") {
            let controller = QRWindowController()
            controller.textView.string = url
            controller.regenerate()
            guard let window = controller.window, let contentView = window.contentView,
                  let scroll = controller.textView.enclosingScrollView,
                  let preview = controller.previewView.superview else { throw QRError.invalidSize }

            contentView.layoutSubtreeIfNeeded()
            let leftWidth = scroll.frame.width
            let smallPreview = preview.frame.width

            for size in [NSSize(width: 1200, height: 800), NSSize(width: 1400, height: 500)] {
                window.setContentSize(size)
                contentView.layoutSubtreeIfNeeded()
                try expect(contentView.frame.size == size, "Window should keep the size it was given, got \(contentView.frame.size)")
                try expect(scroll.frame.width == leftWidth, "Left panel width should not change")
                try expect(preview.frame.width > smallPreview, "Preview should grow")
                try expect(preview.frame.width == preview.frame.height, "Preview should stay square")
                let rect = preview.convert(preview.bounds, to: nil)
                try expect(rect.minY >= 0 && rect.maxY <= size.height, "Preview should fit inside the window")
            }
        }

        testRunner("Matrix subscript out of bounds safely returns false without crashing") {
            let matrix = try QRRenderer.matrix(for: url, correction: .high)
            try expect(!matrix[-1, 0], "Negative row should return false")
            try expect(!matrix[0, -1], "Negative column should return false")
            try expect(!matrix[matrix.count, 0], "Row >= count should return false")
            try expect(!matrix[0, matrix.count], "Column >= count should return false")
            try expect(!matrix[9999, 9999], "Far out of bounds should return false")
        }

        testRunner("Adversarial logo scale (NaN, infinite, negative) renders safely") {
            let logo = makeLogo()
            for scale in [CGFloat.nan, CGFloat.infinity, -1.0, 99.0] {
                let options = QRRenderOptions(logo: logo, logoScale: scale)
                let image = try QRRenderer.render(text: url, correction: .high, options: options)
                try expect(image.width == 1000 && image.height == 1000, "Render with scale \(scale) should produce valid image")
            }
        }

        testRunner("Multibyte Unicode and emoji characters encode and decode accurately") {
            let emojiText = "🌟 QR Code with 🚀 emojis and ñ, ü, 日本語, 🍺"
            let image = try QRRenderer.render(text: emojiText, correction: .quartile, options: QRRenderOptions())
            let decoded = decode(image)
            try expect(decoded == emojiText, "Decoded '\(decoded ?? "nil")' should match '\(emojiText)'")
        }
        testRunner("Every module is pixel-exact and the quiet zone is white at awkward sizes") {
            let matrix = try QRRenderer.matrix(for: url, correction: .high)
            let total = matrix.count + 8
            for size in [total, total + 1, 3 * total - 1, 1000, 1201] {
                let image = try QRRenderer.render(matrix, options: QRRenderOptions(size: size))
                let px = rgbaPixels(of: image)
                func isBlack(_ x: Int, _ y: Int) -> Bool { return px[(y * size + x) * 4] < 128 }

                for row in 0..<matrix.count {
                    let y = (edge(4 + row, size: size, total: total) + edge(5 + row, size: size, total: total)) / 2
                    for column in 0..<matrix.count {
                        let x = (edge(4 + column, size: size, total: total) + edge(5 + column, size: size, total: total)) / 2
                        guard isBlack(x, y) == matrix[row, column] else {
                            throw TestFailure(description: "size \(size): module (\(row), \(column)) has the wrong colour")
                        }
                    }
                }
                let border = edge(4, size: size, total: total)
                for i in 0..<size {
                    for j in 0..<border {
                        try expect(!isBlack(i, j) && !isBlack(j, i) && !isBlack(i, size - 1 - j) && !isBlack(size - 1 - j, i),
                                   "size \(size): quiet zone must be white")
                    }
                }
                for i in stride(from: 0, to: px.count, by: 4) where px[i] != 0 && px[i] != 255 {
                    throw TestFailure(description: "size \(size): anti-aliased grey pixel at \(i / 4)")
                }
            }
        }

        testRunner("Quiet zone: 0 puts modules at the edge, negative counts as 0, default is 4 modules") {
            let matrix = try QRRenderer.matrix(for: url, correction: .medium)
            let none = try QRRenderer.render(matrix, options: QRRenderOptions(size: matrix.count, quietZone: 0))
            try expect(rgbaPixels(of: none)[0] == 0, "Top-left finder corner touches the edge")
            let negative = try QRRenderer.render(matrix, options: QRRenderOptions(size: matrix.count, quietZone: -3))
            try expect(rgbaPixels(of: negative) == rgbaPixels(of: none), "Negative quiet zone renders like 0")
            try expectError(.sizeTooSmall(minimum: matrix.count)) {
                _ = try QRRenderer.render(matrix, options: QRRenderOptions(size: matrix.count - 1, quietZone: 0))
            }
            let wide = try QRRenderer.render(matrix, options: QRRenderOptions(size: matrix.count + 20, quietZone: 10))
            let widePx = rgbaPixels(of: wide)
            try expect(widePx[0] == 255 && widePx[(10 * wide.width + 10) * 4] == 0, "10-module border, then the finder")
        }

        testRunner("Logo size follows the scale, is clamped to 10-40% and sits in the centre") {
            let matrix = try QRRenderer.matrix(for: url, correction: .high)
            let size = 1000, total = matrix.count + 8
            let start = edge(4, size: size, total: total), end = edge(4 + matrix.count, size: size, total: total)
            let symbol = Double(end - start)
            for (scale, effective) in [(0.05, 0.10), (0.10, 0.10), (0.30, 0.30), (0.40, 0.40), (0.90, 0.40)] {
                let options = QRRenderOptions(size: size, logo: solidLogo(width: 100, height: 100), logoScale: CGFloat(scale))
                let image = try QRRenderer.render(matrix, options: options)
                let px = rgbaPixels(of: image)
                guard let (minX, minY, maxX, maxY) = redBox(in: px, width: size) else { throw TestFailure(description: "no logo at \(scale)") }
                let expected = (symbol * effective).rounded() * 0.9
                try expect(abs(Double(maxX - minX + 1) - expected) <= 2 && abs(Double(maxY - minY + 1) - expected) <= 2,
                           "scale \(scale): logo is \(maxX - minX + 1) px, expected about \(expected)")
                let center = Double(start + end) / 2
                try expect(abs(Double(minX + maxX + 1) / 2 - center) <= 1.5 && abs(Double(minY + maxY + 1) / 2 - center) <= 1.5,
                           "scale \(scale): logo is centred")
                let gap = max(1, Int(expected * 0.02))
                try expect(px[((minY - gap) * size + (minX + maxX) / 2) * 4 + 1] == 255, "scale \(scale): white backdrop around the logo")
            }
        }

        testRunner("A wide logo keeps its 2:1 proportions") {
            let options = QRRenderOptions(logo: solidLogo(width: 400, height: 200), logoScale: 0.4)
            let image = try QRRenderer.render(text: url, correction: .high, options: options)
            guard let (minX, minY, maxX, maxY) = redBox(in: rgbaPixels(of: image), width: image.width) else {
                throw TestFailure(description: "no logo")
            }
            let ratio = Double(maxX - minX + 1) / Double(maxY - minY + 1)
            try expect(abs(ratio - 2) < 0.05, "ratio \(ratio)")
        }

        testRunner("Capacity limits match the QR spec at every error-correction level") {
            // Version 40 byte-mode capacity; "ą" is 2 UTF-8 bytes, "🍺" is 4, digits use numeric mode.
            let limits: [(QRErrorCorrection, [(String, Int)])] = [
                (.low, [("a", 2953), ("ą", 1476), ("🍺", 738), ("7", 7089)]),
                (.medium, [("a", 2331), ("ą", 1165), ("🍺", 582), ("7", 5596)]),
                (.quartile, [("a", 1663), ("ą", 831), ("🍺", 415), ("7", 3993)]),
                (.high, [("a", 1273), ("ą", 636), ("🍺", 318), ("7", 3057)])
            ]
            for (level, units) in limits {
                for (unit, limit) in units {
                    let fits = try QRRenderer.matrix(for: String(repeating: unit, count: limit), correction: level)
                    try expect(fits.count == 177, "\(level) \(unit) x \(limit) should need version 40")
                    try expectError(.textTooLong) {
                        _ = try QRRenderer.matrix(for: String(repeating: unit, count: limit + 1), correction: level)
                    }
                }
            }
        }

        testRunner("Symbols have valid QR sizes and grow with error correction") {
            for length in [1, 10, 50, 100, 300, 1000] {
                let text = String(repeating: "x", count: length)
                var previous = 0
                for level in QRErrorCorrection.allCases {
                    let count = try QRRenderer.matrix(for: text, correction: level).count
                    try expect((count - 21) % 4 == 0 && (21...177).contains(count), "\(count) is not a QR size")
                    try expect(count >= previous, "\(level) should not be smaller than the level below")
                    previous = count
                }
            }
        }

        testRunner("Rendering is deterministic and the text helper matches the matrix path") {
            let options = QRRenderOptions(size: 700, logo: makeLogo())
            let a = try QRRenderer.render(text: url, correction: .high, options: options)
            let b = try QRRenderer.render(try QRRenderer.matrix(for: url, correction: .high), options: options)
            try expect(rgbaPixels(of: a) == rgbaPixels(of: b), "Same input, same pixels")
        }

        testRunner("Multi-line text with tabs survives encoding exactly") {
            let text = "line one\nline two\n\ttabbed — ąęść\nhttps://example.com/?a=1&b=2"
            for level in QRErrorCorrection.allCases {
                let image = try QRRenderer.render(text: text, correction: level, options: QRRenderOptions())
                try expect(decode(image) == text, "\(level): decoded \(decode(image) ?? "nil")")
            }
        }

        testRunner("PNG export is a real PNG at the exact size, with or without a logo") {
            for logo in [nil, makeLogo()] {
                let image = try QRRenderer.render(text: url, correction: .high, options: QRRenderOptions(size: 777, logo: logo))
                guard let png = QRWindowController.pngData(for: image) else { throw TestFailure(description: "no PNG data") }
                try expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), "PNG signature")
                let rep = NSBitmapImageRep(data: png)
                try expect(rep?.pixelsWide == 777 && rep?.pixelsHigh == 777, "777 px")
            }
        }

        testRunner("Error-correction levels map to Core Image letters and have distinct titles") {
            try expect(QRErrorCorrection.allCases.map(\.rawValue) == ["L", "M", "Q", "H"], "raw values")
            try expect(Set(QRErrorCorrection.allCases.map(\.title)).count == 4, "titles")
        }
    }
}

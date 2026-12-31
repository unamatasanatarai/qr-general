import Cocoa

/// A failed check. Thrown instead of trapping, so the runner reports FAIL and keeps going,
/// and checks still run in optimized builds (unlike `assert`).
struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

func expect(_ condition: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "check failed",
            file: StaticString = #fileID, line: UInt = #line) throws {
    guard try condition() else { throw TestFailure(description: "\(file):\(line): \(message())") }
}

/// RGBA bytes of `image`, top row first, 4 bytes per pixel.
func rgbaPixels(of image: CGImage) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(
        data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return bytes
}

/// Passes only when `block` throws exactly `expected`.
func expectError(_ expected: QRError, file: StaticString = #fileID, line: UInt = #line, _ block: () throws -> Void) throws {
    do {
        try block()
    } catch {
        try expect((error as? QRError) == expected, "expected \(expected), got \(error)", file: file, line: line)
        return
    }
    throw TestFailure(description: "\(file):\(line): expected \(expected), but nothing was thrown")
}

@main
struct TestMain {
    static func main() {
        // Initialize NSApplication for AppKit UI components
        _ = NSApplication.shared

        print("==================================================")
        print("         Running Swift Native Test Suite          ")
        print("==================================================")

        var passed = 0
        var failed = 0
        let totalStart = CFAbsoluteTimeGetCurrent()

        let runTest: (String, () throws -> Void) -> Void = { name, block in
            let start = CFAbsoluteTimeGetCurrent()
            do {
                try block()
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                print(String(format: "  ✔ PASS: %@ (%.2fms)", name, elapsedMs))
                passed += 1
            } catch {
                print("  ❌ FAIL: \(name) - \(error)")
                failed += 1
            }
        }

        print("\n--- Application Configuration & State Suite ---")
        AppTests.run(testRunner: runTest)

        print("\n--- QR Rendering Suite ---")
        QRRendererTests.run(testRunner: runTest)

        print("\n--- Window Controller Suite ---")
        QRWindowControllerTests.run(testRunner: runTest)

        let totalElapsedMs = (CFAbsoluteTimeGetCurrent() - totalStart) * 1000.0

        print("\n--------------------------------------------------")
        print(String(format: "  Summary: %d Passed | %d Failed (Total: %.2fms)", passed, failed, totalElapsedMs))
        print("==================================================")

        if failed > 0 {
            exit(1)
        }
    }
}

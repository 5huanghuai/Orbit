import XCTest
import UIKit

extension OrbitUITests {
    func testJumpBetweenOpenSessions() throws {
        try open(true)
        login("SSH")
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
        app.buttons["Trust and connect"].tap()
        XCTAssertTrue(app.buttons["Terminal options"].waitForExistence(timeout: 8))
        app.buttons["Terminal options"].tap()
        app.buttons["Minimize session"].tap()
        XCTAssertTrue(app.buttons["resume.SSH"].waitForExistence(timeout: 6))
        login("Screen", trusted: true)
        XCTAssertTrue(app.buttons["Editing shortcuts"].waitForExistence(timeout: 8))
        app.buttons["Editing shortcuts"].tap()
        app.buttons["sessionPicker"].tap()
        let ssh = app.buttons["toSession.SSH"]
        XCTAssertTrue(ssh.waitForExistence(timeout:5))
        snapshot("Switch Sessions")
        ssh.tap()
        XCTAssertTrue(app.buttons["Terminal options"].waitForExistence(timeout:8))
        if app.windows.firstMatch.frame.width >= 740 {
            XCTAssertTrue(app.buttons["terminalTab.Screen"].isHittable)
            snapshot("Shell sessions")
        }
        app.buttons["Terminal options"].tap()
        XCTAssertTrue(app.buttons["Switch Sessions"].waitForExistence(timeout: 4))
        app.buttons["Switch Sessions"].tap()
        app.buttons["Studio · Screen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Session controls"].waitForExistence(timeout:8))
        XCTAssertFalse(app.secureTextFields["password"].exists)
    }

    func testMacControlsAndSwitcher() throws {
        try open(true, extra:["-orbit-mac-controls"])
        login("Screen")
        let row = app.buttons["Editing shortcuts"]
        XCTAssertTrue(row.waitForExistence(timeout:9))
        row.tap()
        let apps = app.buttons["mac.apps"]
        XCTAssertTrue(apps.waitForExistence(timeout:5))
        snapshot("Mac Shortcuts")
        let pad = app.descendants(matching: .any)["thumbPad"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        let anchor = pad.coordinate(withNormalizedOffset:.init(dx:0.8,dy:0.5))
        anchor.press(forDuration:0.08,thenDragTo:pad.coordinate(withNormalizedOffset:.init(dx:0.15,dy:0.5)))
        XCTAssertTrue(apps.wait(for: \.isHittable, toEqual: true, timeout: 4))
        for action in ["mission","windows","leftSpace","rightSpace","spotlight"] {
            app.buttons["mac." + action].tap()
        }
        apps.tap()
        let next = app.buttons["switchNext"]
        XCTAssertTrue(next.waitForExistence(timeout:5))
        snapshot("Mac Switcher")
        next.tap()
        app.buttons["switchBack"].tap()
        app.buttons["switchConfirm"].tap()
        XCTAssertTrue(row.wait(for:\.isHittable, toEqual:true,timeout:5))
        row.tap()
        apps.tap()
        app.buttons["switchCancel"].tap()
        XCTAssertTrue(row.wait(for:\.isHittable, toEqual:true,timeout:5))
        row.tap()
        app.buttons["gestureSettings"].tap()
        XCTAssertTrue(app.buttons["practice.swipeLeft"].waitForExistence(timeout:4))
        app.buttons["practice.swipeLeft"].tap()
        XCTAssertEqual(app.staticTexts["practiceResult"].label,"Space to the Right")
        snapshot("Mac Gestures")
        app.buttons["Done"].tap()
        app.buttons["Disconnect"].tap()
    }

    func testTrackpadAndMultiTouch() throws {
        try open(true)
        login("Screen")
        let route = app.buttons["screenRoute"]
        XCTAssertTrue(route.waitForExistence(timeout:9))
        app.buttons["Editing shortcuts"].tap()
        XCTAssertTrue(app.buttons["Select All"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["mac.mission"].exists)
        app.buttons["Editing shortcuts"].tap()
        route.tap()
        app.buttons["trackpadOnly"].tap()
        let show = app.buttons["showDesktop"]
        XCTAssertTrue(show.waitForExistence(timeout:5))
        snapshot("Trackpad Only")
        let window = app.windows.firstMatch
        let origin = window.coordinate(withNormalizedOffset:.init(dx:0.30,dy:0.52))
        let end = window.coordinate(withNormalizedOffset:.init(dx:0.63,dy:0.47))
        origin.press(forDuration:0.06,thenDragTo:end)
        end.tap()
        // XCTest can synthesize simultaneous taps only on the cover.
        #if targetEnvironment(simulator) && compiler(>=6.4)
        if #available(iOS 27.1, *), requestedPose == "open", let hinge = XCUIDevice.shared.hinge {
            let innerWidth = window.frame.width
            hinge.angle = 0
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            XCTAssertLessThan(window.frame.width, innerWidth)
            XCTAssertTrue(show.waitForExistence(timeout: 5))
            snapshot("Trackpad on cover")
        }
        #endif
        let surface = app.descendants(matching: .any)["remoteInputSurface"]
        XCTAssertTrue(surface.waitForExistence(timeout: 6))
        surface.tap(withNumberOfTaps:1,numberOfTouches:2)
        surface.tap(withNumberOfTaps:1,numberOfTouches:3)
        #if targetEnvironment(simulator) && compiler(>=6.4)
        if #available(iOS 27.1, *), requestedPose == "open", let hinge = XCUIDevice.shared.hinge {
            let coverWidth = window.frame.width
            hinge.angle = .pi / 2
            RunLoop.current.run(until: Date().addingTimeInterval(1.8))
            hinge.angle = .pi
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            XCTAssertGreaterThan(window.frame.width, coverWidth)
            XCTAssertTrue(show.waitForExistence(timeout: 5))
        }
        #endif
        show.tap()
        XCTAssertTrue(show.waitForNonExistence(timeout:4))
        XCTAssertTrue(app.buttons["Use direct touch"].exists)
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(app.buttons["connection.Studio"].waitForExistence(timeout:6))
    }

    // Sample the actual rendered frame, including any cropping in the SwiftUI and UIKit layers.
    private func assertEntireDesktop(_ name: String) throws {
        let screen = XCUIScreen.main.screenshot()
        let shot = XCTAttachment(screenshot: screen)
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
        let window = app.windows.firstMatch.frame.size
        let wide = ProcessInfo.processInfo.environment["ORBIT_FIXTURE_WIDE"] == "1"
        let height: CGFloat = wide ? 360 : 400
        let factor = min(window.width / 640, window.height / height)
        let rect = CGRect(x: (window.width - 640 * factor) / 2, y: (window.height - height * factor) / 2,
                          width: 640 * factor, height: height * factor)
        if window.height - rect.maxY >= 58 {
            XCTAssertGreaterThanOrEqual(app.buttons["screenRoute"].frame.minY, rect.maxY - 1,
                                        "The toolbar obscures the desktop in \(name)")
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = try XCTUnwrap(UIGraphicsImageRenderer(size: window, format: format).image { _ in
            screen.image.draw(in: CGRect(origin: .zero, size: window))
        }.cgImage)
        let inset = min(5, 9 * factor)
        // The pointer may be parked at (0, 0) after panning to the edge.
        let besidePointer = min(16, 15 * factor)
        let corners: [(CGFloat, CGFloat, [Int])] = [
            (rect.minX + besidePointer, rect.minY + min(3, 4 * factor), [255, 0, 255]),
            (rect.maxX - inset, rect.minY + inset, [0, 255, 0]),
            (rect.minX + inset, rect.maxY - inset, [255, 0, 0]),
            (rect.maxX - inset, rect.maxY - inset, [0, 255, 255])
        ]
        for (x, y, expected) in corners {
            let sample = try XCTUnwrap(image.cropping(to: CGRect(x: floor(x), y: floor(y), width: 1, height: 1)))
            var rgba = [UInt8](repeating: 0, count: 4)
            try rgba.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1,
                    bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            XCTAssertTrue(zip(rgba, expected).allSatisfy { abs(Int($0) - $1) <= 55 },
                          "\(name) missing corner \(expected) at \(x), \(y) in \(window), found \(rgba)")
        }
    }

    func testWholeDesktopAfterRotation() async throws {
        try open(true, extra: ["-fillDesktop", "YES"])
        login("Screen")
        let menu = app.buttons["screenRoute"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        try assertEntireDesktop("Upgraded session")
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { if device.orientation != original { device.orientation = original } }
        let window = app.windows.firstMatch
        let start = window.frame.width
        device.orientation = original.isLandscape ? .portrait : .landscapeRight
        try await Task.sleep(for: .seconds(2))
        XCTAssertNotEqual(window.frame.width, start)
        try assertEntireDesktop("Rotated desktop")
        device.orientation = original
        try await Task.sleep(for: .seconds(2))
        try assertEntireDesktop("Rotated back")
        #if targetEnvironment(simulator) && compiler(>=6.4)
        if #available(iOS 27.1, *), let hinge = device.hinge {
            let angle = hinge.angle
            defer { if abs(hinge.angle - angle) > 0.05 { hinge.angle = angle } }
            hinge.angle = angle > .pi / 2 ? 0 : .pi
            try await Task.sleep(for: .seconds(2))
            XCTAssertNotEqual(window.frame.width, start)
            try assertEntireDesktop("Switched displays")
            hinge.angle = angle
            try await Task.sleep(for: .seconds(2))
            XCTAssertEqual(window.frame.width, start)
            try assertEntireDesktop("Original display")
        }
        #endif
        app.buttons["Disconnect"].tap()
    }

    func testFloatingScreenFillAndFit() throws {
        try open(true)
        login("Screen")
        let menu = app.buttons["screenRoute"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        try assertEntireDesktop("Initial fit")
        menu.tap()
        app.buttons["Fill screen"].tap()
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 4))
        snapshot("Filled desktop")
        let window = app.windows.firstMatch
        let center = window.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.54))
        center.press(forDuration: 0.04, thenDragTo: window.coordinate(withNormalizedOffset: .init(dx: 0.06, dy: 0.02)))
        snapshot("Desktop at edge")
        menu.tap()
        let reset = app.buttons["resetZoom"]
        XCTAssertTrue(reset.waitForExistence(timeout: 4))
        reset.tap()
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 4))
        snapshot("Reset desktop")
        menu.tap()
        XCTAssertTrue(app.buttons["Fit entire screen"].waitForExistence(timeout: 4))
        app.buttons["Fit entire screen"].tap()
        XCTAssertTrue(app.buttons["Keyboard"].wait(for:\.isHittable, toEqual:true,timeout:4))
        try assertEntireDesktop("Fitted desktop")
        menu.tap()
        app.buttons["Fill screen"].tap()
        XCTAssertTrue(app.buttons["Use direct touch"].wait(for:\.isHittable, toEqual:true,timeout:4))
        snapshot("Restored fill")
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(app.buttons["connection.Studio"].waitForExistence(timeout: 6))
        login("Screen", trusted: true)
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        try assertEntireDesktop("Reconnected after fill")
        app.buttons["Disconnect"].tap()
    }
}

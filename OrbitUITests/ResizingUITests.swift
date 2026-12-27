import XCTest

extension OrbitUITests {
    /// Verify the hinge geometry independently of rotation.
    func resizeSession(_ label: String, control: String) async throws {
        let device = XCUIDevice.shared
        let visible = app.buttons[control].firstMatch
        XCTAssertTrue(visible.waitForExistence(timeout: 10))
        #if targetEnvironment(simulator) && compiler(>=6.4)
        if #available(iOS 27.1, *), let hinge = device.hinge {
            let original = hinge.angle
            let originalOrientation = device.orientation
            let display = label == "Screen" || label == "Tern"
            let steps: [(String, CGFloat, UIDeviceOrientation)] = [
                ("Cover", 0, .portrait), ("Open", .pi, .portrait),
                ("Book", .pi / 2, .portrait), ("Laptop", .pi / 2, .landscapeRight),
                ("Refold", 0, .portrait)
            ]
            var sizes: [String: CGSize] = [:]
            for (name, angle, orientation) in steps {
                if device.orientation != orientation { device.orientation = orientation }
                if name == "Open" {
                    // Activate the inner screen before flattening the fold.
                    hinge.angle = .pi / 2
                    try await Task.sleep(for: .milliseconds(1800))
                }
                hinge.angle = angle
                try await Task.sleep(for: .milliseconds(1500))
                XCTAssertEqual(hinge.angle, angle, accuracy: 0.05)
                let divided = name == "Book" || name == "Laptop"
                let companion = app.buttons["foldMinimize"]
                if divided { XCTAssertTrue(companion.waitForExistence(timeout: 4)) }
                else { XCTAssertFalse(companion.exists) }
                let frame = app.windows.firstMatch.frame
                sizes[name] = frame.size
                print("ORBIT_DUO \(label) \(name) angle=\(hinge.angle) bounds=\(frame.size) divided=\(companion.exists)")
                XCTAssertTrue(visible.isHittable, "\(label) \(name) controls must be usable")
                XCTAssertTrue(app.buttons["Keyboard"].firstMatch.isHittable)
                if divided {
                    XCTAssertFalse(companion.frame.intersects(visible.frame))
                    XCTAssertFalse(companion.frame.intersects(app.buttons["Keyboard"].firstMatch.frame))
                }
                if display {
                    if app.buttons["Use direct touch"].exists { app.buttons["Use direct touch"].tap() }
                    let point: CGVector
                    if !divided { point = CGVector(dx: 0.47, dy: 0.48) }
                    else if frame.width > frame.height { point = CGVector(dx: 0.25, dy: 0.48) }
                    else { point = CGVector(dx: 0.48, dy: 0.25) }
                    let target = app.windows.firstMatch.coordinate(withNormalizedOffset: point)
                    print("ORBIT_POINTER \(name) \(target.screenPoint)")
                    target.tap()
                    // Allow the single-tap recognizer to finish before resizing.
                    try await Task.sleep(for: .milliseconds(650))
                }
                let keyboard = app.buttons["Keyboard"].firstMatch
                keyboard.tap()
                if display {
                    XCTAssertTrue(app.buttons["Command"].waitForExistence(timeout: 4))
                    let keys = label == "Screen" ? ["Cover":"1", "Open":"2", "Book":"3", "Laptop":"4", "Refold":"5"] :
                        ["Cover":"6", "Open":"7", "Book":"8", "Laptop":"9", "Refold":"0"]
                    let digit = try XCTUnwrap(keys[name])
                    app.typeText(digit)
                } else {
                    app.typeText("duo-" + name.lowercased() + "\n")
                }
                try await Task.sleep(for: .milliseconds(300))
                snapshot("Duo " + label + name + "Keyboard")
                let hide = display ? app.buttons["hideMacKeyboard"] : app.buttons["hideTerminalKeyboard"]
                XCTAssertTrue(hide.isHittable, "\(label) \(name) must allow dismissing the keyboard")
                hide.tap()
                try await Task.sleep(for: .milliseconds(650))
                XCTAssertTrue(visible.wait(for: \.isHittable, toEqual: true, timeout: 3))
                snapshot("Duo " + label + name)
            }
            XCTAssertNotEqual(sizes["Open"], sizes["Cover"])
            XCTAssertNotEqual(sizes["Book"], sizes["Laptop"])
            XCTAssertEqual(sizes["Refold"], sizes["Cover"])
            if display { app.buttons["Use trackpad"].tap() }
            if device.orientation != originalOrientation { device.orientation = originalOrientation }
            if abs(original - hinge.angle) > 0.05 {
                if original > .pi / 2 && hinge.angle < .pi / 2 {
                    hinge.angle = .pi / 2
                    try await Task.sleep(for: .milliseconds(1800))
                }
                hinge.angle = original
                try await Task.sleep(for: .milliseconds(1500))
                XCTAssertEqual(hinge.angle, original, accuracy: 0.05)
                XCTAssertTrue(visible.wait(for: \.isHittable, toEqual: true, timeout: 4))
            }
            return
        }
        #endif
        XCTAssertNil(requestedPose)
        let original = device.orientation
        defer { device.orientation = original }
        let before = app.windows.firstMatch.frame.size
        let startedWide = before.width > before.height
        device.orientation = startedWide ? .portrait : .landscapeRight
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertNotEqual(app.windows.firstMatch.frame.size, before)
        XCTAssertTrue(visible.isHittable)
        snapshot((startedWide ? "Portrait " : "Landscape ") + label)
        device.orientation = original
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(visible.isHittable)
    }

    func testResizeWhileConnected() async throws {
        try open(true)
        login("SSH")
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
        app.buttons["Trust and connect"].tap()
        try await resizeSession("SSH", control: "Terminal options")
        app.buttons["Keyboard"].tap()
        app.typeText("size\n")
        app.buttons["Disconnect"].tap()
        login("Screen", trusted: true)
        try await resizeSession("Screen", control: "Session controls")
        app.buttons["Use direct touch"].tap()
        XCTAssertTrue(app.buttons["Use trackpad"].waitForExistence(timeout: 4))
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(app.buttons["connection.Studio"].waitForExistence(timeout: 5))
    }
}

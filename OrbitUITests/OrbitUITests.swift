import XCTest

@MainActor
final class OrbitUITests: XCTestCase {
    let app = XCUIApplication()
    var fixturePassword: String { ProcessInfo.processInfo.environment["ORBIT_FIXTURE_PASSWORD"] ?? "" }

    var requestedPose: String? { ProcessInfo.processInfo.environment["ORBIT_DUO_POSE"] }

    func open(_ fixture: Bool = false, gallery: Bool = false, sparks: Bool = false, extra: [String] = []) throws {
        continueAfterFailure = false
        var adjustedHinge = false
        #if targetEnvironment(simulator) && compiler(>=6.4)
        if #available(iOS 27.1, *), let hinge = XCUIDevice.shared.hinge {
            let target: CGFloat = requestedPose == "open" ? .pi : 0
            if XCUIDevice.shared.orientation != .portrait { XCUIDevice.shared.orientation = .portrait }
            if abs(hinge.angle - target) > 0.05 {
                if target == .pi && hinge.angle < .pi / 2 {
                    hinge.angle = .pi / 2
                    RunLoop.current.run(until: Date().addingTimeInterval(1.8))
                }
                hinge.angle = target
                // CoreSimulator animates a hinge command after the setter returns.
                let deadline = Date().addingTimeInterval(6)
                while abs(hinge.angle - target) > 0.05 && Date() < deadline {
                    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
                }
            }
            XCTAssertEqual(hinge.angle, target, accuracy: 0.05)
            adjustedHinge = true
        }
        #endif
        if let pose = requestedPose {
            XCTAssertTrue(adjustedHinge, "Requested Duo \(pose), but no simulator hinge is available")
        }
        app.launchEnvironment["ORBIT_TEST_LIBRARY"] = UUID().uuidString
        if let requestedPose { app.launchEnvironment["ORBIT_DUO_POSE"] = requestedPose }
        app.launchArguments = ["-orbit-ui-test"] + extra
        if fixture {
            try XCTSkipIf(fixturePassword.isEmpty, "Start the test server with Tools/test.sh.")
            try XCTSkipUnless(ProcessInfo.processInfo.environment["ORBIT_LOOPBACK"] == "1", "Start Tools/test.sh for live tests.")
            app.launchArguments.append("-orbit-fixture")
        }
        if gallery { app.launchArguments.append("-orbit-gallery") }
        if sparks { app.launchArguments.append("-orbit-sparks") }
        app.launch()
    }

    func navigate(to title: String) {
        // On the cover the system exposes tabs as buttons in a vertical rail.
        let tab = app.buttons[title].firstMatch
        if tab.waitForExistence(timeout: 2) && tab.isHittable { tab.tap(); return }
        let sidebar = app.buttons["sidebar." + title]
        if !sidebar.isHittable && app.buttons["Show Sidebar"].exists {
            app.buttons["Show Sidebar"].tap()
        }
        XCTAssertTrue(sidebar.waitForExistence(timeout: 4))
        sidebar.tap()
    }

    func snapshot(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func revealEditorField(_ field: XCUIElement) {
        let form = app.collectionViews.firstMatch
        for _ in 0..<8 {
            if field.exists && field.isHittable { return }
            let start = form.coordinate(withNormalizedOffset: .init(dx: 0.07, dy: 0.80))
            let end = form.coordinate(withNormalizedOffset: .init(dx: 0.07, dy: 0.32))
            start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.12)
        }
        XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 3))
    }

    func openConnection() {
        let tile = app.buttons["connection.Studio"]
        XCTAssertTrue(tile.waitForExistence(timeout: 6))
        tile.tap()
        XCTAssertTrue(app.buttons["connect.Screen"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["connect.SSH"].exists)
        XCTAssertTrue(app.buttons["connect.Tern"].exists)
        XCTAssertTrue(app.buttons["connect.OMP"].exists)
    }

    func tapService(_ button: String) {
        let action = app.buttons["connect." + button]
        XCTAssertTrue(action.waitForExistence(timeout: 8))
        let window = app.windows.firstMatch
        for _ in 0..<6 {
            if action.isHittable && action.frame.midY < window.frame.maxY - 18 { break }
            let start = window.coordinate(withNormalizedOffset: .init(dx: 0.52, dy: 0.77))
            let end = window.coordinate(withNormalizedOffset: .init(dx: 0.52, dy: 0.41))
            start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.12)
        }
        XCTAssertTrue(action.isHittable)
        action.tap()
    }

    func login(_ button: String, trusted: Bool = false) {
        openConnection()
        tapService(button)
        if button == "Screen" || button == "Tern" { signInToScreen(trusted: trusted) }
        else { signIn() }
    }

    func signInToScreen(trusted: Bool = false) {
        XCTAssertTrue(app.staticTexts["Sign in to the SSH tunnel"].waitForExistence(timeout: 5))
        signIn()
        XCTAssertTrue(app.staticTexts["VNC password"].waitForExistence(timeout: 5))
        signIn()
        if !trusted {
            XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
            app.buttons["Trust and connect"].tap()
        }
    }

    func signIn() {
        let password = app.secureTextFields["password"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["remember"].switches.firstMatch.value as? String, "0")
        password.tap()
        password.typeText(fixturePassword)
        app.buttons["submit"].tap()
    }
}

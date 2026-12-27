import XCTest

extension OrbitUITests {
    func testSSHKeySetup() throws {
        try open(true, extra: ["-orbit-key-user"])
        login("SSH")
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
        app.buttons["Trust and connect"].tap()
        XCTAssertTrue(app.buttons["offerSSHKey"].waitForExistence(timeout: 8))
        app.buttons["offerSSHKey"].tap()
        XCTAssertTrue(app.buttons["createSSHKey"].waitForExistence(timeout: 4))
        app.buttons["createSSHKey"].tap()
        XCTAssertTrue(app.buttons["copySSHKey"].waitForExistence(timeout: 8))
        app.buttons["copySSHKey"].tap()
        XCTAssertTrue(app.buttons["copySSHKey"].label.contains("copied"))
        let verify = app.buttons["verifySSHKey"]
        for _ in 0..<3 where !verify.exists || !verify.isHittable {
            let window = app.windows.firstMatch
            let from = window.coordinate(withNormalizedOffset: .init(dx: 0.55, dy: 0.77))
            from.press(forDuration: 0.15, thenDragTo: window.coordinate(withNormalizedOffset: .init(dx: 0.55, dy: 0.35)))
        }
        XCTAssertTrue(verify.waitForExistence(timeout: 4))
        XCTAssertTrue(verify.isEnabled)
        verify.tap()
        XCTAssertTrue(app.staticTexts["Verified. New connections will use this device key."].waitForExistence(timeout: 8))
        // Reveal the dismissal control after scrolling the setup sheet.
        let done = app.buttons["Done"]
        if !done.exists || !done.isHittable {
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: .init(dx: 0.45, dy: 0.32)).press(forDuration: 0.14,
                thenDragTo: window.coordinate(withNormalizedOffset: .init(dx: 0.45, dy: 0.84)))
        }
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        done.tap()
        XCTAssertTrue(app.buttons["Terminal options"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["offerSSHKey"].exists)
    }
}

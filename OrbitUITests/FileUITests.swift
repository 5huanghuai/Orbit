import XCTest

extension OrbitUITests {
    private func browseProjects() throws {
        try open(true)
        login("Files")
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 7))
        app.buttons["Trust and connect"].tap()
        let projects = app.buttons["file.Projects"]
        XCTAssertTrue(projects.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["file..config"].exists)
        snapshot("Files Home")
        projects.tap()
        XCTAssertTrue(app.buttons["file.Hello.swift"].waitForExistence(timeout: 7))
        snapshot("Files Project")
    }

    func testFileBrowserNavigation() throws {
        try browseProjects()
        app.buttons["fileLayout"].tap()
        XCTAssertTrue(app.buttons["file.Orbit"].waitForExistence(timeout: 4))
        snapshot("Files List")
        app.buttons["file.Orbit"].tap()
        XCTAssertTrue(app.buttons["file.Main.swift"].waitForExistence(timeout: 5))
        app.buttons["fileBack"].tap()
        XCTAssertTrue(app.buttons["file.Hello.swift"].waitForExistence(timeout: 6))
        app.buttons["fileLayout"].tap()
        app.buttons["selectFiles"].tap()
        app.buttons["file.Hello.swift"].tap()
        app.buttons["file.Empty.txt"].tap()
        XCTAssertTrue(app.buttons["saveSelection"].isEnabled)
        snapshot("Files Selection")
        app.buttons["Done"].tap()
        app.buttons["fileAdd"].tap()
        app.buttons["New Folder"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText("Duo Work")
        app.alerts.buttons["Create"].tap()
        XCTAssertTrue(app.buttons["file.Duo Work"].waitForExistence(timeout: 7))
        app.textFields["fileSearch"].tap()
        app.textFields["fileSearch"].typeText("swift")
        XCTAssertTrue(app.buttons["file.Hello.swift"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["file.Empty.txt"].exists)
    }

    func testFilesFolderPicker() throws {
        try browseProjects()
        app.buttons["file.Orbit"].tap()
        let folder = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'file.Sources-'")).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 6))
        let name = folder.label
        app.buttons["selectFiles"].tap()
        folder.tap()
        app.buttons["saveSelection"].tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Save to Files' AND identifier != 'saveSelection'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 9))
        XCTAssertTrue(save.wait(for: \.isHittable, toEqual: true, timeout: 7))
        save.tap()
        XCTAssertTrue(app.buttons["fileAdd"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["fileAdd"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.buttons["fileAdd"].tap()
        app.buttons["Upload Folder"].tap()
        let source = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        source.tap()
        if app.buttons["Open"].firstMatch.waitForExistence(timeout: 3) {
            app.buttons["Open"].firstMatch.tap()
        }
        let upload = app.buttons["Upload Folder"].firstMatch
        XCTAssertTrue(upload.waitForExistence(timeout: 6))
        upload.tap()
        let returned = app.buttons["file." + name + " 2"]
        XCTAssertTrue(returned.waitForExistence(timeout: 10))
        returned.tap()
        XCTAssertTrue(app.buttons["file.Module.swift"].waitForExistence(timeout: 5))
    }

    func testFilesPickerRoundTrip() throws {
        try browseProjects()
        let project = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'file.OrbitDemo-'")).firstMatch
        XCTAssertTrue(project.waitForExistence(timeout: 6))
        let name = project.label
        project.tap()
        let text = app.staticTexts["fileContents"]
        XCTAssertTrue(text.waitForExistence(timeout: 6))
        XCTAssertTrue(text.label.contains("Hello, Orbit!"))
        snapshot("Files Swift")
        app.buttons["exportFile"].tap()
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        snapshot("Files Destination")
        XCTAssertTrue(save.wait(for: \.isHittable, toEqual: true, timeout: 6))
        save.tap()
        let export = app.buttons["exportFile"]
        XCTAssertTrue(export.wait(for: \.label, toEqual: "Saved to Files", timeout: 15))
        XCTAssertTrue(app.buttons["Done"].wait(for: \.isHittable, toEqual: true, timeout: 7))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["fileAdd"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.buttons["fileAdd"].tap()
        app.buttons["Upload Files"].tap()
        let source = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        snapshot("Files Source")
        source.tap()
        if app.buttons["Open"].firstMatch.waitForExistence(timeout: 3) { app.buttons["Open"].firstMatch.tap() }
        let duplicate = app.buttons["file." + (name as NSString).deletingPathExtension + " 2.swift"]
        XCTAssertTrue(duplicate.waitForExistence(timeout: 10))
        snapshot("Files Uploaded")
        duplicate.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 6))
        XCTAssertTrue(text.label.contains("Hello, Orbit!"))
    }
}

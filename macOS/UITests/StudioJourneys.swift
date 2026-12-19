import CryptoKit
import Foundation
import XCTest

@MainActor
final class StudioJourneys: XCTestCase {
    private let files = FileManager.default
    private var root: URL!
    private var app: XCUIApplication!
    private var mockData: URL { root.appending(path: "data") }
    private var profile: URL { root.appending(path: "profile") }
    // The sandboxed runner quarantines files it writes, so Studio runs the mock from the test bundle.
    private var executable: URL { Bundle(for: Self.self).resourceURL!.appending(path: "mock-engine/resut") }
    private var mainWindow: XCUIElement { app.windows["Resut Studio"] }
    private var settingsWindow: XCUIElement {
        app.windows.containing(.button, identifier: "Apply").firstMatch
    }

    override func tearDown() async throws {
        app?.terminate()
        if let root { try files.removeItem(at: root) }
    }

    func testFirstRunAndSettingsLabels() throws {
        try launch()
        try wait("Studio shows first-run guidance") {
            self.staticText(in: self.mainWindow, containing: "Studio needs the Resut Engine").exists
        }
        XCTAssertTrue(mainWindow.links["Open Engine README"].exists)
        XCTAssertTrue(mainWindow.buttons["Choose resut…"].exists)

        try openSettings()
        let settings = settingsWindow
        for name in ["Path to resut", "RESUT_MODEL_STORE_ROOT", "RESUT_DATA_ROOT",
                     "RESUT_RUNTIME_ROOT", "RESUT_MEMORY_BUDGET_BYTES"] {
            XCTAssertTrue(settings.textFields[name].exists, "Missing field label: \(name)")
        }
        XCTAssertTrue(settings.buttons["Choose resut…"].exists)
        let apply = settings.buttons["Apply"]
        let budget = settings.textFields["RESUT_MEMORY_BUDGET_BYTES"]
        replace(budget, with: "invalid")
        apply.click()
        let error = staticText(in: settings, containing: "Enter a positive memory budget in bytes")
        try wait("Settings reports the invalid budget") { error.exists }
        replace(budget, with: "4096")
        try wait("Editing the budget clears the previous error") { !error.exists }
    }

    func testGenerateSaveAndCancel() throws {
        try launch()
        try connect()
        replace(prompt, with: "A pear")
        let generate = mainWindow.buttons["Generate"]
        let preview = mainWindow.images["Generated image"]
        let savePNG = mainWindow.buttons["Save PNG…"]
        generate.click()
        try wait("The generated preview can be saved") { preview.exists && savePNG.isEnabled }
        savePNG.click()
        try wait("The native save panel opens") {
            let save = self.panel(containingButton: "Save").buttons["Save"]
            return save.exists && save.isEnabled && save.isHittable
        }
        panel(containingButton: "Save").buttons["Save"].click()
        let saved = profile.appending(path: "A-pear-03387165.png")
        try wait("Studio writes the PNG and returns to the main window") {
            self.files.fileExists(atPath: saved.path) && !self.panel(containingButton: "Save").exists
                && generate.isEnabled && generate.isHittable
        }
        let digest = SHA256.hash(data: try Data(contentsOf: saved)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, "03387165ffd909039b63abd8deecb012b8881296a019fd4dfdcf26e47814ff4b")

        try scenario("cancel")
        generate.click()
        let cancel = mainWindow.buttons["Cancel"]
        try wait("The mock job can be cancelled") {
            cancel.exists && cancel.isEnabled && self.files.fileExists(atPath: self.mockData.appending(path: "active").path)
        }
        cancel.click()
        try wait("The job ends as Cancelled") {
            self.staticText(in: self.mainWindow, containing: "Cancelled").exists && !cancel.isEnabled
        }
        XCTAssertTrue(preview.exists)
    }

    func testKeyboardGenerationAndMainWindowLabels() throws {
        try launch()
        try connect()
        for name in ["Refresh", "Stop", "Generate", "Cancel", "Save PNG…", "Prompt History", "Swap width and height"] {
            XCTAssertTrue(mainWindow.buttons[name].exists, "Missing button label: \(name)")
        }
        for name in ["Width", "Height", "Seed"] {
            XCTAssertTrue(mainWindow.textFields[name].exists, "Missing field label: \(name)")
        }
        XCTAssertTrue(mainWindow.textFields.matching(NSPredicate(format: "label BEGINSWITH %@", "Steps (")).firstMatch.exists)
        XCTAssertTrue(mainWindow.popUpButtons["Model"].exists)
        XCTAssertTrue(mainWindow.popUpButtons["Precision"].exists)
        XCTAssertTrue(mainWindow.popUpButtons["Aspect ratio"].exists)
        XCTAssertTrue(mainWindow.popUpButtons["Size"].exists)
        XCTAssertTrue(mainWindow.switches["Lock seed"].exists || mainWindow.checkBoxes["Lock seed"].exists)
        for label in ["Preview", "Metrics", "Provenance"] {
            // macOS reports these radio buttons as tabs to XCUITest.
            XCTAssertTrue(mainWindow.tabs[label].exists || mainWindow.radioButtons[label].exists, "Missing tab label: \(label)")
        }

        XCTAssertTrue(prompt.exists)
        // After Settings closes, Tab reaches the prompt without the pointer.
        for _ in 0..<8 where !hasFocus(prompt) { app.typeKey(.tab, modifierFlags: []) }
        XCTAssertTrue(hasFocus(prompt), "Tab does not reach the prompt")
        app.typeText("A pear by a window")
        try wait("Typing without clicking edits the prompt") {
            self.prompt.value as? String == "A pear by a window"
        }
        app.typeKey(.return, modifierFlags: .command)
        try wait("Command-Return generates an image") { self.mainWindow.images["Generated image"].exists }
        let request = try Data(contentsOf: mockData.appending(path: "request"))
        let submitted = try XCTUnwrap(JSONSerialization.jsonObject(with: request) as? [String: Any])
        XCTAssertEqual(submitted["prompt"] as? String, "A pear by a window")
    }

    func testSizePresetAndPromptHistoryRestore() throws {
        try launch()
        try connect()
        let width = mainWindow.textFields["Width"]
        let height = mainWindow.textFields["Height"]
        let generate = mainWindow.buttons["Generate"]
        let history = profile.appending(path: "prompt-history.json")
        replace(prompt, with: "A pear")
        replace(width, with: "257")
        generate.click()
        try wait("Studio rejects invalid dimensions") {
            self.staticText(in: self.mainWindow, containing: "advertised limits").exists
        }
        XCTAssertFalse(files.fileExists(atPath: history.path))

        width.click()
        XCTAssertTrue(hasFocus(width))
        mainWindow.popUpButtons["Aspect ratio"].click()
        let ratio = app.menuItems["3:2"]
        try wait("The aspect ratio picker offers 3:2") { ratio.exists && ratio.isHittable }
        ratio.click()
        try wait("The ratio selects the closest valid size for the typed area") {
            width.value as? String == "768" && height.value as? String == "512"
        }
        width.click()
        XCTAssertTrue(hasFocus(width))
        mainWindow.popUpButtons["Size"].click()
        let medium = app.menuItems["Medium · 1152 × 768"]
        try wait("The 3:2 preset is available") { medium.exists && medium.isHittable }
        medium.click()
        try wait("The 3:2 preset sets both dimensions") {
            width.value as? String == "1152" && height.value as? String == "768"
        }
        generate.click()
        try wait("The mock job is acknowledged and produces a preview") {
            self.files.fileExists(atPath: history.path) && self.mainWindow.images["Generated image"].exists && generate.isEnabled
        }

        let request = mockData.appending(path: "request")
        let submitted = try Data(contentsOf: request)
        let settings = try XCTUnwrap(JSONSerialization.jsonObject(with: submitted) as? [String: Any])
        XCTAssertEqual(settings["width"] as? Int, 1152)
        XCTAssertEqual(settings["height"] as? Int, 768)
        replace(prompt, with: "A different prompt")
        mainWindow.buttons["Swap width and height"].click()
        try wait("Swap reverses both dimensions") {
            width.value as? String == "768" && height.value as? String == "1152"
        }
        mainWindow.buttons["Prompt History"].click()
        let search = app.textFields["Search History"]
        try wait("The history popover opens") { search.exists }
        replace(search, with: "pear")
        let restore = app.buttons.matching(identifier: "Restore history entry").firstMatch
        try wait("The saved prompt can be restored") { restore.exists && restore.isHittable }
        restore.click()
        try wait("History restores the prompt and both dimensions") {
            self.prompt.value as? String == "A pear" &&
                width.value as? String == "1152" && height.value as? String == "768"
        }
        XCTAssertEqual(try Data(contentsOf: request), submitted)
    }

    func testModelPlanCancelResumeAndRemove() throws {
        try launch(scenario: "models-list-wait")
        try connect()
        let open = mainWindow.buttons["Open Models"]
        try wait("Studio offers Models before the first installation") { open.exists && open.isHittable }
        open.click()
        let models = app.windows["Models"]
        let source = models.textFields["Hugging Face link or owner/name"]
        try wait("Models opens") { source.exists && source.isHittable }
        let cancelCheck = models.buttons["Cancel Model Check"]
        try wait("The initial inventory is still checking") { cancelCheck.exists && cancelCheck.isHittable }
        XCTAssertTrue(staticText(in: models, containing: "Checking…").exists)
        XCTAssertFalse(models.buttons["Install…"].exists)
        cancelCheck.click()
        try wait("Cancelled inventory does not imply a missing installation") {
            self.staticText(in: models, containing: "Unknown").exists && !models.buttons["Install…"].exists
        }
        try scenario("models")
        models.buttons["Refresh Installed Models"].click()
        try wait("The first completed inventory offers installation") { models.buttons["Install…"].firstMatch.exists }
        replace(source, with: "black-forest-labs/FLUX.2-klein-4B")
        models.buttons["Check Link"].click()
        let download = models.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Download and Install (")).firstMatch
        try wait("The download plan displays the license") {
            self.staticText(in: models, containing: "Apache-2.0").exists && download.isEnabled
        }
        let store = profile.appending(path: "store")
        XCTAssertFalse(files.fileExists(atPath: store.path))
        download.click()
        let cancel = models.buttons["Cancel Installation"]
        try wait("The Engine reports download progress") {
            cancel.exists && cancel.isEnabled && self.files.fileExists(atPath: store.appending(path: "partial").path)
        }
        cancel.click()
        let resume = models.buttons["Resume Download and Install"]
        try wait("The download can be resumed") { resume.exists && resume.isEnabled }
        XCTAssertFalse(files.fileExists(atPath: store.appending(path: "installed").path))
        resume.click()
        let consent = models.buttons["Stop, Change, and Restart"]
        try wait("Publishing requires permission to stop the idle Engine") { consent.exists && consent.isEnabled }
        XCTAssertTrue(files.fileExists(atPath: mockData.appending(path: "running").path))
        models.buttons["Keep Engine Running"].click()
        models.buttons["Check Link"].click()
        let install = models.buttons["Install"]
        try wait("Fully staged files can be installed without a download") {
            install.exists && install.isEnabled && !download.exists
        }
        install.click()
        try wait("Staged-only installation still requires stop consent") { consent.exists && consent.isEnabled }
        consent.click()
        try wait("The conversion installs and the Engine restarts") {
            self.staticText(in: models, containing: "Model installation completed").exists &&
                self.files.fileExists(atPath: store.appending(path: "installed").path) &&
                self.files.fileExists(atPath: self.mockData.appending(path: "running").path)
        }
        models.buttons["Check Link"].click()
        try wait("An installed precision has no download action") {
            self.staticText(in: models, containing: "Already installed").exists && !download.exists
        }
        models.descendants(matching: .any)["Manage FLUX.2-klein-4B"].firstMatch.click()
        let removeItem = app.menuItems["Remove Entire Model…"]
        try wait("The model can be removed") { removeItem.exists && removeItem.isHittable }
        removeItem.click()
        let remove = panel(containingButton: "Remove").buttons["Remove"]
        try wait("Model removal requires confirmation") { remove.exists && remove.isEnabled }
        remove.click()
        try wait("The Engine must stop before removal") { consent.exists && consent.isEnabled }
        consent.click()
        try wait("The confirmed removal completes") {
            self.staticText(in: models, containing: "Model files removed").exists &&
                !self.files.fileExists(atPath: store.appending(path: "installed").path)
        }
    }

    func testEngineErrorAndBusyStopConfirmation() throws {
        try launch(scenario: "error:resource_refused")
        try connect()
        replace(prompt, with: "A pear")
        mainWindow.buttons["Generate"].click()
        let guidance = staticText(in: mainWindow, containing: "Try a smaller image")
        try wait("The refusal includes its next step") { guidance.exists }
        XCTAssertFalse(mainWindow.images["Generated image"].exists)

        try Data().write(to: mockData.appending(path: "queued"))
        let stop = mainWindow.buttons["Stop"]
        try wait("Studio can request a stop") { stop.exists && stop.isEnabled }
        stop.click()
        try wait("Stopping with queued work requires confirmation") {
            self.panel(containingButton: "Stop Engine").buttons["Cancel"].exists
        }
        panel(containingButton: "Stop Engine").buttons["Cancel"].click()
        try wait("Stop can be dismissed") {
            !self.panel(containingButton: "Stop Engine").exists && stop.isEnabled && stop.isHittable
        }
        XCTAssertTrue(files.fileExists(atPath: mockData.appending(path: "running").path))
        stop.click()
        try wait("Stop can be confirmed") {
            let confirm = self.panel(containingButton: "Stop Engine").buttons["Stop Engine"]
            return confirm.exists && confirm.isEnabled
        }
        panel(containingButton: "Stop Engine").buttons["Stop Engine"].click()
        try wait("The Engine reports stopped") { self.mainWindow.buttons["Start"].exists }
        XCTAssertFalse(files.fileExists(atPath: mockData.appending(path: "running").path))
    }

    private var prompt: XCUIElement {
        mainWindow.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d)",
                        "Prompt", XCUIElement.ElementType.textView.rawValue, XCUIElement.ElementType.textField.rawValue)
        ).firstMatch
    }

    private func hasFocus(_ element: XCUIElement) -> Bool {
        element.value(forKey: "hasKeyboardFocus") as? Bool == true
    }

    private func staticText(in container: XCUIElement, containing text: String) -> XCUIElement {
        container.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
    }

    private func panel(containingButton name: String) -> XCUIElement {
        let sheet = app.sheets.containing(.button, identifier: name).firstMatch
        if sheet.exists { return sheet }
        let dialog = app.dialogs.containing(.button, identifier: name).firstMatch
        if dialog.exists { return dialog }
        // A standalone NSSavePanel can appear as a window instead of a sheet.
        return app.windows.matching(NSPredicate(format: "label != %@ AND identifier != %@", "Resut Studio", "Resut Studio"))
            .containing(.button, identifier: name).firstMatch
    }

    private func launch(scenario value: String = "default") throws {
        continueAfterFailure = false
        let workspace = files.temporaryDirectory.appending(path: "StudioUI-\(UUID().uuidString)")
        try files.createDirectory(at: workspace, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        root = workspace
        try files.createDirectory(at: profile, withIntermediateDirectories: false)
        try files.createDirectory(at: mockData, withIntermediateDirectories: false)
        let resources = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
        try files.copyItem(at: resources.appending(path: "fixtures"), to: mockData.appending(path: "fixtures"))
        try scenario(value)

        let application = XCUIApplication()
        application.launchEnvironment["RESUT_STUDIO_REVIEW_PROFILE"] = profile.path
        application.launch()
        app = application
        let marker = profile.appending(path: "session/ui-test-ready")
        try wait("The app initialized its isolated profile") { self.files.fileExists(atPath: marker.path) }
        try wait("Studio’s main window appears") { self.mainWindow.exists }
    }

    private func connect() throws {
        try openSettings()
        let settings = settingsWindow
        let path = settings.textFields["Path to resut"]
        replace(path, with: executable.path)
        XCTAssertEqual(path.value as? String, executable.path)
        replace(settings.textFields["RESUT_DATA_ROOT"], with: mockData.path)
        let apply = settings.buttons["Apply"]
        apply.click()
        let selected = staticText(in: settings, containing: "0.1.3+mock.1")
        try wait("The selected mock build is checked in Settings") {
            selected.exists && !apply.isEnabled
        }
        app.typeKey("w", modifierFlags: .command)
        let start = mainWindow.buttons["Start"]
        try wait("Settings closes and Studio can start the mock Engine") {
            !settings.exists && start.exists && start.isEnabled && start.isHittable
        }
        start.click()
        let stop = mainWindow.buttons["Stop"]
        try wait("The mock Engine is ready") {
            stop.exists && stop.isEnabled
        }
    }

    private func openSettings() throws {
        app.typeKey(",", modifierFlags: .command)
        try wait("Settings opens") {
            let path = self.settingsWindow.textFields["Path to resut"]
            return path.exists && path.isHittable
        }
    }

    private func scenario(_ value: String) throws {
        try value.write(to: mockData.appending(path: "scenario"), atomically: true, encoding: .utf8)
    }

    private func replace(_ field: XCUIElement, with value: String) {
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(value)
    }

    private func wait(_ description: String, until condition: @escaping @MainActor () -> Bool) throws {
        let predicate = NSPredicate { _, _ in MainActor.assumeIsolated { condition() } }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        expectation.expectationDescription = description
        guard XCTWaiter.wait(for: [expectation], timeout: 10) == .completed else {
            throw JourneyTimeout(condition: description)
        }
    }

    private struct JourneyTimeout: LocalizedError {
        let condition: String
        var errorDescription: String? { "Timed out waiting for: \(condition)" }
    }
}

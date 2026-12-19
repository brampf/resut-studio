import AppKit
import CryptoKit
import Foundation
import XCTest

@MainActor
final class StudioJourneys: XCTestCase {
    private let files = FileManager.default
    private var root: URL!
    private var app: XCUIApplication!
    private var mockData: URL { profile.appending(path: "data") }
    private var profile: URL { root.appending(path: "profile") }
    // The sandboxed runner quarantines files it writes, so Studio runs the mock from the test bundle.
    private var executable: URL { Bundle(for: Self.self).resourceURL!.appending(path: "mock-engine/resut") }
    private var mainWindow: XCUIElement { app.windows.containing(.button, identifier: "New Image").firstMatch }
    private var settingsWindow: XCUIElement {
        app.windows.containing(.button, identifier: "Change Engine Location").firstMatch
    }
    private var storageSettingsWindow: XCUIElement {
        app.windows.containing(.button, identifier: "Change Model store").firstMatch
    }

    override func tearDown() async throws {
        app?.terminate()
        if let root { try files.removeItem(at: root) }
    }

    func testFirstRunAndSettingsLabels() throws {
        try launch()
        try wait("Studio shows first-run guidance") {
            self.staticText(in: self.mainWindow, containing: "Connect the Resut Engine").exists
        }
        XCTAssertTrue(mainWindow.links["Open Guide"].exists)
        XCTAssertTrue(mainWindow.buttons["Choose Engine…"].exists)

        try openSettings()
        let settings = settingsWindow
        XCTAssertTrue(settings.buttons["Change Engine Location"].exists)
        let advanced = settings.descendants(matching: .any)["Advanced"].firstMatch
        advanced.click()
        settings.buttons["Change Memory limit in bytes"].click()
        let editor = panel(containingButton: "Apply")
        let apply = editor.buttons["Apply"]
        let budget = editor.textFields["Memory limit in bytes"]
        try wait("The memory editor opens") { budget.exists && budget.isHittable }
        replace(budget, with: "invalid")
        apply.click()
        let error = staticText(in: editor, containing: "Enter a positive memory budget in bytes")
        try wait("Settings reports the invalid budget") { error.exists }
        replace(budget, with: "4096")
        try wait("Editing the budget clears the previous error") { !error.exists }
        editor.buttons["Cancel"].click()
        let storage = settings.descendants(matching: .any)["Storage"].firstMatch
        storage.click()
        try wait("Storage lists the model and cache locations") {
            self.app.buttons["Change Model store"].exists && self.app.buttons["Change Hugging Face cache"].exists
        }
    }

    func testCreateStartsStoppedEngineOnceThenSavesAndCancels() throws {
        try launch(connected: true)
        replace(prompt, with: "A pear")
        let generate = mainWindow.buttons["Create"]
        let preview = mainWindow.images["Generated image"]
        let savePNG = mainWindow.buttons["Save PNG"]
        XCTAssertFalse(files.fileExists(atPath: mockData.appending(path: "running").path))
        generate.click()
        try wait("The generated preview can be saved") { preview.exists && savePNG.isEnabled }
        XCTAssertEqual(try String(contentsOf: mockData.appending(path: "starts"), encoding: .utf8), "1")
        XCTAssertEqual(try String(contentsOf: mockData.appending(path: "attempts"), encoding: .utf8), "1")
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
            self.staticText(in: self.mainWindow, containing: "Creation cancelled").exists && !cancel.isEnabled
        }
        XCTAssertTrue(preview.exists)
    }

    func testKeyboardGenerationAndMainWindowLabels() throws {
        try launch(scenario: "review-result", connected: true, darkAppearance: true)
        for name in ["New Image", "Share", "Save PNG", "Details", "Create", "Aspect ratio and size", "More options"] {
            XCTAssertTrue(mainWindow.buttons[name].exists, "Missing button label: \(name)")
        }
        XCTAssertTrue(mainWindow.descendants(matching: .any)["Model"].firstMatch.exists)
        XCTAssertTrue(prompt.exists)
        for _ in 0..<12 where !hasFocus(prompt) { app.typeKey(.tab, modifierFlags: []) }
        XCTAssertTrue(hasFocus(prompt), "Tab does not reach the prompt")
        app.typeText("A pear")
        app.typeKey(.return, modifierFlags: .option)
        app.typeText("by a window")
        try wait("Option-Return inserts a new line") {
            self.prompt.value as? String == "A pear\nby a window"
        }
        XCTAssertFalse(files.fileExists(atPath: mockData.appending(path: "request").path))
        app.typeKey(.return, modifierFlags: [])
        try wait("Return generates an image") { self.mainWindow.images["Generated image"].exists }
        let request = try Data(contentsOf: mockData.appending(path: "request"))
        let submitted = try XCTUnwrap(JSONSerialization.jsonObject(with: request) as? [String: Any])
        XCTAssertEqual(submitted["prompt"] as? String, "A pear\nby a window")
        capture(mainWindow, named: "Finished image in dark appearance")

        mainWindow.buttons["More options"].click()
        let seedToggle = app.descendants(matching: .any)["Keep the same seed"].firstMatch
        try wait("More options is open") { seedToggle.exists && seedToggle.isHittable }
        capture(mainWindow, named: "More options popover")
        app.typeKey(.escape, modifierFlags: [])

        mainWindow.descendants(matching: .any)["Model"].firstMatch.click()
        let manageModels = app.menuItems["Manage Models…"].firstMatch
        try wait("The model menu is open") { manageModels.exists && manageModels.isHittable }
        capture(mainWindow, named: "Main window with model menu")
        let menu = app.menus.containing(.menuItem, identifier: "Manage Models…").firstMatch
        if menu.exists { capture(menu, named: "Model menu items") }
        app.typeKey(.escape, modifierFlags: [])

        mainWindow.buttons["Details"].click()
        let useSettings = mainWindow.buttons["Use These Settings"]
        try wait("Details is open") { useSettings.exists && useSettings.isHittable }
        capture(mainWindow, named: "Finished image with Details")

        try openSettings()
        capture(settingsWindow, named: "Engine settings")
        settingsWindow.descendants(matching: .any)["Storage"].firstMatch.click()
        try wait("Storage settings is open") { self.storageSettingsWindow.exists }
        capture(storageSettingsWindow, named: "Storage settings")
    }

    func testSizePresetAndPromptHistoryRestore() throws {
        try launch(connected: true)
        try engineCommand("Start Engine")
        let size = mainWindow.buttons["Aspect ratio and size"]
        let width = app.textFields["Width"]
        let height = app.textFields["Height"]
        let create = mainWindow.buttons["Create"]
        let history = profile.appending(path: "prompt-history.json")
        try wait("The Engine is ready") {
            self.files.fileExists(atPath: self.mockData.appending(path: "running").path) && size.isEnabled
        }
        replace(prompt, with: "A pear")
        size.click()
        try wait("Image size opens") { width.exists && width.isHittable }
        capture(mainWindow, named: "Aspect ratio and size popover")
        replace(width, with: "257")
        XCTAssertTrue(hasFocus(width))
        try wait("Studio rejects invalid dimensions") { !create.isEnabled }
        XCTAssertFalse(files.fileExists(atPath: history.path))

        app.buttons["3:2"].click()
        try wait("The ratio selects the closest valid size for the typed area") {
            width.value as? String == "768" && height.value as? String == "512"
        }
        width.click()
        app.buttons["Medium · 1152 × 768"].click()
        try wait("The preset sets both dimensions") {
            width.value as? String == "1152" && height.value as? String == "768"
        }
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.return, modifierFlags: .command)
        try wait("The finished image is saved in history") {
            self.files.fileExists(atPath: history.path) && self.mainWindow.images["Generated image"].exists && create.isEnabled
        }

        let request = mockData.appending(path: "request")
        let submitted = try Data(contentsOf: request)
        let settings = try XCTUnwrap(JSONSerialization.jsonObject(with: submitted) as? [String: Any])
        XCTAssertEqual(settings["width"] as? Int, 1152)
        XCTAssertEqual(settings["height"] as? Int, 768)
        size.click()
        app.buttons["Swap width and height"].click()
        try wait("Swap reverses both dimensions") {
            width.value as? String == "768" && height.value as? String == "1152"
        }
        app.typeKey(.escape, modifierFlags: [])
        mainWindow.buttons["New Image"].click()
        try engineCommand("Stop Engine")
        try wait("The Engine is stopped before restoring history") {
            !self.files.fileExists(atPath: self.mockData.appending(path: "running").path)
        }
        let row = staticText(in: mainWindow, containing: "A pear")
        try wait("The saved image is in the sidebar") { row.exists && row.isHittable }
        row.click()
        let openFull = mainWindow.buttons["Open Full Image"]
        try wait("History offers the full image while the Engine is stopped") {
            openFull.exists && openFull.isEnabled && self.prompt.value as? String == "A pear"
        }
        openFull.click()
        try wait("History restores the prompt and full image") {
            self.prompt.value as? String == "A pear" && self.mainWindow.images["Generated image"].exists
        }
        size.click()
        try wait("History restores both dimensions") {
            width.value as? String == "1152" && height.value as? String == "768"
        }
        XCTAssertEqual(try Data(contentsOf: request), submitted)
    }

    func testModelPlanCancelResumeAndRemove() throws {
        try launch(scenario: "models-list-wait", connected: true)
        try engineCommand("Start Engine")
        let open = mainWindow.buttons["Choose a Model…"]
        try wait("Studio offers Models before the first installation") { open.exists && open.isHittable }
        open.click()
        let models = app.windows["Models"]
        let add = models.buttons["Add from Link"]
        try wait("Models opens") { add.exists && add.isHittable }
        let cancelCheck = models.buttons["Cancel Model Check"]
        try wait("The initial inventory is still checking") { cancelCheck.exists && cancelCheck.isHittable }
        XCTAssertTrue(staticText(in: models, containing: "Checking…").exists)
        let installRow = models.buttons["Install FLUX.2 klein Full quality"]
        XCTAssertFalse(installRow.exists)
        cancelCheck.click()
        try wait("Cancelled inventory does not imply a missing installation") {
            self.staticText(in: models, containing: "Unknown").exists && !installRow.exists
        }
        try scenario("models")
        models.buttons["Refresh Installed Models"].click()
        try wait("The first completed inventory offers installation") { installRow.exists }
        add.click()
        let source = app.textFields["Hugging Face link or owner/name"]
        try wait("Add from Link opens a sheet") { source.exists && source.isHittable }
        replace(source, with: "black-forest-labs/FLUX.2-klein-4B")
        app.buttons["Check Link"].click()
        let download = app.buttons["Download and Install"]
        try wait("The checked installation includes the license and restart consent") {
            self.staticText(in: self.app, containing: "Apache-2.0").exists &&
                self.staticText(in: self.app, containing: "restart it after installing").exists && download.isEnabled
        }
        capture(models, named: "Models with installation confirmation")
        let store = profile.appending(path: "store")
        XCTAssertFalse(files.fileExists(atPath: store.path))
        download.click()
        let cancel = models.buttons["Cancel Installation"]
        try wait("The Engine reports download progress") {
            cancel.exists && cancel.isEnabled && self.files.fileExists(atPath: store.appending(path: "partial").path)
        }
        cancel.click()
        let resume = models.buttons["Resume FLUX.2 klein Full quality"]
        try wait("The download can be resumed") { resume.exists && resume.isEnabled }
        XCTAssertFalse(files.fileExists(atPath: store.appending(path: "installed").path))
        XCTAssertTrue(files.fileExists(atPath: mockData.appending(path: "running").path))
        resume.click()
        try wait("Resume checks the remaining transfer") { download.exists && download.isEnabled }
        download.click()
        let removeItem = models.buttons["Remove FLUX.2 klein Full quality"]
        try wait("The installation completes and the Engine restarts using the consent from the sheet") {
            removeItem.exists && removeItem.isEnabled &&
                self.files.fileExists(atPath: store.appending(path: "installed").path) &&
                self.files.fileExists(atPath: self.mockData.appending(path: "running").path)
        }
        removeItem.click()
        let remove = panel(containingButton: "Remove").buttons["Remove"]
        try wait("Model removal requires confirmation") { remove.exists && remove.isEnabled }
        remove.click()
        try wait("The confirmed removal completes") {
            self.staticText(in: models, containing: "Model files removed").exists && installRow.exists &&
                self.files.fileExists(atPath: self.mockData.appending(path: "running").path)
        }
    }

    func testEngineErrorAndBusyStopConfirmation() throws {
        try launch(scenario: "review-resource", connected: true)
        try engineCommand("Start Engine")
        let size = mainWindow.buttons["Aspect ratio and size"]
        try wait("The Engine is ready") { size.exists && size.isEnabled }
        size.click()
        let width = app.textFields["Width"]
        try wait("Image size opens") { width.exists }
        replace(width, with: "1536")
        replace(app.textFields["Height"], with: "1024")
        app.typeKey(.escape, modifierFlags: [])
        replace(prompt, with: "A pear")
        mainWindow.buttons["Create"].click()
        let guidance = staticText(in: mainWindow, containing: "This image is too large right now.")
        try wait("The refusal includes its next step") { guidance.exists }
        XCTAssertFalse(mainWindow.images["Generated image"].exists)
        let smaller = mainWindow.buttons["Use 1152 × 768"]
        XCTAssertTrue(smaller.exists)
        smaller.click()
        try wait("The suggested size creates an image") { self.mainWindow.images["Generated image"].exists }

        try Data().write(to: mockData.appending(path: "queued"))
        try engineCommand("Stop Engine")
        try wait("Stopping with queued work requires confirmation") {
            self.panel(containingButton: "Stop Engine").buttons["Cancel"].exists
        }
        panel(containingButton: "Stop Engine").buttons["Cancel"].click()
        try wait("Stop can be dismissed") {
            !self.panel(containingButton: "Stop Engine").exists
        }
        XCTAssertTrue(files.fileExists(atPath: mockData.appending(path: "running").path))
        try engineCommand("Stop Engine")
        try wait("Stop can be confirmed") {
            let confirm = self.panel(containingButton: "Stop Engine").buttons["Stop Engine"]
            return confirm.exists && confirm.isEnabled
        }
        panel(containingButton: "Stop Engine").buttons["Stop Engine"].click()
        try wait("The Engine stops") { !self.files.fileExists(atPath: self.mockData.appending(path: "running").path) }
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
        let alert = app.alerts.containing(.button, identifier: name).firstMatch
        if alert.exists { return alert }
        let sheet = app.sheets.containing(.button, identifier: name).firstMatch
        if sheet.exists { return sheet }
        let dialog = app.dialogs.containing(.button, identifier: name).firstMatch
        if dialog.exists { return dialog }
        // A standalone NSSavePanel can appear as a window instead of a sheet.
        return app.windows.matching(NSPredicate(format: "label != %@ AND identifier != %@", "Resut Studio", "Resut Studio"))
            .containing(.button, identifier: name).firstMatch
    }

    private func capture(_ element: XCUIElement, named name: String) {
        let attachment = XCTAttachment(screenshot: element.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(scenario value: String = "default", connected: Bool = false, darkAppearance: Bool = false) throws {
        continueAfterFailure = false
        let workspace = files.temporaryDirectory.appending(path: "StudioUI-\(UUID().uuidString)")
        try files.createDirectory(at: workspace, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        root = workspace
        try files.createDirectory(at: profile, withIntermediateDirectories: false)
        try files.createDirectory(at: mockData, withIntermediateDirectories: false)
        let resources = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
        try files.copyItem(at: resources.appending(path: "fixtures"), to: mockData.appending(path: "fixtures"))
        if value == "review-result" {
            let photo = try Data(contentsOf: resources.appending(path: "pear-1.jpg"))
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: photo))
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: mockData.appending(path: "review.png"))
        }
        try scenario(value)

        let application = XCUIApplication()
        application.launchEnvironment["RESUT_STUDIO_REVIEW_PROFILE"] = profile.path
        if connected { application.launchEnvironment["RESUT_STUDIO_UI_MOCK_CLI"] = executable.path }
        if darkAppearance { application.launchEnvironment["RESUT_STUDIO_REVIEW_APPEARANCE"] = "dark" }
        application.launch()
        app = application
        let marker = profile.appending(path: "session/ui-test-ready")
        try wait("The app initialized its isolated profile") { self.files.fileExists(atPath: marker.path) }
        try wait("Studio’s main window appears") { self.mainWindow.exists }
        if connected && !value.hasPrefix("models") {
            try wait("Studio can create with the stopped mock Engine") {
                self.mainWindow.buttons["Aspect ratio and size"].isEnabled
            }
        }
    }

    private func engineCommand(_ title: String) throws {
        app.menuBars.menuBarItems["Engine"].click()
        let action = app.menuItems[title]
        try wait("The Engine command is available") { action.exists && action.isEnabled }
        action.click()
    }

    private func openSettings() throws {
        app.typeKey(",", modifierFlags: .command)
        try wait("Settings opens") {
            let change = self.settingsWindow.buttons["Change Engine Location"]
            return change.exists && change.isHittable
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

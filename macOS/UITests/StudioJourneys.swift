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
    private var executable: URL { root.appending(path: "resut") }

    override func tearDown() async throws {
        app?.terminate()
        if let root { try files.removeItem(at: root) }
    }

    func testFirstRunAndSettingsLabels() throws {
        try launch()
        XCTAssertTrue(app.staticTexts["Studio needs the Resut Engine"].exists)
        XCTAssertTrue(app.links["Open Engine README"].exists)
        XCTAssertTrue(app.buttons["Choose resut…"].exists)

        try openSettings()
        for name in ["Path to resut", "RESUT_MODEL_STORE_ROOT", "RESUT_DATA_ROOT",
                     "RESUT_RUNTIME_ROOT", "RESUT_MEMORY_BUDGET_BYTES"] {
            XCTAssertTrue(app.textFields[name].exists, "Missing field label: \(name)")
        }
        XCTAssertTrue(app.buttons["Choose resut…"].exists)
        let apply = app.buttons["Apply"]
        let budget = app.textFields["RESUT_MEMORY_BUDGET_BYTES"]
        replace(budget, with: "invalid")
        apply.click()
        let error = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Enter a positive memory budget in bytes")).firstMatch
        try wait("Settings reports the invalid budget") { error.exists }
        replace(budget, with: "4096")
        try wait("Editing the budget clears the previous error") { !error.exists }
    }

    func testGenerateSaveAndCancel() throws {
        try launch()
        try connect()
        replace(prompt, with: "A pear")
        app.buttons["Generate"].click()
        try wait("The generated preview appears") { self.app.images["Generated image"].exists }
        app.buttons["Save PNG…"].click()
        let save = app.buttons["Save"]
        try wait("The native save panel opens") { save.exists && save.isEnabled }
        app.typeKey("g", modifierFlags: [.command, .shift])
        // Go to Folder uses the runner-owned directory and keeps the suggested name.
        app.typeKey("a", modifierFlags: .command)
        app.typeText(root.path)
        app.typeKey(.return, modifierFlags: [])
        try wait("The save panel accepts the destination") { save.exists && save.isEnabled }
        save.click()
        let saved = root.appending(path: "Resut-03387165.png")
        try wait("Studio writes the PNG") { self.files.fileExists(atPath: saved.path) }
        let digest = SHA256.hash(data: try Data(contentsOf: saved)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, "03387165ffd909039b63abd8deecb012b8881296a019fd4dfdcf26e47814ff4b")

        try scenario("cancel")
        app.buttons["Generate"].click()
        let cancel = app.buttons["Cancel"]
        try wait("The mock job can be cancelled") {
            cancel.isEnabled && self.files.fileExists(atPath: self.mockData.appending(path: "active").path)
        }
        cancel.click()
        try wait("The job ends as Cancelled") { self.app.staticTexts["Cancelled"].exists }
        XCTAssertTrue(app.images["Generated image"].exists)
    }

    func testKeyboardGenerationAndMainWindowLabels() throws {
        try launch()
        try connect()
        for name in ["Refresh", "Stop", "Generate", "Cancel", "Save PNG…"] {
            XCTAssertTrue(app.buttons[name].exists, "Missing button label: \(name)")
        }
        for name in ["Width", "Height", "Seed"] {
            XCTAssertTrue(app.textFields[name].exists, "Missing field label: \(name)")
        }
        XCTAssertTrue(app.popUpButtons["Model"].exists)
        XCTAssertTrue(app.checkBoxes["Lock seed"].exists || app.switches["Lock seed"].exists)
        for label in ["Preview", "Metrics", "Provenance"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch.exists)
        }

        XCTAssertTrue(prompt.exists)
        app.typeText("A pear by a window")
        try wait("Typing without clicking edits the prompt") {
            self.prompt.value as? String == "A pear by a window"
        }
        app.typeKey(.return, modifierFlags: .command)
        try wait("Command-Return generates an image") { self.app.images["Generated image"].exists }
        let request = try Data(contentsOf: mockData.appending(path: "request"))
        let submitted = try XCTUnwrap(JSONSerialization.jsonObject(with: request) as? [String: Any])
        XCTAssertEqual(submitted["prompt"] as? String, "A pear by a window")
    }

    func testEngineErrorAndBusyStopConfirmation() throws {
        try launch(scenario: "error:resource_refused")
        try connect()
        replace(prompt, with: "A pear")
        app.buttons["Generate"].click()
        let guidance = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Try a smaller image")).firstMatch
        try wait("The refusal includes its next step") { guidance.exists }
        XCTAssertFalse(app.images["Generated image"].exists)

        try Data().write(to: mockData.appending(path: "queued"))
        let stop = app.buttons["Stop"]
        let confirm = app.buttons["Stop Engine"]
        stop.click()
        try wait("Stopping with queued work requires confirmation") { confirm.exists }
        app.typeKey(.escape, modifierFlags: [])
        try wait("Stop can be dismissed") { !confirm.exists }
        XCTAssertTrue(files.fileExists(atPath: mockData.appending(path: "running").path))
        stop.click()
        try wait("Stop can be confirmed") { confirm.exists }
        confirm.click()
        try wait("The Engine reports stopped") { self.app.buttons["Start"].exists }
        XCTAssertFalse(files.fileExists(atPath: mockData.appending(path: "running").path))
    }

    private var prompt: XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d)",
                        "Prompt", XCUIElement.ElementType.textView.rawValue, XCUIElement.ElementType.textField.rawValue)
        ).firstMatch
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
        try files.copyItem(at: resources.appending(path: "ResutStudioMockCLI"), to: executable)
        try files.linkItem(at: executable, to: root.appending(path: "resutd"))
        try Data().write(to: root.appending(path: "mlx.metallib"))
        try scenario(value)

        let application = XCUIApplication()
        application.launchEnvironment["RESUT_STUDIO_REVIEW_PROFILE"] = profile.path
        application.launch()
        app = application
        let marker = profile.appending(path: "session/ui-test-ready")
        try wait("The app initialized its isolated profile") { self.files.fileExists(atPath: marker.path) }
        try wait("Studio’s main window appears") { application.windows["Resut Studio"].exists }
    }

    private func connect() throws {
        try openSettings()
        replace(app.textFields["Path to resut"], with: executable.path)
        replace(app.textFields["RESUT_DATA_ROOT"], with: mockData.path)
        app.buttons["Apply"].click()
        try wait("The selected mock build is checked in Settings") {
            self.app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "0.1.3+mock.1")).firstMatch.exists
        }
        app.typeKey("w", modifierFlags: .command)
        let start = app.buttons["Start"]
        try wait("Studio can start the mock Engine") { start.exists && start.isEnabled }
        start.click()
        try wait("The mock Engine is ready") {
            self.app.buttons["Stop"].exists && self.app.buttons["Stop"].isEnabled
        }
    }

    private func openSettings() throws {
        app.typeKey(",", modifierFlags: .command)
        try wait("Settings opens") { self.app.textFields["Path to resut"].exists }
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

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
        app.windows.containing(.button, identifier: "Change Studio’s own models").firstMatch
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
        let advanced = settings.disclosureTriangles["Advanced"]
        try wait("Advanced is a disclosure control") { advanced.exists && advanced.isHittable }
        advanced.click()
        let memory = settings.buttons["Change Memory limit in bytes"]
        let note = staticText(in: settings, containing: "Restart the Engine after changing these options.")
        try wait("Advanced opens with its controls and note visible") {
            memory.exists && memory.isHittable && note.exists && settings.frame.contains(note.frame)
        }
        memory.click()
        try wait("The memory editor opens") {
            let field = self.panel(containingButton: "Apply").textFields["Memory limit in bytes"]
            return field.exists && field.isHittable
        }
        let editor = panel(containingButton: "Apply")
        let apply = editor.buttons["Apply"]
        let budget = editor.textFields["Memory limit in bytes"]
        replace(budget, with: "invalid")
        apply.click()
        let error = staticText(in: editor, containing: "Enter a positive memory budget in bytes")
        try wait("Settings reports the invalid budget") { error.exists }
        replace(budget, with: "4096")
        try wait("Editing the budget clears the previous error") { !error.exists }
        editor.buttons["Cancel"].click()
        try wait("The memory editor is closed") { !editor.exists }
        try openStorageSettings()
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
                && generate.exists && generate.isEnabled && generate.isHittable
        }
        let digest = SHA256.hash(data: try Data(contentsOf: saved)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, "03387165ffd909039b63abd8deecb012b8881296a019fd4dfdcf26e47814ff4b")

        try scenario("cancel")
        generate.click()
        let cancel = mainWindow.buttons["Cancel"]
        try wait("The mock job can be cancelled") {
            cancel.exists && cancel.isEnabled && self.files.fileExists(atPath: self.mockData.appending(path: "active").path)
        }
        XCTAssertTrue(fact("2 of 500 tokens", in: mainWindow).exists)
        replace(prompt, with: "A pear on a plate")
        let nextCount = fact("5 of 500 tokens", in: mainWindow)
        try wait("The next prompt is counted while drawing") { nextCount.exists && cancel.isEnabled && !generate.exists }
        XCTAssertEqual(try String(contentsOf: mockData.appending(path: "attempts"), encoding: .utf8), "2")
        cancel.click()
        try wait("The job ends as Cancelled") {
            !cancel.exists && self.staticText(in: self.mainWindow, containing: "Creation cancelled").exists
        }
        XCTAssertTrue(preview.exists)
        XCTAssertTrue(nextCount.exists)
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
        try wait("More options is closed") { !seedToggle.exists }

        mainWindow.descendants(matching: .any)["Model"].firstMatch.click()
        try wait("The model pop-up is open") { self.modelPopup() != nil }
        capture(mainWindow, named: "Main window with model menu")
        capture(try XCTUnwrap(modelPopup()), named: "Model menu items")
        app.typeKey(.escape, modifierFlags: [])
        try wait("The model pop-up is closed") { self.modelPopup() == nil }

        mainWindow.buttons["Details"].click()
        let useSettings = mainWindow.buttons["Use These Settings"]
        try wait("Details is open") { useSettings.exists && useSettings.isHittable }
        capture(mainWindow, named: "Finished image with Details")

        try openSettings()
        capture(settingsWindow, named: "Engine settings")
        try openStorageSettings()
        capture(storageSettingsWindow, named: "Storage settings")
    }

    func testCopyAndUseSettingsFromDetails() throws {
        try launch(scenario: "review-result", connected: true, scene: "use-settings")
        let window = mainWindow
        let inspector = window.descendants(matching: .any)["StudioInspector"].firstMatch
        let use = try control(inspector.buttons["Use These Settings"], in: inspector)
        let request = try Data(contentsOf: mockData.appending(path: "request"))
        let submitted = try XCTUnwrap(JSONSerialization.jsonObject(with: request) as? [String: Any])
        let seed = try XCTUnwrap(submitted["seed"] as? String)
        let description = try XCTUnwrap(submitted["prompt"] as? String)
        let history = profile.appending(path: "prompt-history.json")
        let before = try Data(contentsOf: history)
        try checkConfirmedCopy("Copy Command", in: inspector) {
            $0.contains("generate --request") && $0.contains(seed)
        }
        try checkConfirmedCopy("Copy Request", in: inspector) { Data($0.utf8) == request }
        replace(prompt, with: "An edit")
        use.click()
        try wait("A new image has the original prompt and keyboard focus") {
            !use.exists && !window.images["Generated image"].exists && !window.buttons["Save PNG"].isEnabled &&
                self.staticText(in: window, containing: "What would you like to see?").exists &&
                self.prompt.value as? String == description && self.hasFocus(self.prompt)
        }
        app.typeText(" in winter")
        try wait("Typing appends to the restored prompt") { self.prompt.value as? String == description + " in winter" }
        window.buttons["More options"].click()
        let field = app.textFields["Seed"]
        try wait("The original seed is locked") { field.exists && field.value as? String == seed }
        XCTAssertEqual(try Data(contentsOf: history), before)
    }

    func testDetailsStartsBelowTheToolbarAtMinimumWindowSize() throws {
        try launch(scenario: "review-result", connected: true, smallWindow: true)
        replace(prompt, with: "A pear on a windowsill overlooking a garden in the early morning light")
        mainWindow.buttons["Create"].click()
        try wait("The image is ready") { self.mainWindow.images["Generated image"].exists }
        XCTAssertEqual(mainWindow.frame.width, 780, accuracy: 1)
        let toolbar = mainWindow.toolbars.firstMatch
        let details = toolbar.buttons["Details"]
        let inspector = mainWindow.descendants(matching: .any)["StudioInspector"].firstMatch
        let closed = try control(details, in: toolbar).frame
        details.click()
        try wait("The inspector opens") {
            inspector.exists && !inspector.frame.isEmpty && inspector.buttons["Use These Settings"].exists
        }
        XCTAssertGreaterThanOrEqual(inspector.frame.minY, toolbar.frame.maxY)
        XCTAssertGreaterThan(details.frame.midX, inspector.frame.minX)
        XCTAssertEqual(details.frame, closed)
        details.click()
        try wait("The inspector closes") { !inspector.exists }
        XCTAssertEqual(details.frame, closed)
    }

    func testTechnicalDetailsExpandAndCopyAtMinimumWindowSize() throws {
        try launch(scenario: "qwen-details", connected: true, smallWindow: true)
        let description = "An owl in a tree"
        replace(prompt, with: description)
        mainWindow.buttons["Create"].click()
        try wait("The image is ready") { self.mainWindow.images["Generated image"].exists }
        let details = mainWindow.toolbars.firstMatch.buttons["Details"]
        let inspector = mainWindow.descendants(matching: .any)["StudioInspector"].firstMatch
        details.click()
        let disclosure = inspector.disclosureTriangles["Technical Details"]
        try wait("The inspector opens") { inspector.exists && inspector.buttons["Use These Settings"].exists }
        inspector.scroll(byDeltaX: 0, deltaY: -1200)
        let drawing = inspector.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Drawing'")).firstMatch
        XCTAssertFalse(drawing.exists)
        try control(disclosure, in: inspector).click()
        try wait("The time breakdown opens") { drawing.exists }
        XCTAssertFalse(staticText(in: inspector, containing: "denoising_step_").exists)
        details.click()
        try wait("The inspector closes") { !inspector.exists }
        details.click()
        try wait("The inspector reopens") { inspector.exists }
        inspector.scroll(byDeltaX: 0, deltaY: -2400)
        try checkConfirmedCopy("Copy All Details", in: inspector) { text in
            text.contains(description) && text.contains("Drawing:") && text.contains("Engine checksum:") &&
            text.contains("stage=denoising_step_4 ") && text.contains("availability=measured")
        }
    }

    func testHistoryPreviewStaysInPlaceUntilVerified() throws {
        try launch(scenario: "history-preview", connected: true, scene: "history-preview")
        let window = mainWindow
        let preview = window.images["Image preview"]
        let image = window.images["Generated image"]
        let save = window.buttons["Save PNG"]
        let inspector = window.descendants(matching: .any)["StudioInspector"].firstMatch
        let size = fact("768 × 512", in: inspector)
        let progress = window.descendants(matching: .any)["Image progress"].firstMatch
        try wait("The delayed preview and its saved details are visible") {
            preview.exists && progress.exists && size.exists
        }
        let frame = preview.frame
        let sizeFrame = size.frame
        XCTAssertGreaterThan(frame.width, 256)
        XCTAssertEqual(frame.width, 1.5 * frame.height, accuracy: 2)
        XCTAssertTrue(frame.contains(progress.frame))
        XCTAssertFalse(save.isEnabled)
        XCTAssertFalse(window.buttons["Share"].isEnabled)
        XCTAssertFalse(fact("Opening image…", in: window).exists)
        try wait("Verification enables export in the same frame") {
            image.exists && save.isEnabled && !progress.exists
        }
        XCTAssertEqual(image.frame, frame)
        XCTAssertEqual(size.frame, sizeFrame)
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
        let notice = staticText(in: mainWindow, containing: "Start the Engine to open the full image.")
        try wait("History offers the full image while the Engine is stopped") {
            notice.exists && openFull.exists && openFull.isEnabled && self.prompt.value as? String == "A pear"
        }
        let preview = mainWindow.images["Image preview"]
        let frame = preview.frame
        XCTAssertGreaterThan(frame.width, 256)
        XCTAssertTrue(frame.contains(notice.frame))
        XCTAssertTrue(frame.contains(openFull.frame))
        XCTAssertFalse(mainWindow.buttons["Save PNG"].isEnabled)
        openFull.click()
        try wait("History restores the prompt and full image") {
            self.prompt.value as? String == "A pear" && self.mainWindow.images["Generated image"].exists &&
                !notice.exists && !openFull.exists
        }
        XCTAssertEqual(mainWindow.images["Generated image"].frame, frame)
        XCTAssertTrue(mainWindow.buttons["Save PNG"].isEnabled)
        size.click()
        try wait("History restores both dimensions") {
            width.value as? String == "1152" && height.value as? String == "768"
        }
        XCTAssertEqual(try Data(contentsOf: request), submitted)
    }

    private var modelsPanel: XCUIElement {
        app.descendants(matching: .any)["EnginePanel"].firstMatch
    }

    private func engineToggle(in panel: XCUIElement) throws -> XCUIElement {
        let toggle = panel.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ AND elementType != %d", "Engine", XCUIElement.ElementType.staticText.rawValue
        )).firstMatch
        return try control(toggle, in: panel)
    }

    private func showModel(_ name: String) throws {
        let models = modelsPanel
        try control(models.buttons["Show \(name)"], in: models).click()
        try wait("The model page opens") { models.buttons["Back to all models"].exists }
    }

    private func backToModels() throws {
        app.typeKey(.escape, modifierFlags: [])
        try wait("Escape returns to the list") { self.modelsPanel.buttons["Add from Link"].exists }
    }

    private func fileMenu(_ name: String) throws {
        try control(modelActions(name), in: modelsPanel).click()
        try wait("File actions open") { self.app.menuItems["Move to Trash…"].exists || self.app.menuItems["Remove All Resut Files…"].exists }
    }

    private let qwen = "Qwen-Image-2.1"
    private let qwenRevision = "d26bb61231c349cf6b7896fa83353113880e1ba3"
    private let turbo = "Qwen-Image-2.1 Turbo"
    private let turboCommand = "hf download Qwen/Qwen-Image-2.1-Turbo --revision fc13ba1986fcb905854dc8de2f52eee395f49b5b --exclude 'assets/*'"
    private let restriction = "Research and evaluation use only."
    private let terms = "Read the Qwen Research License Agreement"
    private var fourModels: [String] { ["FLUX.2 klein", "Z-Image Turbo", "FLUX 3 Image Klein", qwen] }

    func testQwenSetupAndInformation() throws {
        try launch(scenario: "models-qwen", connected: true, review: true)
        let models = modelsPanel
        for name in fourModels {
            try showModel(name)
            let actions = try control(modelActions(name), in: models)
            XCTAssertEqual(actions.label, "More actions for \(name)")
            if name != qwen { try backToModels() }
        }
        let actions = modelActions(qwen)
        let license = try control(models.links["\(qwen) license, \(terms)"], in: models)
        let live = modelFact("Up to QHD (2560 × 1440)")
        XCTAssertTrue(live.exists && live.frame.midY > actions.frame.midY && live.frame.midY < license.frame.midY)
        XCTAssertTrue(models.buttons["In Use"].exists || models.buttons["Use This Model"].exists)
        XCTAssertTrue(modelFact(restriction).exists)
        try wait("The model reports its description limit") {
            self.modelFact("About \(6_150.formatted()) English words. This model refuses longer descriptions.").exists
        }
        XCTAssertTrue(modelFact("Choose Turbo for everyday use").exists)
        XCTAssertFalse(models.buttons["Download \(qwen)"].exists)
        capture(models, named: "Qwen model card")
        actions.click()
        try wait("Qwen file actions appear") { self.app.menuItems["Move to Trash…"].exists }
        XCTAssertFalse(app.menuItems["Create smaller version…"].exists)
        app.typeKey(.escape, modifierFlags: [])
        try wait("File actions close") { !self.app.menuItems["Move to Trash…"].exists }

        // Remove only the tiny mock snapshot's readiness marker, leaving its directory for inspection.
        let snapshot = profile.appending(path: "hub/models--Qwen--Qwen-Image-2.1/snapshots/\(qwenRevision)")
        try files.removeItem(at: snapshot.appending(path: "tokenizer/tokenizer.json"))
        try scenario("models-qwen-missing")
        app.typeKey("r", modifierFlags: .command)
        let copy = try control(models.buttons["Copy Command"], in: models)
        XCTAssertTrue(staticText(in: models, containing: "If the terms allow your use").exists)
        XCTAssertFalse(models.buttons["Download \(qwen)"].exists)
        capture(models, named: "Qwen missing setup")
        try checkQwenCopy(copy, command: "hf download Qwen/Qwen-Image-2.1 --revision \(qwenRevision)")

        try backToModels()
        try control(models.buttons["Add from Link"], in: models).click()
        try wait("Add from Link opens") { self.app.buttons["Check Link"].exists }
        let sheet = panel(containingButton: "Check Link")
        let source = try control(sheet.textFields["Hugging Face link or owner/name"], in: sheet)
        replace(source, with: "Qwen/\(qwen)")
        try control(sheet.buttons["Check Link"], in: sheet).click()
        try control(sheet.buttons["Copy Command"], in: sheet)
        try control(sheet.links["\(qwen) license, \(terms)"], in: sheet)
        XCTAssertTrue(staticText(in: sheet, containing: "If the terms allow your use").exists)
        XCTAssertTrue(staticText(in: sheet, containing: "Resut finds the model automatically.").exists)
        XCTAssertFalse(sheet.buttons.matching(NSPredicate(format: "label CONTAINS 'Download' OR title CONTAINS 'Download'")).firstMatch.exists)
        capture(sheet, named: "Qwen link result")
        sheet.buttons["Close"].click()
        try wait("The link sheet closes") { !sheet.exists && models.buttons["Add from Link"].isEnabled }

        try scenario("models-qwen-incomplete")
        app.typeKey("r", modifierFlags: .command)
        try showModel(qwen)
        let disclosure = try control(models.disclosureTriangles["Missing files in the shared cache"], in: models)
        XCTAssertTrue(staticText(in: models, containing: "Incomplete").exists)
        XCTAssertFalse(models.buttons["Download missing files for \(qwen)"].exists)
        let diagnostic = modelFact(".gitattributes: required file is missing.")
        XCTAssertFalse(diagnostic.exists)
        disclosure.click()
        try wait("The missing file and repair instructions are readable") {
            diagnostic.exists && !diagnostic.frame.isEmpty &&
                self.modelFact("Read the model’s terms and check that they fit your use.").exists &&
                license.exists && models.buttons["Copy Command"].exists
        }
    }

    func testQwenTurboCardAndLookup() throws {
        try launch(scenario: "models-qwen-turbo-missing", connected: true, review: true)
        let models = modelsPanel
        try showModel(turbo)
        XCTAssertTrue(modelFact("Good at lettering").exists)
        XCTAssertTrue(models.links["\(turbo) license, \(terms)"].exists)
        XCTAssertFalse(models.buttons["Download \(turbo)"].exists)
        let copy = try control(models.buttons["Copy Command"], in: models)
        try checkQwenCopy(copy, command: turboCommand)
        capture(models, named: "Qwen Turbo missing setup")

        try backToModels()
        try control(models.buttons["Add from Link"], in: models).click()
        try wait("Add from Link opens") { self.app.buttons["Check Link"].exists }
        let sheet = panel(containingButton: "Check Link")
        let source = try control(sheet.textFields["Hugging Face link or owner/name"], in: sheet)
        replace(source, with: "example/unsupported")
        try control(sheet.buttons["Check Link"], in: sheet).click()
        let recommended = try control(sheet.buttons[turbo], in: sheet)
        let base = try control(sheet.buttons[qwen], in: sheet)
        XCTAssertLessThan(recommended.frame.minY, base.frame.minY)
        recommended.click()
        try control(sheet.links["\(turbo) license, \(terms)"], in: sheet)
        let linkCopy = try control(sheet.buttons["Copy Command"], in: sheet)
        try checkQwenCopy(linkCopy, command: turboCommand)
        app.typeKey(.escape, modifierFlags: [])
        try wait("Escape dismisses Add from Link and restores the list") {
            !sheet.exists && models.buttons["Add from Link"].exists
        }
    }

    func testPanelSelectionAndModelInformationWithoutReferenceTimes() throws {
        try launch(scenario: "models-qwen-turbo-panel", connected: true)
        let button = mainWindow.buttons["Engine and Models"]
        try wait("The status is labelled") { button.value as? String == "Engine off" && self.mainWindow.buttons["Aspect ratio and size"].isEnabled }
        button.click()
        let models = modelsPanel
        try wait("Both Qwen rows are available") { models.buttons["Show \(self.qwen)"].exists }
        XCTAssertLessThan(models.buttons["Show \(turbo)"].frame.minY, models.buttons["Show \(qwen)"].frame.minY)
        func checkInformation(_ element: any XCUIElementSnapshot) {
            for text in [element.label, element.title, element.value as? String ?? ""] {
                XCTAssertFalse(text.contains("M5 Pro"))
                XCTAssertNil(text.range(of: #"\d\s*(s|sec|seconds?|min|minutes?)\b"#, options: .regularExpression), text)
            }
            for child in element.children { checkInformation(child) }
        }
        checkInformation(try models.snapshot())
        for name in fourModels + [turbo] {
            try showModel(name)
            checkInformation(try models.snapshot())
            if name != turbo { try backToModels() }
        }
        try control(models.buttons["Use This Model"], in: models).click()
        try wait("The prompt bar uses Turbo") { self.mainWindow.links[self.terms].exists && !models.exists }
        app.typeKey("m", modifierFlags: [.command, .shift])
        try showModel(qwen)
        try wait("The model reports its description limit") {
            self.modelFact("About \(6_150.formatted()) English words. This model refuses longer descriptions.").exists
        }
        try backToModels()
        app.typeKey(.escape, modifierFlags: [])
        try wait("Escape closes the panel") { !models.exists }
    }

    private func checkQwenCopy(_ button: XCUIElement, command: String) throws {
        try checkCopy(button) { $0 == command }
    }

    private func checkConfirmedCopy(_ title: String, in container: XCUIElement, matches: @escaping (String) -> Bool) throws {
        let button = try control(container.buttons[title], in: container)
        let frame = button.frame
        try checkCopy(button, matches: matches)
        let copied = container.buttons["Copied"]
        try wait("Copy confirms in place") { copied.exists && copied.frame == frame }
        try wait("The original button returns in place") { !copied.exists && button.exists && button.frame == frame }
    }

    private func checkCopy(_ button: XCUIElement, matches: @escaping (String) -> Bool) throws {
        let board = NSPasteboard.general
        let before = board.changeCount
        // Materialize every representation before Studio takes ownership, including promised data.
        var saved: [NSPasteboardItem] = []
        for item in try XCTUnwrap(board.pasteboardItems) {
            let copy = NSPasteboardItem()
            for type in item.types {
                let data = try XCTUnwrap(item.data(forType: type))
                guard copy.setData(data, forType: type) else { return XCTFail("Could not preserve a pasteboard item.") }
            }
            saved.append(copy)
        }
        guard before == board.changeCount else { return XCTFail("Pasteboard changed before copying.") }
        defer {
            board.clearContents()
            if !saved.isEmpty { XCTAssertTrue(board.writeObjects(saved)) }
        }
        button.click()
        try wait("The clipboard contains the expected text") {
            board.changeCount != before && board.string(forType: .string).map(matches) == true
        }
    }

    func testQwenCreationAndCancellation() throws {
        try launch(scenario: "qwen-turbo-ready", connected: true)
        let window = mainWindow
        let model = window.descendants(matching: .any)["Model"].firstMatch
        let size = window.buttons["Aspect ratio and size"]
        let options = window.buttons["More options"]
        let create = window.buttons["Create"]
        let width = app.textFields["Width"], height = app.textFields["Height"]
        let seed = app.textFields["Seed"]
        let keep = app.switches["Keep the same seed"]
        let license = window.links[terms]
        let frame = window.frame
        func checkFrame(line: UInt = #line) {
            XCTAssertEqual(window.frame, frame, "The main window moved or resized", line: line)
        }
        func dimensions(_ w: Int, _ h: Int) throws {
            try wait("Size is \(w) × \(h)") {
                width.exists && height.exists && width.value as? String == String(w) && height.value as? String == String(h)
            }
        }
        func choose(_ name: String) throws {
            XCTAssertEqual(model.label, "Model")
            try control(model, in: window).click()
            try wait("The model menu opens") { self.modelPopup() != nil }
            let menu = try XCTUnwrap(modelPopup())
            for entry in fourModels + [turbo] { XCTAssertTrue(menu.menuItems[entry].exists, entry) }
            XCTAssertLessThan(menu.menuItems[turbo].frame.minY, menu.menuItems[qwen].frame.minY)
            try control(menu.menuItems[name], in: menu).click()
            try wait("The menu closes with \(name) selected") { (model.value as? String)?.contains(name) == true }
            checkFrame()
        }

        replace(try control(prompt, in: window), with: "A pear")
        XCTAssertFalse(license.exists)
        try control(size, in: window).click()
        try clickInPopover(app.buttons["16:9"])
        try clickInPopover(app.buttons["Medium · 1280 × 720"])
        try dimensions(1280, 720)
        try dismissPopover(width)
        try choose(qwen)
        try control(license, in: window)
        XCTAssertTrue(staticText(in: window, containing: "Adjusted 1280 × 720 to 1280 × 736 for \(qwen)").exists)
        XCTAssertTrue(staticText(in: window, containing: restriction).exists)
        XCTAssertTrue(create.isEnabled)
        checkFrame()
        size.click()
        try dimensions(1280, 736)
        try clickInPopover(app.buttons["Swap width and height"])
        try dimensions(736, 1280)
        try clickInPopover(app.buttons["QHD · 1440 × 2560"])
        try dimensions(1440, 2560)
        try clickInPopover(app.buttons["16:9"])
        try dimensions(2560, 1440)
        try clickInPopover(app.buttons["Medium · 1280 × 736"])
        try dimensions(1280, 736)
        replace(try control(height, in: promptPanel), with: "720")
        let fix = app.buttons["Use 1280 × 736"]
        try wait("Invalid height blocks Create and offers correction") { !create.isEnabled && fix.exists && fix.isHittable }
        checkFrame()
        capture(promptPanel, named: "Qwen size correction")
        try clickInPopover(fix)
        try dimensions(1280, 736)
        try wait("Correction enables Create") { create.isEnabled && !fix.exists }
        checkFrame()
        try dismissPopover(width)

        try control(options, in: window).click()
        try clickInPopover(keep)
        try control(seed, in: promptPanel)
        let originalSeed = try XCTUnwrap(seed.value as? String)
        XCTAssertEqual(originalSeed.count, 16)
        XCTAssertTrue(fact("40 (fixed)", in: app).exists)
        XCTAssertFalse(app.textFields["Steps"].exists)
        XCTAssertFalse(app.textFields["Guidance"].exists)
        capture(promptPanel, named: "Qwen fixed options")
        try dismissPopover(keep)
        try control(create, in: window).click()
        let image = window.images["Generated image"]
        let row = staticText(in: window, containing: "\(qwen) · 1280 × 736")
        try wait("The image and its history entry appear") { image.exists && row.exists && create.isEnabled }
        checkFrame()
        capture(window, named: "Qwen finished image")

        window.buttons["Engine and Models"].click()
        let panel = modelsPanel
        let caption = panel.staticTexts["Your latest image"]
        let back = panel.buttons["Back to all models"]
        try wait("The model list opens") { panel.buttons["Show \(self.qwen)"].exists }
        XCTAssertFalse(caption.exists)
        try showModel(qwen)
        try wait("The caption is on the image above the model name") {
            caption.exists && panel.frame.contains(caption.frame) &&
                caption.frame.maxY < panel.staticTexts[self.qwen].frame.minY
        }
        let backFrame = back.frame.offsetBy(dx: -panel.frame.minX, dy: -panel.frame.minY)
        try backToModels()
        try showModel(turbo)
        XCTAssertFalse(caption.exists)
        XCTAssertEqual(back.frame.offsetBy(dx: -panel.frame.minX, dy: -panel.frame.minY), backFrame)
        XCTAssertEqual(panel.staticTexts[turbo].frame.midY, back.frame.midY, accuracy: 2)
        try backToModels()
        try dismissPopover(panel)

        // Change Qwen's saved settings too, so selecting the model alone cannot satisfy restoration.
        window.buttons["New Image"].click()
        size.click()
        try clickInPopover(app.buttons["Swap width and height"])
        try dimensions(736, 1280)
        try dismissPopover(width)
        options.click()
        try clickInPopover(keep)
        try wait("The seed is unlocked") { !seed.exists }
        try dismissPopover(keep)
        try choose(turbo)
        try wait("The new image has different settings") { !image.exists && license.exists && row.isHittable }
        size.click()
        try dimensions(736, 1280)
        try dismissPopover(width)
        options.click()
        XCTAssertTrue(fact("8 (fixed)", in: app).exists)
        XCTAssertFalse(app.textFields["Guidance"].exists)
        try dismissPopover(keep)
        row.click()
        try wait("History restores the Qwen image and prompt") {
            image.exists && license.exists && self.prompt.value as? String == "A pear"
        }
        XCTAssertTrue((model.value as? String)?.contains(qwen) == true)
        XCTAssertFalse((model.value as? String)?.contains(turbo) == true)
        checkFrame()
        size.click()
        try dimensions(1280, 736)
        try dismissPopover(width)
        options.click()
        try wait("History restores the locked seed") { seed.exists && seed.value as? String == originalSeed }
        try dismissPopover(keep)

        try choose(turbo)
        size.click()
        try dimensions(1280, 736)
        try dismissPopover(width)
        let history = profile.appending(path: "prompt-history.json")
        let before = try Data(contentsOf: history)
        try scenario("qwen-turbo-history")
        replace(prompt, with: "A plum")
        try control(create, in: window).click()
        let cancel = window.buttons["Cancel"]
        let steps = fact("2 of 8 steps complete", in: window)
        let estimate = staticText(in: window, containing: "Under a minute left")
        try wait("Drawing shows progress and remaining time") { steps.exists && estimate.exists }
        checkFrame()
        try control(cancel, in: window)
        capture(window, named: "Qwen drawing with remaining time")
        let running = window.staticTexts.matching(
            NSPredicate(format: "(label CONTAINS 'A plum' AND label CONTAINS 'Step 2 of 8') OR " +
                                "(value CONTAINS 'A plum' AND value CONTAINS 'Step 2 of 8')")
        ).firstMatch
        try wait("The running row describes the submitted prompt and step") { running.isHittable }
        let save = window.buttons["Save PNG"]
        XCTAssertFalse(save.isEnabled)
        row.click()
        try wait("The previous image has its own prompt, exports and disabled Create") {
            image.exists && save.isEnabled && self.prompt.value as? String == "A pear" &&
                create.exists && !create.isEnabled && !cancel.exists && !steps.exists && !estimate.exists
        }
        XCTAssertFalse(staticText(in: window, containing: "Elapsed ").exists)
        app.typeKey(.upArrow, modifierFlags: [])
        try wait("Up selects the running job again") {
            cancel.exists && cancel.isEnabled && steps.exists && estimate.exists && self.prompt.value as? String == "A plum" &&
                (model.value as? String)?.contains(self.turbo) == true
        }
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(running.exists)
        app.typeKey("n", modifierFlags: .command)
        try wait("New Image leaves the job running") {
            self.prompt.value as? String == "" && self.hasFocus(self.prompt) && !cancel.exists && create.exists && !create.isEnabled &&
                !image.exists && !estimate.exists && running.exists
        }
        app.typeText("A cherry")
        app.typeKey(.return, modifierFlags: [])
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertEqual(prompt.value as? String, "A cherry")
        XCTAssertFalse(create.isEnabled)
        XCTAssertEqual(try Data(contentsOf: history), before)
        running.click()
        try wait("Clicking the row restores the submitted prompt") {
            self.prompt.value as? String == "A plum" && cancel.exists && cancel.isEnabled && steps.exists
        }
        row.click()
        try wait("The previous image opens again") { image.exists && !cancel.exists && save.isEnabled }
        window.buttons["Details"].click()
        try control(window.buttons["Use These Settings"], in: window).click()
        try wait("Reusing the previous image leaves the job running and Create disabled") {
            !image.exists && !save.isEnabled && running.exists && create.exists && !create.isEnabled &&
                self.prompt.value as? String == "A pear" && self.hasFocus(self.prompt)
        }
        window.buttons["Details"].click()
        row.click()
        try wait("The picture is still in history") { image.exists && save.isEnabled }
        app.typeKey(".", modifierFlags: .command)
        try wait("Command-period cancels elsewhere and leaves the image in place") {
            !running.exists && create.isEnabled && image.exists && self.prompt.value as? String == "A pear"
        }
        XCTAssertFalse(staticText(in: window, containing: "Creation cancelled").exists)
        XCTAssertEqual(try Data(contentsOf: history), before)
        checkFrame()
    }

    func testSharedModelsAreReadyWithoutAcquisition() throws {
        try launch(scenario: "models-cache", connected: true, review: true)
        let models = modelsPanel
        for name in ["Z-Image Turbo", "FLUX.2 klein"] {
            try showModel(name)
            try wait("Shared files are ready") {
                self.modelActions(name).isEnabled && self.staticText(in: models, containing: "Shared Hugging Face cache").exists
            }
            if name == "Z-Image Turbo" { try backToModels() }
        }
        XCTAssertFalse(models.buttons["Download FLUX.2 klein"].exists)
        XCTAssertFalse(app.menuItems["Remove FLUX.2 klein from Resut"].exists)
        XCTAssertFalse(models.buttons["Create smaller version…"].exists)
        XCTAssertFalse(self.modelFact("Up to QHD").exists)
        XCTAssertFalse(models.staticTexts["For Resut"].exists)
        try wait("The limit explains truncation") {
            self.modelFact("About 400 English words. This model ignores everything beyond the limit.").exists
        }
        XCTAssertTrue(models.links["FLUX.2 klein license, Apache 2.0"].exists)
        try backToModels()
        try showModel("FLUX 3 Image Klein")
        try wait("The model reports its description limit") {
            self.modelFact("About \(6_150.formatted()) English words. This model refuses longer descriptions.").exists
        }
        XCTAssertTrue(modelFact("Mostly non-commercial use.").exists)
        let license = models.links["FLUX 3 Image Klein license, Read the FLUX Kommunity License"]
        try wait("The entire FLUX 3 license link is visible") {
            license.exists && license.isHittable && models.frame.contains(license.frame)
        }
        let actions = modelActions("FLUX 3 Image Klein")
        try wait("FLUX 3 file actions are ready") { actions.isEnabled && actions.isHittable }
        actions.click()
        try wait("FLUX 3 offers only shared file management") { self.app.menuItems["Move to Trash…"].exists }
        XCTAssertFalse(app.menuItems["Create smaller version…"].exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(files.fileExists(atPath: profile.appending(path: "store").path))
        capture(models, named: "Shared models")
    }

    func testModelEstimatesOnASmallerMac() throws {
        try launch(scenario: "models-info-small", connected: true, review: true)
        try showModel("FLUX.2 klein")
        try backToModels()
        app.typeKey(.escape, modifierFlags: [])
        try wait("The panel closes before starting") { !self.modelsPanel.exists }
        try engineCommand("Start Engine")
        let models = modelsPanel
        app.typeKey("m", modifierFlags: [.command, .shift])
        try showModel("FLUX.2 klein")
        try wait("The first model fits QHD") { self.modelFact("Up to QHD").exists }
        try backToModels()
        try showModel("FLUX 3 Image Klein")
        try wait("The larger model fits Large") { self.modelFact("Up to Large (1024 × 1024)").exists }
        capture(models, named: "Model information on a smaller Mac")
        try backToModels()
        try engineToggle(in: models).click()
        try wait("The Engine is off") { models.staticTexts["The Engine is off"].exists }
        try showModel("FLUX 3 Image Klein")
        try wait("The last estimate covers every stopped preset") {
            self.modelFact("Up to Large (1024 × 1024)").exists &&
                !self.modelFact("Up to 1024 × 1024 on this Mac").exists
        }
    }

    func testMemoryWarningsBeforeDownloadAndInTheSizeMenu() throws {
        try launch(scenario: "models-qwen-turbo-memory", connected: true, review: true)
        let models = modelsPanel
        let partial = "Up to 1920 × 1280 on this Mac"
        let none = "Probably needs more memory than this Mac has"
        let warning = "May need more memory than this Mac has."
        let bytes = ByteCountFormatter.string(fromByteCount: 15_980_131_745, countStyle: .file)
        try wait("Missing models show size and memory advice") {
            let klein = models.buttons["Show FLUX.2 klein"]
            return klein.exists && klein.label.contains(bytes) && klein.label.contains(partial) &&
                models.buttons["Show \(self.qwen)"].label.contains(none)
        }
        try showModel("FLUX.2 klein")
        let download = models.buttons["Download FLUX.2 klein"]
        try wait("The estimate appears above the enabled download") {
            download.exists && download.isEnabled && self.modelFact(partial).exists &&
                self.modelFact(partial).frame.maxY <= download.frame.minY
        }
        try backToModels()
        try showModel("FLUX 3 Image Klein")
        try wait("No fitting preset still allows choosing the model") {
            self.modelFact(none).exists && !self.modelFact("Up to").exists && models.buttons["Use This Model"].isEnabled
        }
        try backToModels()
        try engineToggle(in: models).click()
        try wait("The stopped Engine keeps the Z-Image warning") {
            models.staticTexts["The Engine is off"].exists && self.modelFact("Up to 768 × 768 on this Mac").exists
        }
        try dismissPopover(models)
        replace(prompt, with: "A pear")
        let size = mainWindow.buttons["Aspect ratio and size"]
        try wait("The selected size warns without blocking Create") {
            (size.value as? String)?.contains(warning) == true && self.mainWindow.buttons["Create"].isEnabled
        }
        size.click()
        let large = app.buttons["Large · 1024 × 1024"]
        let medium = app.buttons["Medium · 768 × 768"]
        try wait("Only the too-large preset warns") {
            large.exists && large.value as? String == warning && medium.exists && medium.value as? String != warning
        }
        medium.click()
        try wait("Choosing a fitting preset clears the warning") { !self.app.staticTexts[warning].exists }
        replace(app.textFields["Width"], with: "1280")
        try wait("Typed dimensions above the stopped preset range still warn") {
            self.app.staticTexts[warning].exists && self.mainWindow.buttons["Create"].isEnabled
        }
    }

    func testIncompleteOffersOnlyTheMissingFiles() throws {
        try launch(scenario: "models-incomplete", connected: true, review: true)
        try showModel("FLUX.2 klein")
        let models = modelsPanel
        let repair = models.buttons["Download missing files for FLUX.2 klein"]
        try wait("Incomplete offers a repair plan") { repair.exists && repair.isHittable }
        XCTAssertFalse(models.buttons["Download FLUX.2 klein"].exists)
        let amount = ByteCountFormatter.string(fromByteCount: 8, countStyle: .file)
        try wait("Only eight bytes are missing") { repair.value as? String == amount && self.modelFact(amount).exists }
    }

    func testUnreadableOffersRefresh() throws {
        try launch(scenario: "models-unreadable", connected: true, review: true)
        try showModel("FLUX.2 klein")
        let models = modelsPanel
        try wait("Access errors offer Refresh") {
            models.staticTexts["Can’t be read"].exists && models.buttons["Refresh FLUX.2 klein"].exists
        }
        XCTAssertFalse(models.buttons["Download FLUX.2 klein"].exists)
        XCTAssertFalse(models.buttons["Download missing files for FLUX.2 klein"].exists)
    }

    func testConflictRequiresSharedTrashConfirmation() throws {
        try launch(scenario: "models-conflict", connected: true, review: true)
        try showModel("FLUX.2 klein")
        let models = modelsPanel
        let trash = models.buttons["Move FLUX.2 klein to Trash"]
        try wait("The file conflict offers Trash") { trash.exists && trash.isHittable }
        XCTAssertFalse(models.buttons["Download missing files for FLUX.2 klein"].exists)
        trash.click()
        try wait("Shared removal warns about other apps") {
            self.staticText(in: self.app, containing: "Move FLUX.2 klein to the Trash?").exists &&
                self.staticText(in: self.app, containing: "Other apps").exists
        }
        app.typeKey(.escape, modifierFlags: [])
        try wait("Escape dismisses the warning and keeps the model page") {
            !self.staticText(in: self.app, containing: "Move FLUX.2 klein to the Trash?").exists && trash.exists && trash.isHittable
        }
    }

    func testCounterAndCreateAtMinimumWidth() throws {
        try launch(scenario: "models-cache", connected: true, smallWindow: true, scene: "prompt-ignored")
        let create = mainWindow.buttons["Create"]
        try wait("Only the end of the description will be ignored") {
            self.fact("620 of 500 tokens · the end will be ignored", in: self.mainWindow).exists && create.isEnabled
        }
        replace(prompt, with: "A red fox in fresh morning snow")
        try wait("The count follows the edit") {
            self.fact("7 of 500 tokens", in: self.mainWindow).exists && create.isHittable
        }
        let height = prompt.frame.height
        replace(prompt, with: " ")
        try wait("Blank text hides the count without resizing the field") {
            !self.fact("of 500 tokens", in: self.mainWindow).exists && self.prompt.frame.height == height
        }
    }

    func testQwenCounterWithInspectorKeepsTermsBelowControls() throws {
        try launch(scenario: "qwen-ready", connected: true, scene: "qwen-ready")
        let window = mainWindow
        let license = window.links[terms]
        let create = window.buttons["Create"]
        let options = window.buttons["More options"]
        try control(license, in: window)
        window.toolbars.firstMatch.buttons["Details"].click()
        try wait("The inspector opens beside the prompt") {
            window.descendants(matching: .any)["StudioInspector"].firstMatch.exists && license.isHittable
        }
        replace(prompt, with: " ")
        try wait("The count clears") { !self.fact("of \(8_178.formatted()) tokens", in: window).exists }
        replace(prompt, with: "A pear")
        let controls = create.frame
        let count = fact("2 of \(8_178.formatted()) tokens", in: window)
        try wait("The counter fits beside Create with the Qwen notice below") {
            count.exists && !count.frame.isEmpty && count.frame.minX >= options.frame.maxX &&
            count.frame.maxX <= create.frame.minX && abs(count.frame.midY - create.frame.midY) < 5 &&
            license.isHittable && license.frame.minY >= create.frame.maxY
        }
        XCTAssertEqual(create.frame, controls)
        XCTAssertTrue(staticText(in: window, containing: restriction).exists)
    }

    func testRefusedPromptDisablesCreateUntilEdited() throws {
        try launch(scenario: "models-cache", connected: true, smallWindow: true, scene: "prompt-refused")
        let create = mainWindow.buttons["Create"]
        let message = "Shorten your description. This model reads at most \(8_178.formatted()) tokens."
        try wait("FLUX 3 refuses the longer description") {
            self.fact("\(9_000.formatted()) of \(8_178.formatted()) tokens · too long", in: self.mainWindow).exists &&
            self.staticText(in: self.mainWindow, containing: message).exists && !create.isEnabled
        }
        replace(prompt, with: "A fox")
        try wait("Create is available after shortening the prompt") {
            create.isEnabled && !self.staticText(in: self.mainWindow, containing: message).exists
        }
    }

    func testPanelBuildOpensCollapsedDetailsAndShowsBothChecksums() throws {
        try launch(scenario: "models-qwen", connected: true, review: true)
        try control(modelsPanel.buttons["Engine 0.4.0 · aaaaaaaa"], in: modelsPanel).click()
        let settings = settingsWindow
        let details = settings.disclosureTriangles["Build Details"]
        try wait("Build Details starts closed") { details.isHittable && !settings.buttons["Copy"].exists }
        details.click()
        try wait("Both executables are identified") {
            settings.staticTexts["Checksum of resut"].exists && settings.staticTexts["Checksum of resutd"].exists &&
            settings.buttons["Copy"].isHittable && settings.disclosureTriangles["Advanced"].isHittable
        }
        try checkConfirmedCopy("Copy", in: settings) { $0.hasPrefix("Resut Studio ") && $0.contains("Checksum of resutd") }
        try checkSettingsHeight(settings)
    }

    func testDifferentBuildsShareValueColumn() throws {
        try launch(scenario: "models-qwen", connected: true, scene: "settings-different")
        let settings = settingsWindow
        let running = settings.staticTexts["eeeeeeee"]
        let chosen = settings.staticTexts["aaaaaaaa"]
        try wait("Running now and Chosen show their respective commits") { running.exists && chosen.exists }
        XCTAssertEqual(running.frame.minX, chosen.frame.minX, accuracy: 1)
        try checkSettingsHeight(settings)
    }

    private func checkSettingsHeight(_ settings: XCUIElement) throws {
        let advanced = settings.disclosureTriangles["Advanced"]
        let details = settings.disclosureTriangles["Build Details"]
        let footer = staticText(in: settings, containing: "Restart the Engine after changing these options.")
        func checkBottom(_ last: XCUIElement) throws {
            try wait("Settings fits its last row without clipping or excess space") {
                last.exists && settings.frame.contains(last.frame) && settings.frame.maxY - last.frame.maxY < 60
            }
        }
        try checkBottom(advanced)
        advanced.click()
        // Both sections together can reach the screen-height cap on a smaller display.
        try wait("Advanced opens") { settings.buttons["Change Memory limit in bytes"].exists }
        if let screen = NSScreen.main, settings.frame.height >= screen.visibleFrame.height - 60 {
            settings.scroll(byDeltaX: 0, deltaY: -1200)
        }
        try checkBottom(footer)
        if !details.isHittable { settings.scroll(byDeltaX: 0, deltaY: 1200) }
        try control(details, in: settings).click()
        try wait("Build Details closes") { !settings.buttons["Copy"].exists }
        try checkBottom(footer)
        advanced.click()
        try wait("Advanced closes") { !footer.exists }
        try checkBottom(advanced)
    }

    func testMissingEngineOpensSettings() throws {
        try launch(scenario: "engine-missing")
        let message = "Studio can’t find the Engine. It was moved or deleted. Choose it again, or build it anew."
        try wait("Studio explains the missing Engine") {
            self.staticText(in: self.mainWindow, containing: message).exists
        }
        try control(mainWindow.buttons["Choose Engine…"], in: mainWindow).click()
        try wait("Choose Engine opens Settings directly") {
            self.settingsWindow.exists && self.settingsWindow.buttons["Change Engine Location"].isHittable && !self.modelsPanel.exists
        }
    }

    func testOlderEngineOpensSettings() throws {
        try launch(scenario: "models-legacy-main", connected: true)
        let settings = mainWindow.buttons["Open Settings…"]
        try wait("The older build has a way forward") {
            self.mainWindow.staticTexts["Update the Engine"].exists && settings.exists && settings.isHittable
        }
        XCTAssertFalse(mainWindow.buttons["Choose a Model…"].exists)
        settings.click()
        try wait("Engine Settings opens") { self.settingsWindow.exists }
    }

    func testExternalFlux3ArrivalRefreshesTheModelMenu() throws {
        try launch(scenario: "models-missing", connected: true, review: true)
        let models = modelsPanel
        try showModel("FLUX 3 Image Klein")
        try wait("FLUX 3 offers terms and a download command") {
            models.links["1. Accept the terms on the Hugging Face model page."].exists &&
                models.buttons["Copy Command"].exists && self.staticText(in: models, containing: "Resut finds the model automatically.").exists
        }
        XCTAssertFalse(models.buttons["Download FLUX 3 Image Klein"].exists)
        let snapshot = profile.appending(path: "hub/models--black-forest-labs--flux-3-image-klein/snapshots/3b767ff9b5261d71645e2ec49d87d298d955238d")
        let asset = snapshot.appending(path: "tokenizer/tokenizer.json")
        try files.createDirectory(at: asset.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: asset)
        app.typeKey("r", modifierFlags: .command)
        try wait("Refresh makes the external model selectable") {
            !models.links["1. Accept the terms on the Hugging Face model page."].exists &&
                self.mainWindow.buttons["Aspect ratio and size"].isEnabled
        }
        XCTAssertFalse(files.fileExists(atPath: profile.appending(path: "store").path))
    }

    func testPickerListsModelNamesAndUsesBF16WhenU8IsListedFirst() throws {
        try launch(scenario: "models-mixed", connected: true)
        try engineCommand("Start Engine")
        let model = mainWindow.descendants(matching: .any)["Model"].firstMatch
        try wait("The prompt bar shows the model name") { model.value as? String == "FLUX.2 klein" }
        model.click()
        try wait("The model menu is open") { self.modelPopup() != nil }
        let menu = try XCTUnwrap(modelPopup())
        XCTAssertTrue(menu.menuItems["FLUX.2 klein"].exists)
        XCTAssertTrue(menu.menuItems["Z-Image Turbo"].exists)
        XCTAssertFalse(menu.menuItems["8-bit"].exists)
        XCTAssertFalse(menu.menuItems["Full quality"].exists)
        app.typeKey(.escape, modifierFlags: [])

        replace(prompt, with: "A pear")
        mainWindow.buttons["Create"].click()
        try wait("The mock job completed") { self.mainWindow.images["Generated image"].exists }
        let request = try Data(contentsOf: mockData.appending(path: "request"))
        let submitted = try XCTUnwrap(JSONSerialization.jsonObject(with: request) as? [String: Any])
        let parameters = try XCTUnwrap(submitted["parameters"] as? [String: Any])
        XCTAssertEqual(parameters["precision"] as? String, "bf16")
    }

    func testLaterEngineLeftoversOfferRemovalWithoutDiagnostics() throws {
        try launch(scenario: "models-leftovers", connected: true, review: true)
        let models = modelsPanel
        let download = models.buttons["Download FLUX.2 klein"]
        for live in [false, true] {
            if live {
                try engineToggle(in: models).click()
                try wait("The Engine is on") { models.staticTexts["The Engine is on"].exists }
            }
            try showModel("Z-Image Turbo")
            XCTAssertFalse(models.buttons["Download Z-Image Turbo"].exists)
            XCTAssertTrue(modelFact("4-bit").exists)
            try fileMenu("Z-Image Turbo")
            let removeTurbo = app.menuItems["Remove Z-Image Turbo 4-bit"]
            try wait("The private 4-bit version can be removed") { removeTurbo.exists && removeTurbo.isEnabled }
            app.typeKey(.escape, modifierFlags: [])
            try backToModels()
            try showModel("FLUX.2 klein")
            try wait("Private leftovers allow a full download") {
                download.exists && download.isEnabled
            }
            let size = ByteCountFormatter.string(fromByteCount: 128, countStyle: .file)
            XCTAssertTrue(staticText(in: models, containing: "Resut store · \(size)").exists)
            XCTAssertFalse(modelFact("Can’t be read").exists || modelFact("Refresh to check").exists)
            try fileMenu("FLUX.2 klein")
            let remove = app.menuItems["Remove FLUX.2 klein 8-bit"]
            try wait("The private 8-bit version can be removed") { remove.exists && remove.isEnabled && remove.isHittable }
            if live { remove.click() }
            else {
                app.typeKey(.escape, modifierFlags: [])
                try backToModels()
            }
        }
        try wait("Private removal closes the panel and asks for confirmation") {
            !models.exists && self.panel(containingButton: "Remove").buttons["Remove"].isHittable
        }
        let panel = panel(containingButton: "Remove")
        XCTAssertTrue(staticText(in: panel, containing: "restart it afterward").exists)
        XCTAssertTrue(staticText(in: panel, containing: "Remove the 8-bit version of FLUX.2 klein?").exists)
        panel.buttons["Remove"].click()
        try wait("The panel reopens on Klein and offers a download after cleanup") {
            models.buttons["Back to all models"].exists && download.exists && download.isEnabled &&
                !self.modelFact("8-bit").exists
        }
        try backToModels()
        try wait("The Engine restarted after cleanup") { models.staticTexts["The Engine is on"].exists }
        let log = try String(contentsOf: mockData.appending(path: "commands"), encoding: .utf8)
        XCTAssertTrue(log.contains("model list"))
        XCTAssertTrue(log.contains("capabilities --json"))
        XCTAssertFalse(log.contains("model inspect"))
    }

    func testPrivateRemovalKeepsSharedSnapshot() throws {
        try launch(scenario: "models-mixed", connected: true, review: true)
        let models = modelsPanel
        try showModel("FLUX.2 klein")
        try fileMenu("FLUX.2 klein")
        let removeItem = app.menuItems["Remove FLUX.2 klein 8-bit"]
        try wait("Only the private version offers removal") { removeItem.exists && removeItem.isHittable && removeItem.isEnabled }
        XCTAssertFalse(app.menuItems["Remove FLUX.2 klein from Resut"].exists)
        removeItem.click()
        try wait("Removal explains the shared fallback") {
            self.staticText(in: self.panel(containingButton: "Remove"), containing: "stays available").exists
        }
        panel(containingButton: "Remove").buttons["Remove"].click()
        try wait("The shared model stays available after removal") {
            !self.modelFact("8-bit").exists && self.staticText(in: models, containing: "still ready from the shared").exists
        }
    }

    func testLaterSlowCheckKeepsOneCancelWithoutFirstCheckExplanation() throws {
        try launch(scenario: "models-cache", connected: true)
        try wait("The first check finished") { self.mainWindow.buttons["Aspect ratio and size"].isEnabled }
        try scenario("models-list-wait")
        try engineCommand("Refresh Engine Status")
        let cancel = mainWindow.buttons["Cancel model check"]
        try wait("The later check can be cancelled") { cancel.isHittable }
        XCTAssertEqual(app.buttons.matching(identifier: "Cancel model check").count, 1)
        XCTAssertFalse(staticText(in: mainWindow, containing: "a few minutes").exists)
        cancel.click()
        try wait("Cancelling returns to the empty canvas") {
            self.mainWindow.staticTexts["What would you like to see?"].exists
        }
    }

    func testModelCheckWithAnImageCanBeCancelledFromThePrompt() throws {
        try launch(connected: true)
        replace(prompt, with: "A pear")
        mainWindow.buttons["Create"].click()
        let image = mainWindow.images["Generated image"]
        try wait("The canvas shows the image") { image.exists && self.mainWindow.buttons["Create"].isEnabled }
        try scenario("models-live-check")
        try engineCommand("Engine and Models")
        try wait("The panel shows the check") { self.modelFact("Checking your models…").exists }
        XCTAssertFalse(modelsPanel.buttons["Cancel model check"].exists)
        app.typeKey(.escape, modifierFlags: [])
        try wait("The panel closes") { !self.modelsPanel.exists }
        let cancel = try control(mainWindow.buttons["Cancel model check"], in: mainWindow)
        XCTAssertGreaterThan(cancel.frame.minY, prompt.frame.maxY)
        cancel.click()
        try wait("Cancelling keeps the image") { !cancel.exists && image.exists }
    }

    func testModelCheckPlanCancelAndResume() throws {
        try launch(scenario: "models-list-wait", connected: true)
        let explanation = "This reads every model file once and can take a few minutes. You can write your description now."
        try wait("Studio explains the first model check in the main window") {
            self.staticText(in: self.mainWindow, containing: "Checking your models…").exists &&
                self.staticText(in: self.mainWindow, containing: explanation).exists
        }
        let cancelCheck = try control(mainWindow.buttons["Cancel model check"], in: mainWindow)
        XCTAssertLessThan(cancelCheck.frame.maxY, prompt.frame.minY)
        app.typeKey("m", modifierFlags: [.command, .shift])
        let models = modelsPanel
        try wait("The panel shows the same check") { self.modelFact("Checking your models…").exists }
        XCTAssertEqual(app.buttons.matching(identifier: "Cancel model check").count, 1)
        XCTAssertFalse(models.buttons["Cancel"].exists)
        XCTAssertFalse(models.buttons["Cancel model check"].exists)
        let downloadRow = models.buttons["Download FLUX.2 klein"]
        XCTAssertFalse(downloadRow.exists)
        app.typeKey(.escape, modifierFlags: [])
        try wait("The canvas Cancel is reachable") { !models.exists && cancelCheck.isHittable }
        cancelCheck.click()
        try wait("Cancelled inventory does not imply a missing model") {
            self.mainWindow.staticTexts["Studio couldn’t check your models."].exists &&
                !self.mainWindow.buttons["Choose a Model…"].exists
        }
        try scenario("models-cancel-resume")
        mainWindow.buttons["Manage Models…"].click()
        try showModel("FLUX.2 klein")
        try wait("The completed inventory offers a download") { downloadRow.exists && downloadRow.isEnabled }
        try backToModels()
        app.typeKey(.escape, modifierFlags: [])
        try wait("Escape closes the list without a ready model") { !models.exists }
        app.typeKey("m", modifierFlags: [.command, .shift])
        try wait("The model list reopens") { models.buttons["Add from Link"].isHittable }
        models.buttons["Add from Link"].click()
        let linkSheet = panel(containingButton: "Check Link")
        let source = linkSheet.textFields["Hugging Face link or owner/name"]
        try wait("Add from Link opens a sheet") { source.exists && source.isHittable }
        replace(source, with: "black-forest-labs/FLUX.2-klein-4B")
        linkSheet.buttons["Check Link"].click()
        let download = linkSheet.buttons["Download"]
        try wait("The plan explains the license and destination") {
            download.exists && download.isEnabled &&
                self.staticText(in: linkSheet, containing: "Apache-2.0").exists &&
                self.staticText(in: linkSheet, containing: "shared Hugging Face cache").exists
        }
        capture(linkSheet, named: "Download confirmation")
        let store = profile.appending(path: "store")
        XCTAssertFalse(files.fileExists(atPath: store.path))
        download.click()
        let cancel = models.buttons["Cancel Model Change"]
        try wait("The Engine reports download progress") {
            models.progressIndicators.allElementsBoundByIndex.contains { $0.frame.width > models.frame.width * 0.7 } &&
                cancel.exists && cancel.isEnabled && cancel.isHittable &&
                self.mainWindow.buttons["Engine and Models"].value as? String == "Downloading 75 %" &&
                self.files.fileExists(atPath: store.appending(path: "partial").path)
        }
        try backToModels()
        try showModel("FLUX.2 klein")
        try wait("Escape left the download running") { cancel.exists && cancel.isEnabled }
        mainWindow.buttons["Engine and Models"].click()
        try wait("The transfer survives closing the panel") { !models.exists }
        app.typeKey("m", modifierFlags: [.command, .shift])
        try wait("The panel reopens on the active download") { models.buttons["Back to all models"].exists }
        try control(cancel, in: models).click()
        let remaining = ByteCountFormatter.string(fromByteCount: 16, countStyle: .file)
        let resume = models.buttons["Resume FLUX.2 klein"]
        try wait("Resume shows the remaining transfer") {
            resume.exists && resume.isEnabled && resume.isHittable &&
                resume.value as? String == remaining && self.modelFact("Already downloaded").exists
        }
        resume.click()
        try wait("The shared version is ready without a private conversion") {
            self.modelFact("Shared Hugging Face cache").exists &&
                self.modelActions("FLUX.2 klein").exists && self.modelActions("FLUX.2 klein").isEnabled &&
                !downloadRow.exists && !resume.exists && !self.files.fileExists(atPath: store.appending(path: "partial").path)
        }
        XCTAssertFalse(files.fileExists(atPath: store.appending(path: "installed").path))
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

    @discardableResult
    private func control(_ element: XCUIElement, in container: XCUIElement, line: UInt = #line) throws -> XCUIElement {
        try wait("The control at line \(line) is hittable inside its container") {
            guard element.exists, element.isEnabled, element.isHittable else { return false }
            let frame = element.frame
            return !frame.isEmpty && container.frame.contains(frame)
        }
        XCTAssertFalse(element.label.isEmpty && element.title.isEmpty, "Missing accessible name", line: line)
        return element
    }

    private var promptPanel: XCUIElement {
        let popover = app.popovers.firstMatch
        return popover.exists ? popover : mainWindow
    }

    private func clickInPopover(_ element: XCUIElement, line: UInt = #line) throws {
        try wait("The popover control at line \(line) appears") { element.exists }
        try control(element, in: promptPanel, line: line).click()
    }

    private func dismissPopover(_ element: XCUIElement) throws {
        app.typeKey(.escape, modifierFlags: [])
        try wait("The popover closes") { !element.exists }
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
        return app.windows.containing(.button, identifier: name).firstMatch
    }

    private func modelFact(_ text: String) -> XCUIElement {
        fact(text, in: modelsPanel)
    }

    private func fact(_ text: String, in container: XCUIElement) -> XCUIElement {
        container.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
    }

    private func modelActions(_ name: String) -> XCUIElement {
        modelsPanel.descendants(matching: .any).matching(identifier: "More actions for \(name)").firstMatch
    }

    private func modelPopup() -> XCUIElement? {
        // AppKit can expose a pop-up under its window or as a top-level menu.
        // Neither query descends into the system menu bar.
        for menus in [mainWindow.menus, app.children(matching: .menu)] {
            let item = "Manage Models…"
            let popup = menus.containing(.menuItem, identifier: item).firstMatch
            if popup.exists && popup.menuItems[item].isHittable { return popup }
        }
        return nil
    }

    private func capture(_ element: XCUIElement, named name: String) {
        let attachment = XCTAttachment(screenshot: element.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(scenario value: String = "default", connected: Bool = false,
                        darkAppearance: Bool = false, review: Bool = false, smallWindow: Bool = false,
                        scene: String? = nil) throws {
        continueAfterFailure = false
        let workspace = files.temporaryDirectory.appending(path: "StudioUI-\(UUID().uuidString)")
        try files.createDirectory(at: workspace, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        root = workspace
        try files.createDirectory(at: profile, withIntermediateDirectories: false)
        try files.createDirectory(at: mockData, withIntermediateDirectories: false)
        let resources = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
        try files.copyItem(at: resources.appending(path: "fixtures"), to: mockData.appending(path: "fixtures"))
        if value == "models-leftovers" {
            try Data().write(to: mockData.appending(path: "record-commands"))
        }
        if ["models-qwen", "models-qwen-turbo-missing", "models-qwen-turbo-memory", "qwen-ready", "qwen-turbo-ready"].contains(value) {
            try Data().write(to: mockData.appending(path: "running"))
        }
        if scene == "settings-different" { try Data().write(to: mockData.appending(path: "different-build")) }
        if ["history-preview", "review-result", "qwen-ready", "qwen-turbo-ready", "qwen-details"].contains(value) {
            let photo = try Data(contentsOf: resources.appending(path: "pear-1.jpg"))
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: photo))
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: mockData.appending(path: "review.png"))
        }
        try scenario(value)

        let application = XCUIApplication()
        application.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"]
        application.launchEnvironment["RESUT_STUDIO_REVIEW_PROFILE"] = profile.path
        if value == "engine-missing" { application.launchEnvironment["RESUT_STUDIO_REVIEW_SCENE"] = value }
        if review { application.launchEnvironment["RESUT_STUDIO_REVIEW_SCENE"] = "panel" }
        if let scene { application.launchEnvironment["RESUT_STUDIO_REVIEW_SCENE"] = scene }
        if connected { application.launchEnvironment["RESUT_STUDIO_UI_MOCK_CLI"] = executable.path }
        if darkAppearance { application.launchEnvironment["RESUT_STUDIO_REVIEW_APPEARANCE"] = "dark" }
        if smallWindow { application.launchEnvironment["RESUT_STUDIO_REVIEW_FRAME"] = "small" }
        application.launch()
        app = application
        let marker = profile.appending(path: "session/ui-test-ready")
        try wait("The app initialized its isolated profile") { self.files.fileExists(atPath: marker.path) }
        try wait("Studio’s main window appears") { self.mainWindow.exists }
        if connected && !value.hasPrefix("models") {
            try wait("Studio can create with the stopped mock Engine") {
                let size = self.mainWindow.buttons["Aspect ratio and size"]
                return size.exists && size.isEnabled
            }
        }
    }

    private func engineCommand(_ title: String) throws {
        let menu = app.menuBars.menuBarItems["Engine"]
        menu.click()
        let action = menu.menuItems[title]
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

    private func openStorageSettings() throws {
        try wait("Storage lists the model and cache locations") {
            self.storageSettingsWindow.buttons["Change Studio’s own models"].exists &&
                self.storageSettingsWindow.buttons["Change Shared models"].exists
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
        // XCTest's first predicate poll can take a second even when the UI is already ready.
        if condition() { return }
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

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
        cancel.click()
        try wait("The job ends as Cancelled") {
            !cancel.exists && self.staticText(in: self.mainWindow, containing: "Creation cancelled").exists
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

    private var modelsWindow: XCUIElement {
        app.windows.containing(.button, identifier: "Add from Link").firstMatch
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
        let models = modelsWindow
        let actions = try control(modelActions(qwen), in: models)
        let license = try control(models.links["\(qwen) license, \(terms)"], in: models)
        for name in fourModels {
            XCTAssertTrue(modelActions(name).exists, name)
            XCTAssertEqual(modelActions(name).label, "More actions for \(name)")
        }
        let live = modelFact("Up to QHD (2560 × 1440)")
        XCTAssertTrue(live.exists && live.frame.midY > actions.frame.midY && live.frame.midY < license.frame.midY)
        XCTAssertTrue(modelFact("\(qwen) ready").exists)
        XCTAssertTrue(modelFact(restriction).exists)
        XCTAssertTrue(modelFact("\(8_191.formatted()) tokens").exists)
        XCTAssertTrue(modelFact("If Qwen gets a direction or placement wrong, try a different seed.").exists)
        try checkQwenTimings()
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
        let refresh = models.buttons["Refresh Models"]
        try control(refresh, in: models).click()
        let copy = try control(models.buttons["Copy Command"], in: models)
        XCTAssertTrue(staticText(in: models, containing: "Not downloaded").exists)
        XCTAssertFalse(models.buttons["Download \(qwen)"].exists)
        capture(models, named: "Qwen missing setup")
        try checkQwenCopy(copy, command: "hf download Qwen/Qwen-Image-2.1 --revision \(qwenRevision)")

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
        try wait("The link sheet closes") { !sheet.exists }

        try scenario("models-qwen-incomplete")
        try control(refresh, in: models).click()
        let disclosure = try control(models.disclosureTriangles["Missing files in the shared cache"], in: models)
        XCTAssertTrue(staticText(in: models, containing: "Incomplete").exists)
        XCTAssertFalse(models.buttons["Download missing files for \(qwen)"].exists)
        let diagnostic = modelFact(".gitattributes: required file is missing.")
        XCTAssertFalse(diagnostic.exists)
        disclosure.click()
        try wait("The missing file and repair instructions are readable") {
            diagnostic.exists && !diagnostic.frame.isEmpty && models.frame.contains(diagnostic.frame) &&
                self.modelFact("Review the terms before use.").exists
        }
    }

    func testQwenTurboCardAndLookup() throws {
        try launch(scenario: "models-qwen-turbo-missing", connected: true, review: true)
        let models = modelsWindow
        let turboTitle = models.staticTexts[turbo]
        try wait("The two Qwen cards appear in order") {
            turboTitle.exists && self.modelActions(self.qwen).exists &&
                turboTitle.frame.minY < self.modelActions(self.qwen).frame.minY
        }
        XCTAssertTrue(modelFact("Recommended Qwen model").exists)
        XCTAssertTrue(modelFact("640 × 640 in 14 s").exists)
        XCTAssertTrue(models.links["\(turbo) license, \(terms)"].exists)
        XCTAssertFalse(models.buttons["Download \(turbo)"].exists)
        let copy = try control(models.buttons["Copy Command"], in: models)
        try checkQwenCopy(copy, command: turboCommand)
        capture(models, named: "Qwen Turbo missing setup")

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
    }

    private func checkQwenTimings() throws {
        let marker = "256 × 256 in"
        let rows = modelsWindow.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker))
        XCTAssertEqual(rows.count, 1)
        let speed = rows.firstMatch
        XCTAssertTrue(speed.exists && modelsWindow.frame.contains(speed.frame))
        XCTAssertEqual(speed.elementType, .staticText)
        let visible = ["256 × 256", "1024 × 1024", "2048 × 2048"]
        let readings = [(256, 256, 16), (1280, 736, 160), (1024, 1024, 172), (1536, 1024, 262),
                        (1920, 1088, 359), (1440, 2560, 721), (2560, 1440, 723), (2048, 2048, 853)]
        // AppKit exposes a static text's content as its value, or as its label.
        let text = try XCTUnwrap([speed.label, speed.value as? String].compactMap { $0 }.first { $0.contains(marker) })
        XCTAssertTrue(text.hasPrefix("Speed in tests"))
        let context = try XCTUnwrap(text.range(of: "Measured on a reference Mac. Times vary by Mac and prompt."))
        for (width, height, seconds) in readings {
            let size = "\(width) × \(height)"
            let minutes = seconds < 60 ? "" : "\((seconds / 60).formatted()) min "
            let sample = "\(size) in \(minutes)\((seconds % 60).formatted()) s"
            XCTAssertEqual(text.components(separatedBy: sample).count, 2, sample)
            XCTAssertEqual(text[..<context.lowerBound].contains(sample), visible.contains(size), sample)
        }
    }

    private func checkQwenCopy(_ button: XCUIElement, command: String) throws {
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
        guard before == board.changeCount else { return XCTFail("Pasteboard changed before Copy Command.") }
        defer {
            board.clearContents()
            if !saved.isEmpty { XCTAssertTrue(board.writeObjects(saved)) }
        }
        button.click()
        try wait("Copy Command writes exactly the pinned one-line command") {
            board.changeCount != before && board.string(forType: .string) == command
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
        try scenario("qwen-turbo-slow")
        try control(create, in: window).click()
        let cancel = window.buttons["Cancel"]
        let steps = fact("2 of 8 steps complete", in: window)
        let estimate = staticText(in: window, containing: "Under a minute left")
        try wait("Drawing shows progress and remaining time") { steps.exists && estimate.exists }
        checkFrame()
        try control(cancel, in: window)
        capture(window, named: "Qwen drawing with remaining time")
        app.typeKey(".", modifierFlags: .command)
        try wait("Command-period cancels creation and clears the estimate") {
            !cancel.exists && !estimate.exists && self.staticText(in: window, containing: "Creation cancelled").exists
        }
        checkFrame()
    }

    func testSharedModelsAreReadyWithoutAcquisition() throws {
        try launch(scenario: "models-cache", connected: true, review: true)
        let models = modelsWindow
        try wait("Three ready models point to the shared cache") {
            self.staticText(in: models, containing: "Shared Hugging Face cache").exists &&
                self.modelActions("FLUX.2 klein").exists && self.modelActions("FLUX.2 klein").isEnabled &&
                self.modelActions("Z-Image Turbo").exists && self.modelActions("FLUX 3 Image Klein").exists &&
                self.staticText(in: models, containing: "FLUX 3 Image Klein").exists
        }
        XCTAssertFalse(models.buttons["Download FLUX.2 klein"].exists)
        XCTAssertFalse(models.buttons["Remove FLUX.2 klein from Resut"].exists)
        XCTAssertFalse(models.buttons["Create smaller version…"].exists)
        XCTAssertFalse(self.modelFact("Up to QHD").exists)
        XCTAssertTrue(self.modelFact("About 3 times").exists)
        XCTAssertTrue(self.modelFact("About 10 times").exists)
        XCTAssertFalse(models.staticTexts["For Resut"].exists)
        XCTAssertTrue(modelFact("\(16_384.formatted()) characters").exists)
        XCTAssertTrue(modelFact("\(8_192.formatted()) tokens, roughly \(6_000.formatted()) words").exists)
        XCTAssertTrue(modelFact("Mostly non-commercial.").exists)
        XCTAssertTrue(models.links["FLUX.2 klein license, Apache 2.0"].exists)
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
        try wait("The initial inventory is ready") { self.modelActions("FLUX.2 klein").exists }
        try engineCommand("Start Engine")
        let models = modelsWindow
        try wait("The Engine reports different fitting presets") {
            self.modelFact("Up to QHD").exists &&
                self.modelFact("Up to Large (1024 × 1024)").exists
        }
        capture(models, named: "Model information on a smaller Mac")
        try engineCommand("Stop Engine")
        try wait("Stopping the Engine removes the estimates") {
            !self.modelFact("Up to QHD").exists &&
                !self.modelFact("Up to Large").exists
        }
    }

    func testIncompleteOffersOnlyTheMissingFiles() throws {
        try launch(scenario: "models-incomplete", connected: true, review: true)
        let models = modelsWindow
        let repair = models.buttons["Download missing files for FLUX.2 klein"]
        try wait("Incomplete offers a repair plan") { repair.exists && repair.isHittable }
        XCTAssertFalse(models.buttons["Download FLUX.2 klein"].exists)
        repair.click()
        let sheet = panel(containingButton: "Download")
        let amount = ByteCountFormatter.string(fromByteCount: 8, countStyle: .file)
        try wait("Only eight bytes are missing") { self.staticText(in: sheet, containing: amount).exists }
    }

    func testUnreadableOffersRefresh() throws {
        try launch(scenario: "models-unreadable", connected: true, review: true)
        let models = modelsWindow
        try wait("Access errors offer Refresh") {
            models.staticTexts["Can’t be read"].exists && models.buttons["Refresh FLUX.2 klein"].exists
        }
        XCTAssertFalse(models.buttons["Download FLUX.2 klein"].exists)
        XCTAssertFalse(models.buttons["Download missing files for FLUX.2 klein"].exists)
    }

    func testConflictRequiresSharedTrashConfirmation() throws {
        try launch(scenario: "models-conflict", connected: true, review: true)
        let models = modelsWindow
        let trash = models.buttons["Move FLUX.2 klein to Trash"]
        try wait("The file conflict offers Trash") { trash.exists && trash.isHittable }
        XCTAssertFalse(models.buttons["Download missing files for FLUX.2 klein"].exists)
        trash.click()
        try wait("Shared removal warns about other apps") {
            self.staticText(in: self.app, containing: "Other apps").exists
        }
    }

    func testOlderEngineOpensSettings() throws {
        try launch(scenario: "models-legacy-main", connected: true, review: true)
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
        let models = modelsWindow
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
        let models = modelsWindow
        let remove = models.buttons["Remove FLUX.2 klein 8-bit"]
        let removeZImage = models.buttons["Remove Z-Image Turbo 4-bit"]
        let download = models.buttons["Download FLUX.2 klein"]
        let missing = models.staticTexts["Not downloaded"].firstMatch
        let ready = models.descendants(matching: .any)["Z-Image Turbo ready"].firstMatch
        try wait("Stopped inventory shows downloads and private cleanup") {
            remove.exists && remove.isEnabled && removeZImage.exists && removeZImage.isEnabled &&
                download.exists && download.isEnabled && missing.exists && ready.exists
        }
        let size = ByteCountFormatter.string(fromByteCount: 128, countStyle: .file)
        XCTAssertTrue(staticText(in: models, containing: "Resut store · \(size)").exists)

        try engineCommand("Start Engine")
        try wait("Live inventory shows the same availability and cleanup, plus an estimate") {
            remove.exists && remove.isEnabled && removeZImage.exists && removeZImage.isEnabled &&
                download.exists && download.isEnabled && missing.exists && ready.exists &&
                self.modelFact("On this Mac").exists
        }
        XCTAssertFalse(models.buttons["Download Z-Image Turbo"].exists)
        XCTAssertFalse(staticText(in: models, containing: "Can’t be read").exists)
        XCTAssertFalse(staticText(in: models, containing: "Refresh to check").exists)
        try control(remove, in: models).click()
        let panel = panel(containingButton: "Remove")
        try wait("Private removal asks for confirmation") { panel.buttons["Remove"].isHittable }
        XCTAssertTrue(staticText(in: panel, containing: "Remove the 8-bit version of FLUX.2 klein?").exists)
        panel.buttons["Remove"].click()
        try wait("The model still needs downloading after cleanup") { !remove.exists && download.exists && download.isEnabled }
        let log = try String(contentsOf: mockData.appending(path: "commands"), encoding: .utf8)
        XCTAssertTrue(log.contains("model list"))
        XCTAssertTrue(log.contains("capabilities --json"))
        XCTAssertFalse(log.contains("model inspect"))
    }

    func testPrivateRemovalKeepsSharedSnapshot() throws {
        try launch(scenario: "models-mixed", connected: true, review: true)
        let models = modelsWindow
        let removeItem = models.buttons["Remove FLUX.2 klein 8-bit"]
        try wait("Only the private version offers removal") { removeItem.exists && removeItem.isHittable && removeItem.isEnabled }
        XCTAssertFalse(models.buttons["Remove FLUX.2 klein from Resut"].exists)
        removeItem.click()
        try wait("Removal explains the shared fallback") {
            self.staticText(in: self.panel(containingButton: "Remove"), containing: "stays available").exists
        }
        panel(containingButton: "Remove").buttons["Remove"].click()
        try wait("The shared model stays available after removal") {
            !removeItem.exists && self.staticText(in: models, containing: "still ready from the shared").exists
        }
    }

    func testModelCheckPlanCancelAndResume() throws {
        try launch(scenario: "models-list-wait", connected: true)
        try wait("Studio explains the first model check in the main window") {
            self.staticText(in: self.mainWindow, containing: "Checking your models…").exists
        }
        app.typeKey("m", modifierFlags: [.command, .shift])
        let models = modelsWindow
        let cancelCheck = models.buttons["Cancel Model Check"]
        try wait("The initial inventory is still checking") { cancelCheck.exists && cancelCheck.isHittable }
        let downloadRow = models.buttons["Download FLUX.2 klein"]
        XCTAssertFalse(downloadRow.exists)
        cancelCheck.click()
        try wait("Cancelled inventory does not imply a missing model") {
            self.staticText(in: models, containing: "Model check interrupted").exists && !downloadRow.exists
        }
        try scenario("models-missing")
        models.buttons["Refresh Models"].click()
        try wait("The completed inventory offers a download") { downloadRow.exists && downloadRow.isEnabled }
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
        capture(models, named: "Download confirmation")
        let store = profile.appending(path: "store")
        XCTAssertFalse(files.fileExists(atPath: store.path))
        download.click()
        let cancel = models.buttons["Cancel Model Change"]
        try wait("The Engine reports download progress") {
            cancel.exists && cancel.isEnabled && cancel.isHittable &&
                self.files.fileExists(atPath: store.appending(path: "partial").path)
        }
        cancel.click()
        let resume = models.buttons["Resume FLUX.2 klein"]
        try wait("The download can be resumed") { !cancel.exists && resume.exists && resume.isEnabled && resume.isHittable }
        resume.click()
        try wait("Resume checks the remaining transfer") {
            let sheet = self.panel(containingButton: "Download")
            return sheet.buttons["Download"].isEnabled && self.staticText(in: sheet, containing: "Already downloaded").exists
        }
        panel(containingButton: "Download").buttons["Download"].click()
        try wait("The shared version is ready without a private conversion") {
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
        fact(text, in: modelsWindow)
    }

    private func fact(_ text: String, in container: XCUIElement) -> XCUIElement {
        container.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
    }

    private func modelActions(_ name: String) -> XCUIElement {
        modelsWindow.descendants(matching: .any).matching(identifier: "More actions for \(name)").firstMatch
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
                        darkAppearance: Bool = false, review: Bool = false) throws {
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
        if ["models-qwen", "models-qwen-turbo-missing", "qwen-ready", "qwen-turbo-ready"].contains(value) {
            try Data().write(to: mockData.appending(path: "running"))
        }
        if ["review-result", "qwen-ready", "qwen-turbo-ready"].contains(value) {
            let photo = try Data(contentsOf: resources.appending(path: "pear-1.jpg"))
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: photo))
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: mockData.appending(path: "review.png"))
        }
        try scenario(value)

        let application = XCUIApplication()
        // A Models window restored from an earlier run would cover the main window.
        application.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"]
        application.launchEnvironment["RESUT_STUDIO_REVIEW_PROFILE"] = profile.path
        if review { application.launchEnvironment["RESUT_STUDIO_REVIEW_SCENE"] = value }
        if connected { application.launchEnvironment["RESUT_STUDIO_UI_MOCK_CLI"] = executable.path }
        if darkAppearance { application.launchEnvironment["RESUT_STUDIO_REVIEW_APPEARANCE"] = "dark" }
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
        let tab = settingsWindow.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ AND elementType IN %@", "Storage",
            [XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.radioButton.rawValue,
             XCUIElement.ElementType.tab.rawValue]
        )).firstMatch
        try wait("The Storage tab is available") { tab.exists && tab.isHittable }
        tab.click()
        try wait("Storage lists the model and cache locations") {
            self.storageSettingsWindow.buttons["Change Model store"].exists &&
                self.storageSettingsWindow.buttons["Change Hugging Face cache"].exists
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

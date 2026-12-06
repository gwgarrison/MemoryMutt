import XCTest

/// End-to-end smoke tests: each one launches the app on a fresh in-memory store (see
/// `UITestData`) and drives one real user flow to completion. They are the automated
/// half of the pre-release checklist — run them with `fastlane ios test`.
@MainActor
final class SmokeTests: XCTestCase {

    private var app: XCUIApplication!

    /// The seeded "Smoke Deck" — kept in sync with `UITestData.pairs`.
    private let answers = ["uno": "one", "dos": "two", "tres": "three",
                           "cuatro": "four", "cinco": "five", "seis": "six"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extraArguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-UITestEmptyStore", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extraArguments
        app.launch()
    }

    // MARK: - First launch

    func testFirstLaunchAddStarterDeck() {
        launch()
        openTab("Decks")
        let add = app.buttons["starterDeck.add.world_capitals"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Starter decks should be offered on first launch")
        add.tap()

        let deckCell = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "World Capitals,")).firstMatch
        XCTAssertTrue(deckCell.waitForExistence(timeout: 10))
        XCTAssertTrue(deckCell.label.contains("248 cards"), "Got: \(deckCell.label)")
    }

    // MARK: - Study modes

    func testFlashcardSession() {
        startStudying(mode: "Flashcard")
        finish {
            if app.buttons["Show Answer"].exists { app.buttons["Show Answer"].tap() }
            tapIfPresent(app.buttons["Know It"])
        }
        assertStudiedSomething()
    }

    func testMultipleChoiceSession() {
        startStudying(mode: "Multiple Choice")
        finish {
            tapAnyAnswer()
            tapIfPresent(app.buttons["Next"])
        }
        assertStudiedSomething()
    }

    func testTrueFalseSession() {
        startStudying(mode: "True / False")
        finish {
            tapIfPresent(app.buttons["True"])
            tapIfPresent(app.buttons["Next"])
        }
        assertStudiedSomething()
    }

    func testMatchGameSession() {
        startStudying(mode: "Match Game")
        // Pair each visible question tile with its answer tile.
        for (front, back) in answers where app.staticTexts[front].exists {
            app.staticTexts[front].firstMatch.tap()
            app.staticTexts[back].firstMatch.tap()
        }
        finish { }
        assertStudiedSomething()
    }

    func testWordSearchSession() {
        startStudying(mode: "Word Search")
        let firstCell = app.descendants(matching: .any)["wordSearch.cell.0.0"].firstMatch
        XCTAssertTrue(firstCell.waitForExistence(timeout: 5), "Word search grid should appear")
        XCTAssertTrue(app.descendants(matching: .any)["wordSearch.clue"].firstMatch.exists, "Clues should be listed")
        // Where words land is random, so end the puzzle through Give Up; the grid
        // logic itself is covered by WordSearchTests.
        finish {
            tapIfPresent(app.buttons["Give Up"])
            tapIfPresent(app.buttons["Finish"])
        }
        assertStudiedSomething()
    }

    func testSpeedRoundSession() {
        startStudying(mode: "Speed Round")
        finish(timeout: 90) { tapAnyAnswer() }
        assertStudiedSomething()
    }

    // MARK: - Rescue Round

    func testRescueRoundClearsTroubleCard() {
        launch("-UITestTroubleCard")
        openTab("Decks")
        openDeck(named: "Smoke Deck")

        let rescue = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Rescue Trouble Cards")).firstMatch
        XCTAssertTrue(rescue.waitForExistence(timeout: 5), "The seeded trouble card should offer a rescue")
        rescue.tap()
        app.buttons["Start Rescue"].tap()

        finish {
            // Step 1: pick the right answer for "uno". Step 2: recall it.
            if app.buttons["one"].exists && app.buttons["one"].isHittable {
                app.buttons["one"].tap()
            }
            tapIfPresent(app.buttons["Next"])
            tapIfPresent(app.buttons["Show Answer"])
            tapIfPresent(app.buttons["Know It"])
        }
        XCTAssertFalse(rescue.waitForExistence(timeout: 2), "Rescued card should no longer be trouble")
    }

    // MARK: - Editing

    func testCreateEditAndDeleteDeckAndCard() {
        launch()
        openTab("Decks")

        app.navigationBars.buttons["Add"].tap()
        tapIfPresent(app.buttons["New Deck"])
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Kitchen Words")
        app.buttons["Create"].tap()
        openDeck(named: "Kitchen Words")

        // Add a card.
        let addCard = app.buttons["Add Card"].firstMatch
        XCTAssertTrue(addCard.waitForExistence(timeout: 5))
        addCard.tap()
        field("Front (Question)").tap()
        app.typeText("la cuchara")
        field("Back (Answer)").tap()
        app.typeText("spoon")
        app.navigationBars.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["la cuchara"].waitForExistence(timeout: 5))

        // Edit it.
        app.staticTexts["la cuchara"].tap()
        let back = field("Back (Answer)")
        XCTAssertTrue(back.waitForExistence(timeout: 5), app.debugDescription)
        back.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()   // caret at the end
        back.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10) + "soup spoon")
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["soup spoon"].waitForExistence(timeout: 5))

        // Delete it.
        app.staticTexts["la cuchara"].tap()
        let deleteCard = app.buttons["Delete Card"]
        for _ in 0..<3 where !deleteCard.exists { app.swipeUp() }   // forms build rows lazily
        deleteCard.tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["la cuchara"].waitForNonExistence(timeout: 5))

        // Delete the deck.
        openDeckMenu()
        app.buttons["Delete Deck"].tap()
        app.alerts.buttons["Delete"].tap()
        let deckCell = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Kitchen Words")).firstMatch
        XCTAssertTrue(deckCell.waitForNonExistence(timeout: 5))
    }

    // MARK: - Settings

    func testSettingsHasNoTipJarAndOpensPrivacyPolicy() {
        launch()
        openTab("Settings")
        sleep(3)   // let the App Store products request come back empty
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertFalse(app.buttons["Tip Jar"].exists, "Tip Jar must stay hidden without App Store products")

        app.buttons["Reset to Defaults"].firstMatch.tap()
        tapIfPresent(app.alerts.buttons.element(boundBy: 1))

        let privacy = app.descendants(matching: .any)["Privacy Policy"].firstMatch
        XCTAssertTrue(privacy.waitForExistence(timeout: 5))
        privacy.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "does not collect")).firstMatch
            .waitForExistence(timeout: 5))
    }

    // MARK: - Rotation

    func testStudySetupSurvivesRotation() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone-only check") }
        launch("-UITestSeedDeck")
        openTab("Study")
        openStudyDeck()
        XCUIDevice.shared.orientation = .landscapeLeft
        let start = app.buttons["Start Studying"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.buttons["Show Answer"].waitForExistence(timeout: 5))
    }

    // MARK: - Helpers

    private func openTab(_ name: String) {
        let tab = app.tabBars.buttons[name].firstMatch
        if tab.waitForExistence(timeout: 10) {
            tab.tap()
        } else {
            app.buttons[name].firstMatch.tap()   // iPad renders tabs as plain buttons
        }
    }

    private func openDeck(named name: String) {
        let cell = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "\(name),")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 5), "No deck cell for \(name)")
        cell.tap()
    }

    private func openDeckMenu() {
        let more = app.navigationBars.buttons["More"]
        if more.exists { more.tap() } else { app.navigationBars.buttons.allElementsBoundByIndex.last?.tap() }
    }

    private func openStudyDeck() {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", UITestDeck.name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Seeded deck should be ready to study")
        row.tap()
    }

    private func startStudying(mode: String) {
        launch("-UITestSeedDeck")
        openTab("Study")
        openStudyDeck()

        let picker = app.buttons["studyModePicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        app.buttons[mode].firstMatch.tap()
        app.buttons["Start Studying"].firstMatch.tap()
    }

    /// Run `step` until the session's completion screen ("Done") appears.
    private func finish(timeout: TimeInterval = 45, _ step: () -> Void) {
        let deadline = Date().addingTimeInterval(timeout)
        let done = app.buttons["Done"]
        while !done.exists {
            XCTAssertLessThan(Date(), deadline, "Session never finished. Hierarchy:\n\(app.debugDescription)")
            if Date() >= deadline { return }
            step()
        }
        done.tap()
        // Match Game has its own results screen before the session summary.
        if done.waitForExistence(timeout: 2) { done.tap() }
    }

    /// The finished session must be saved: Statistics lists it under Recent Sessions.
    private func assertStudiedSomething() {
        openTab("Statistics")
        let sessionRow = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[1-9][0-9]* cards")).firstMatch
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 5), "No session listed under Recent Sessions")
        XCTAssertFalse(app.staticTexts["No study sessions yet"].exists)
    }

    /// Tap whichever answer choice is on screen. Choices advance on their own a moment
    /// after a tap, so live element queries race the UI and fail the test. Instead take
    /// one snapshot of the screen (which throws rather than fails) and tap a point in it.
    private func tapAnyAnswer() {
        let known = Set(answers.values)
        guard let root = try? app.snapshot() else { return }
        var pending = [root]
        while let node = pending.popLast() {
            let frame = node.frame
            if node.elementType == .button, known.contains(node.label), frame.minX.isFinite, !frame.isEmpty {
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
                    .tap()
                return
            }
            pending.append(contentsOf: node.children)
        }
    }

    /// Multi-line SwiftUI text fields surface as either text fields or text views.
    private func field(_ placeholder: String) -> XCUIElement {
        let textField = app.textFields[placeholder].firstMatch
        return textField.waitForExistence(timeout: 3) ? textField : app.textViews[placeholder].firstMatch
    }

    private func tapIfPresent(_ element: XCUIElement) {
        if element.exists && element.isHittable { element.tap() }
    }
}

private enum UITestDeck {
    static let name = "Smoke Deck"
}

import XCTest

final class BroadsheetUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchSwitchEditionAndGrabAll() throws {
        let app = XCUIApplication()
        app.launch()

        // Verify core Masthead controls appear immediately with zero onboarding wall
        let editionButton = app.buttons["editionPickerButton"]
        XCTAssertTrue(editionButton.waitForExistence(timeout: 8))

        let grabAllButton = app.buttons["grabAllButton"]
        XCTAssertTrue(grabAllButton.exists)

        // Open Edition Picker and verify Worldwide Auto-Detect + Countries list
        editionButton.tap()
        let autoDetect = app.buttons["autoDetectCountryRow"]
        XCTAssertTrue(autoDetect.waitForExistence(timeout: 5))

        // Dismiss picker
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Switch to World category chip
        let worldChip = app.buttons["categoryChip_world"]
        if worldChip.waitForExistence(timeout: 4) {
            worldChip.tap()
        }
    }
}

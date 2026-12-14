import XCTest

final class PlantUITests: XCTestCase {
  func testGuestGarden() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITest", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    func screenshot(_ name: String) {
      let attachment = XCTAttachment(screenshot: app.screenshot())
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    func tap(_ element: XCUIElement) {
      XCTAssertTrue(element.waitForExistence(timeout: 10), element.description)
      element.tap()
    }
    tap(app.buttons["symptoms"])
    XCTAssertFalse(app.buttons["submitSymptoms"].isEnabled)
    tap(app.buttons["part.leaves"])
    if !app.buttons["symptom.spots"].isHittable { app.swipeUp() }
    tap(app.buttons["symptom.spots"])
    XCTAssertTrue(app.buttons["submitSymptoms"].isEnabled)
    screenshot("Symptoms")
    tap(app.tabBars.buttons["Scan"])
    tap(app.buttons["demoScan"])
    XCTAssertTrue(app.descendants(matching: .any)["verdict"].waitForExistence(timeout: 5))
    screenshot("Diagnosis")
    tap(app.buttons["assign"])
    tap(app.buttons["newPlant"])
    let name = app.textFields["plantName"]
    tap(name)
    name.typeText("Florence\n")
    tap(app.buttons["savePlant"])
    XCTAssertTrue(app.descendants(matching: .any)["plant.Florence"].waitForExistence(timeout: 8))
    screenshot("Garden")
    tap(app.buttons["calendar"])
    XCTAssertTrue(app.navigationBars["Care calendar"].waitForExistence(timeout: 5))
    screenshot("Calendar")
    tap(app.tabBars.buttons["Profile"])
    tap(app.buttons["Русский"])
    XCTAssertTrue(app.tabBars.buttons["Сад"].waitForExistence(timeout: 5))
    screenshot("Profile-RU")
    tap(app.buttons["English"])
  }
}

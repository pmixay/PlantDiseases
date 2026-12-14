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

extension PlantUITests {
  func testResultActions() {
    continueAfterFailure = false
    let app = XCUIApplication()
    func check(
      _ state: String, _ title: String, garden: Bool, frontier: Bool? = nil, upgrade: Bool = false
    ) {
      app.launchArguments = [
        "-UITest", "-" + state, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      ]
      if frontier == true { app.launchArguments.append("-frontier") }
      app.launch()
      defer { app.terminate() }
      XCTAssertTrue(app.tabBars.buttons["Scan"].waitForExistence(timeout: 10))
      app.tabBars.buttons["Scan"].tap()
      app.buttons["demoScan"].tap()
      let verdict = app.descendants(matching: .any)["verdict"].firstMatch
      XCTAssertTrue(verdict.waitForExistence(timeout: 8))
      XCTAssertTrue(verdict.label.contains(title), verdict.label)
      XCTAssertEqual(app.buttons["assign"].exists, garden)
      XCTAssertEqual(app.buttons["improve"].exists, upgrade)
      XCTAssertEqual(app.buttons["frontier"].exists, frontier != nil)
      if let frontier {
        XCTAssertEqual(app.buttons["frontier"].isEnabled, frontier)
        XCTAssertEqual(app.staticTexts["The larger model is unavailable."].exists, !frontier)
      }
      if !garden && !upgrade {
        XCTAssertFalse(app.staticTexts["Care plan"].exists)
        XCTAssertFalse(app.staticTexts["Keep the foliage dry."].exists)
      }
      let attachment = XCTAttachment(screenshot: app.screenshot())
      attachment.name = state + (frontier == true ? "-available" : "")
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    check("healthy", "Healthy", garden: true)
    check("nonplant", "Not a plant", garden: false)
    check("blur", "Blurry photo", garden: false)
    check("ood", "Inconclusive result", garden: false, frontier: false)
    check("offline", "Leaf spot", garden: false, upgrade: true)
    check("uncertain", "Leaf spot", garden: true, frontier: false)
    check("uncertain", "Leaf spot", garden: true, frontier: true)
  }
}

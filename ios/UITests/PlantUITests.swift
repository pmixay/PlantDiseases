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
    // An empty garden goes straight to the create sheet, as on Android; the name comes
    // suggested from the scan, so it is cleared first.
    let name = app.textFields["plantName"]
    tap(name)
    let suggested = (name.value as? String) ?? ""
    name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: suggested.count))
    name.typeText("Florence\n")
    tap(app.buttons["savePlant"])
    // Saving stays on the result, as on Android.
    tap(app.buttons["done"])
    tap(app.tabBars.buttons["Garden"])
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
        XCTAssertEqual(
          app.descendants(matching: .any)["frontierUnavailable"].exists, !frontier)
      }
      if !garden && !upgrade {
        XCTAssertFalse(app.descendants(matching: .any)["carePlan"].exists)
        XCTAssertFalse(app.staticTexts["Keep the foliage dry."].exists)
      }
      let attachment = XCTAttachment(screenshot: app.screenshot())
      attachment.name = state + (frontier == true ? "-available" : "")
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    check("healthy", "Healthy", garden: true)
    check("nonplant", "Not a plant", garden: false)
    check("blur", "Inconclusive scan", garden: false)
    check("ood", "Inconclusive scan", garden: false, frontier: false)
    check("offline", "Leaf spot", garden: false, upgrade: true)
    check("uncertain", "Leaf spot", garden: true, frontier: false)
    check("uncertain", "Leaf spot", garden: true, frontier: true)
  }
}

extension PlantUITests {
  /// Opens every tab and the main screens behind them and keeps a picture of each. Demo
  /// mode has no network and no account, so this proves only that the screens build, lay
  /// out and survive being opened: what they do with real data needs a phone.
  func testTour() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITest", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    func screenshot(_ name: String) {
      let attachment = XCTAttachment(screenshot: app.screenshot())
      attachment.name = "Tour-" + name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    func tap(_ element: XCUIElement) {
      XCTAssertTrue(element.waitForExistence(timeout: 10), element.description)
      element.tap()
    }
    func back() { tap(app.navigationBars.buttons.firstMatch) }
    func title(_ name: String) {
      XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 8), name)
    }

    title("PlantDiseases")
    screenshot("Home")
    tap(app.buttons["Disease guide"])
    title("Disease guide")
    screenshot("Guide")
    back()

    tap(app.tabBars.buttons["Community"])
    title("Community")
    screenshot("Community")

    tap(app.tabBars.buttons["Scan"])
    title("Scan")
    screenshot("Scan")

    tap(app.tabBars.buttons["Garden"])
    title("My Garden")
    screenshot("Garden-empty")
    tap(app.buttons["addPlant"])
    let name = app.textFields["plantName"]
    tap(name)
    name.typeText("Monstera\n")
    screenshot("Plant-editor")
    tap(app.buttons["savePlant"])
    tap(app.descendants(matching: .any)["plant.Monstera"].firstMatch)
    title("Monstera")
    screenshot("Plant")
    app.swipeUp()
    screenshot("Plant-care")
    app.swipeUp()
    app.swipeUp()
    screenshot("Plant-moon")
    back()

    tap(app.tabBars.buttons["Profile"])
    title("Profile")
    screenshot("Profile")
    tap(app.buttons["See plans"])
    title("Plans")
    screenshot("Plans")
    back()
    if !app.buttons["Community Rules"].isHittable { app.swipeUp() }
    tap(app.buttons["Community Rules"])
    XCTAssertTrue(app.staticTexts["What belongs here"].waitForExistence(timeout: 8))
    screenshot("Rules")
    back()
    app.swipeDown()
    // A guest's sign-in opens in place, as a sheet: the account disclosure first, then the
    // email form. Demo mode forgets the acceptance, so every run starts at the disclosure.
    tap(app.buttons["Sign in"])
    XCTAssertTrue(app.buttons["Accept and continue"].waitForExistence(timeout: 8))
    screenshot("Sign-in-disclosure")
    if !app.buttons["Accept and continue"].isHittable { app.swipeUp() }
    tap(app.buttons["Accept and continue"])
    XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 8))
    screenshot("Sign-in")
  }
}

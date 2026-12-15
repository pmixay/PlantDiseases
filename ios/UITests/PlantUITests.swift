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
    // A pushed screen has no tab bar, as on Android: back to the tab first.
    tap(app.navigationBars.buttons.firstMatch)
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
    // Plants live in rooms: a plant without one is in the unassigned bucket.
    tap(app.descendants(matching: .any)["room.unassigned"].firstMatch)
    XCTAssertTrue(app.descendants(matching: .any)["plant.Florence"].waitForExistence(timeout: 8))
    screenshot("Garden")
    tap(app.navigationBars.buttons.firstMatch)
    tap(app.buttons["calendar"])
    XCTAssertTrue(app.navigationBars["Care calendar"].waitForExistence(timeout: 5))
    screenshot("Calendar")
    tap(app.navigationBars.buttons.firstMatch)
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

    // Home draws its own header, as Android's tabs do: there is no navigation bar title.
    XCTAssertTrue(app.descendants(matching: .any)["homeGreeting"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["notifications"].exists)
    XCTAssertTrue(app.buttons["homeScan"].exists)
    screenshot("Home")
    app.swipeUp()
    screenshot("Home-carousels")
    app.swipeDown()
    tap(app.buttons["guide"])
    XCTAssertTrue(app.textFields["guideSearch"].waitForExistence(timeout: 8))
    screenshot("Guide")
    back()

    tap(app.tabBars.buttons["Community"])
    XCTAssertTrue(app.buttons["forumSearch"].waitForExistence(timeout: 8), "Community")
    screenshot("Community")

    tap(app.tabBars.buttons["Scan"])
    // The scan tab is the camera page with no title bar, as on Android: its shutter is there.
    XCTAssertTrue(app.buttons["camera"].waitForExistence(timeout: 8))
    screenshot("Scan")

    tap(app.tabBars.buttons["Garden"])
    // The Garden tab has a plain page header, not a navigation bar title.
    XCTAssertTrue(app.staticTexts["My Garden"].waitForExistence(timeout: 8))
    screenshot("Garden-empty")
    tap(app.buttons["addPlant"])
    let name = app.textFields["plantName"]
    tap(name)
    name.typeText("Monstera\n")
    screenshot("Plant-editor")
    tap(app.buttons["savePlant"])
    tap(app.descendants(matching: .any)["room.unassigned"].firstMatch)
    tap(app.descendants(matching: .any)["plant.Monstera"].firstMatch)
    title("Monstera")
    screenshot("Plant")
    app.swipeUp()
    screenshot("Plant-care")
    app.swipeUp()
    app.swipeUp()
    screenshot("Plant-moon")
    // Out of the plant and out of its room: the tab bar is back on the Garden tab.
    back()
    back()

    tap(app.tabBars.buttons["Profile"])
    XCTAssertTrue(app.staticTexts["profileTitle"].waitForExistence(timeout: 8))
    screenshot("Profile")
    tap(app.buttons["seePlans"])
    XCTAssertTrue(app.staticTexts["plansStatus"].waitForExistence(timeout: 8))
    screenshot("Plans")
    back()
    // A guest's member-only action opens the quick sign-in sheet in place.
    if !app.buttons["profileAchievements"].isHittable { app.swipeUp() }
    tap(app.buttons["profileAchievements"])
    XCTAssertTrue(app.staticTexts["quickSignInTitle"].waitForExistence(timeout: 8))
    screenshot("Quick-sign-in")
    app.swipeDown(velocity: .fast)
    // The account screen: the account disclosure first (with the community rules), then the
    // email form. Demo mode forgets the acceptance, so every run starts at the disclosure.
    if !app.buttons["profileSignIn"].isHittable { app.swipeDown() }
    tap(app.buttons["profileSignIn"])
    title("Account")
    tap(app.buttons["emailSignIn"])
    XCTAssertTrue(app.buttons["disclosureAccept"].waitForExistence(timeout: 8))
    screenshot("Sign-in-disclosure")
    tap(app.buttons["disclosureRules"])
    XCTAssertTrue(app.staticTexts["What belongs here"].waitForExistence(timeout: 8))
    screenshot("Rules")
    tap(app.buttons["rulesClose"])
    if !app.buttons["disclosureAccept"].isHittable { app.swipeUp() }
    tap(app.buttons["disclosureAccept"])
    XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 8))
    screenshot("Sign-in")
  }
}

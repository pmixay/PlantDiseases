import XCTest

@testable import PlantCore

final class ParityTests: XCTestCase {
  func testAndroidHistories() throws {
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let csv = try String(
      contentsOf: repo.appendingPathComponent("android/app/src/test/resources/health.csv"),
      encoding: .utf8)
    let now = Date(timeIntervalSince1970: 0)
    let cases = csv.split(separator: "\n").dropFirst()
    XCTAssertEqual(cases.count, 13)
    for line in cases {
      let cols = line.split(separator: ",").map(String.init)
      let history = cols[1].split(separator: "|").map { input -> Health.Reading in
        let scan = input.split(separator: ":")
        return Health.Reading(
          date: now.addingTimeInterval(-Double(scan[0])! * 3600),
          healthy: scan[1] == "1", confidence: Float(scan[2])!)
      }
      let h = Health(
        history, now: now, active: cols[2] == "1", due: Int(cols[3])!, done: Int(cols[4])!)
      XCTAssertEqual(h.status.rawValue.uppercased(), cols[5], cols[0])
      XCTAssertEqual(h.score, Int(cols[6]), cols[0])
      XCTAssertEqual(h.delta, Int(cols[7]), cols[0])
    }
  }

  func testContract() throws {
    var probs = Dictionary(uniqueKeysWithValues: Diagnosis.labels.map { ($0, Float(0)) })
    probs["healthy"] = 0.9
    probs["leaf_spot"] = 0.1
    var result = Diagnosis(
      class_name: "healthy", disease_name: "Healthy", confidence: 0.9, all_probs: probs,
      top_k: [.init(class: "healthy", confidence: 0.9)])
    XCTAssertTrue(try result.validated().canAssign)
    XCTAssertFalse(result.offersFrontier)
    result.warnings = ["uncertain_healthy"]
    XCTAssertTrue(result.offersFrontier)
    result.warnings = ["offline_aqua"]
    XCTAssertFalse(result.offersFrontier)
    XCTAssertFalse(result.canAssign)
    result.warnings = ["nap_ood_gated"]
    XCTAssertEqual(result.reason, "ood")
    XCTAssertFalse(result.canAssign)
    result.warnings = ["blurry_image"]
    XCTAssertThrowsError(try result.validated())
    XCTAssertNoThrow(try Diagnosis(warnings: ["blurry_image"]).validated())
    result.warnings = nil
    result.confidence = 0.1
    XCTAssertThrowsError(try result.validated())
    XCTAssertThrowsError(try Diagnosis().validated())
    XCTAssertThrowsError(try Diagnosis(available: false).validated())
    XCTAssertFalse(Diagnosis(class_name: "not_a_plant").offersFrontier)
  }

  func testPhotoRequest() {
    let photo = Data([0xff, 0xd8, 0xff, 0xd9])
    let req = API.photo(photo, locale: "ru", family: "frontier")
    XCTAssertEqual(
      req.url?.absoluteString,
      "https://pdis.arbuz.lol/api/analyze?family=frontier&locale=ru&training_consent=false")
    XCTAssertNotNil(req.httpBody?.range(of: photo))
    XCTAssertNotNil(req.value(forHTTPHeaderField: "X-Idempotency-Key"))
    XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"))
    XCTAssertEqual(API.photo(photo, locale: "en", identify: true).url?.path, "/api/identify")
  }

  func testGardenRoundTripAndExclusion() throws {
    let plant = Plant(name: "Fern")
    let d = Diagnosis(class_name: "healthy", confidence: 0.8)
    let garden = Garden(
      plants: [plant],
      scans: [
        Scan(plantID: plant.id, result: d),
        Scan(plantID: plant.id, result: Diagnosis(class_name: "not_a_plant", confidence: 1)),
      ])
    let copy = try JSONDecoder().decode(Garden.self, from: JSONEncoder().encode(garden))
    XCTAssertEqual(copy.plants.first?.name, "Fern")
    XCTAssertEqual(copy.health(plant.id).status, .unknown)
  }
}

extension ParityTests {
  func testAndroidContent() throws {
    let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(
        "android_content.py")
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["python3", script.path]
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    XCTAssertEqual(process.terminationStatus, 0)
    let content = try JSONDecoder().decode(AndroidContent.self, from: data)
    XCTAssertEqual(Set(content.cards.keys), Set(Diagnosis.labels).subtracting(["not_a_plant"]))
    XCTAssertEqual(
      content.questions.map(\.id), ["part", "symptom", "pattern", "moisture", "pests"])
    XCTAssertEqual(content.cards["leaf_spot"]?.days, 8)
    XCTAssertEqual(content.label("submit", ru: true), "Показать возможные проблемы")
    XCTAssertEqual(content.label("submit", ru: false), "See likely issues")
  }
}

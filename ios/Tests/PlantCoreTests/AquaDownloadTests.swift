import Foundation
import XCTest

@testable import PlantCore

@available(macOS 14, *)
final class AquaDownloadTests: XCTestCase {
  @MainActor
  func testAutomaticAndManualRequestsShareOneInstall() async throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AquaDownload(installed: false, defaults: defaults)
    try await model.install(automatic: true) {
      XCTAssertTrue(model.fetching)
      try await model.install(automatic: false) { XCTFail("Concurrent download") }
    }
    XCTAssertFalse(model.fetching)
    XCTAssertTrue(model.installed)
    try await model.install(automatic: true) { XCTFail("Already installed") }
    let relaunched = AquaDownload(installed: true, defaults: defaults)
    try await relaunched.install(automatic: true) { XCTFail("Already on disk") }
  }

  @MainActor
  func testRetryAndExplicitRemovalAcrossLaunches() async throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AquaDownload(installed: false, defaults: defaults)
    do {
      try await model.install(automatic: true) { throw URLError(.timedOut) }
      XCTFail("Expected a timeout")
    } catch URLError.timedOut {}
    XCTAssertFalse(model.fetching)
    XCTAssertFalse(model.installed)
    try await model.install(automatic: true) {}
    XCTAssertTrue(model.installed)
    XCTAssertThrowsError(try model.remove { throw CocoaError(.fileWriteNoPermission) })
    XCTAssertTrue(model.installed)
    try model.remove {}
    XCTAssertFalse(model.installed)
    let relaunched = AquaDownload(installed: false, defaults: defaults)
    try await relaunched.install(automatic: true) { XCTFail("User removed Aqua") }
    try await relaunched.install(automatic: false) {}
    XCTAssertTrue(relaunched.installed)
    let missing = AquaDownload(installed: false, defaults: defaults)
    try await missing.install(automatic: true) {}
    XCTAssertTrue(missing.installed)
  }
}

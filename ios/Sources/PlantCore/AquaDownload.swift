import Foundation
import Observation

/// Shared by the launch task, connectivity changes and Profile. A deliberate removal
/// survives relaunches, but a failed automatic download can be retried.
@available(macOS 14, *)
@MainActor
@Observable
final class AquaDownload {
  private static let removedKey = "aqua.removed"
  private let defaults: UserDefaults
  private(set) var installed: Bool
  private(set) var fetching = false

  init(installed: Bool, defaults: UserDefaults = .standard) {
    self.installed = installed
    self.defaults = defaults
  }

  func install(automatic: Bool, using download: () async throws -> Void) async throws {
    guard !installed, !fetching else { return }
    if automatic && defaults.bool(forKey: Self.removedKey) { return }
    fetching = true
    defer { fetching = false }
    try await download()
    defaults.removeObject(forKey: Self.removedKey)
    installed = true
  }

  func remove(using delete: () throws -> Void) throws {
    guard installed, !fetching else { return }
    try delete()
    defaults.set(true, forKey: Self.removedKey)
    installed = false
  }
}

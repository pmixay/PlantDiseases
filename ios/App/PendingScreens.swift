import SwiftUI

// Screens that Home, Profile and onboarding already open and that are being built. Each
// stand-in is deleted when its screen lands.

struct NotificationsView: View {
  var body: some View { PendingScreen() }
}

struct SpeciesIdentifyView: View {
  var body: some View { PendingScreen() }
}

struct LightMeterView: View {
  var body: some View { PendingScreen() }
}

struct WaterCalculatorView: View {
  var body: some View { PendingScreen() }
}

struct MyScansView: View {
  var body: some View { PendingScreen() }
}

struct PrivacyPolicyView: View {
  var body: some View { PendingScreen() }
}

struct PendingScreen: View {
  @EnvironmentObject var s: Store
  var body: some View {
    Text(s.t("This screen is being built.", "Этот экран в разработке.")).padding()
  }
}

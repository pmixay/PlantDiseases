import SwiftUI

// Stands in for the plans screen until the account work is merged, so the scan and garden
// screens compile on their own. Removed with that merge.
struct PlansView: View {
  @EnvironmentObject var s: Store
  var body: some View {
    StateNote(icon: "star", text: s.t("Plans", "Тарифы")).navigationTitle(s.t("Plans", "Тарифы"))
  }
}

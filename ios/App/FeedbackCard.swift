import SwiftUI

/// "Was this right?" under a result. Feedback goes only with a receipt of the response, one
/// per scan. A "yes" sends no photo. A "no" asks which it was, says the cropped leaf photo is
/// uploaded for retraining and sends it only after that button is pressed.
struct FeedbackCard: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let scan: Scan
  let kind: ResultState.FeedbackKind
  @State private var sent = false
  @State private var sending = false
  @State private var correcting = false
  @State private var note: ScanText?

  init(scan: Scan, kind: ResultState.FeedbackKind) {
    self.scan = scan
    self.kind = kind
    _sent = State(
      initialValue: UserDefaults.standard.bool(forKey: FeedbackFlow.storageKey + scan.id.uuidString))
  }

  var body: some View {
    if kind != .none, scan.result.feedback_receipt != nil {
      VStack(alignment: .leading, spacing: 10) {
        Text(kind == .isAPlant ? FeedbackFlow.rejectionTitle(s) : FeedbackFlow.title(s))
          .font(.headline)
        if sent {
          Text(note?(s) ?? FeedbackFlow.thanks(s))
        } else if kind == .isAPlant {
          Button {
            submit(correct: false, corrected: "is_a_plant", reason: nil, image: true)
          } label: {
            Label(FeedbackFlow.isAPlant(s), systemImage: "leaf").frame(maxWidth: .infinity)
          }.glassButton().disabled(sending).accessibilityIdentifier("feedbackIsPlant")
          Text(FeedbackFlow.correctionDisclosure(s)).font(.caption)
        } else {
          GlassGroup(spacing: 12) {
            HStack(spacing: 12) {
              Button {
                submit(correct: true, corrected: nil, reason: nil, image: false)
              } label: {
                Label(FeedbackFlow.yes(s), systemImage: "hand.thumbsup").frame(maxWidth: .infinity)
              }.glassButton().accessibilityIdentifier("feedbackYes")
              Button {
                correcting = true
              } label: {
                Label(FeedbackFlow.no(s), systemImage: "hand.thumbsdown").frame(maxWidth: .infinity)
              }.glassButton().accessibilityIdentifier("feedbackNo")
            }.disabled(sending)
          }
        }
        if sending { ProgressView() }
      }
      .card()
      .sheet(isPresented: $correcting) {
        CorrectionSheet(current: scan.result.class_name) { choice, reason in
          submit(correct: false, corrected: choice, reason: reason, image: true)
        }
        .presentationDetents([.medium, .large])
      }
    }
  }

  private func submit(correct: Bool, corrected: String?, reason: String?, image: Bool) {
    guard let receipt = scan.result.feedback_receipt, !sending else { return }
    sending = true
    Task {
      defer { sending = false }
      do {
        if image, let jpeg = try? Data(contentsOf: s.photo(scan)) {
          do {
            let reply: FeedbackReply = try await API.fetch(
              ScanRequests.feedbackImage(
                receipt: receipt, correct: correct, correctedClass: corrected, reason: reason,
                image: jpeg))
            note = reply.stored_image == true ? FeedbackFlow.thanksPhoto : FeedbackFlow.thanks
          } catch where FeedbackFlow.photoRefused(error) {
            // The photo was not accepted, the answer still counts: send the label alone.
            _ = try await API.send(
              ScanRequests.feedback(
                receipt: receipt, correct: correct, correctedClass: corrected, reason: reason))
            note = FeedbackFlow.thanks
          }
        } else {
          _ = try await API.send(
            ScanRequests.feedback(
              receipt: receipt, correct: correct, correctedClass: corrected, reason: reason))
          note = FeedbackFlow.thanks
        }
        finish()
      } catch {
        switch FeedbackFlow.outcome(error) {
        case .finished:
          note = FeedbackFlow.expired
          finish()
        case .unavailable, .retry:
          s.message = session.problem(error, .other).detail(s)
        }
      }
    }
  }

  private func finish() {
    sent = true
    UserDefaults.standard.set(true, forKey: FeedbackFlow.storageKey + scan.id.uuidString)
  }
}

/// The correction after a "no": the right label, an optional reason and the disclosure.
struct CorrectionSheet: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  let current: String?
  let send: (String, String?) -> Void
  @State private var choice: String?
  @State private var reason: String?

  var body: some View {
    NavigationStack {
      List {
        Section(FeedbackFlow.correctionTitle(s)) {
          ForEach(FeedbackFlow.choices(excluding: current), id: \.self) { key in
            Button {
              choice = key
            } label: {
              HStack {
                Text(ResultCopy.className(key, s.russian))
                Spacer()
                if choice == key { Image(systemName: "checkmark").foregroundStyle(leaf) }
              }
            }.accessibilityIdentifier("correct." + key)
          }
        }
        Section(s.t("Why was it wrong?", "Почему неверно?")) {
          ForEach(FeedbackFlow.reasons, id: \.key) { item in
            Button {
              reason = reason == item.key ? nil : item.key
            } label: {
              HStack {
                Text(item.text(s))
                Spacer()
                if reason == item.key { Image(systemName: "checkmark").foregroundStyle(leaf) }
              }
            }
          }
        }
        Section {
          Text(FeedbackFlow.correctionDisclosure(s))
        }
      }
      .navigationTitle(FeedbackFlow.title(s)).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(ResultCopy.cancel(s)) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(FeedbackFlow.send(s)) {
            if let choice {
              send(choice, reason)
              dismiss()
            }
          }.disabled(choice == nil)
        }
      }
    }
  }
}

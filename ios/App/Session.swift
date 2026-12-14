import SwiftUI

/// Why a guest is asked to sign in. It picks the headline of the quick sign-in sheet.
enum SignInReason: String, Identifiable {
  case general, post, answer, like, follow, share, doctor, plans
  var id: String { rawValue }
}

/// The account session of this install. One instance lives in `PlantApp` and reaches every
/// screen as an environment object.
///
/// What other screens may rely on:
///  - `member` is nil for a guest and holds the community identity of a signed-in member;
///  - `await requireAccount(reason)` is the gate in front of a member-only action. It
///    returns true at once for a member. For a guest it opens the quick sign-in sheet in
///    place and returns whether the guest signed in. Never show a toast or push the account
///    screen instead;
///  - `tier` is the member's plan (a guest is `.free`). Screens only hide or show with it:
///    the server decides what a plan may do;
///  - a sheet or full-screen cover that offers member-only actions applies `.signInGate()`
///    to its root, so the quick sign-in sheet can open above it;
///  - requests built with `API.request` and sent with `API.send` / `API.fetch` carry the
///    member's token on their own, so screens never handle tokens.
@MainActor
final class Session: ObservableObject {
  struct Member: Equatable {
    let actorID: String
    var nickname: String
  }

  /// Plans in rising order, as the account service names them.
  enum Tier: String, Comparable {
    case free, plus, pro
    static func < (a: Tier, b: Tier) -> Bool { a.rank < b.rank }
    private var rank: Int { self == .free ? 0 : self == .plus ? 1 : 2 }
  }

  @Published private(set) var member: Member?
  @Published private(set) var tier = Tier.free
  /// Non-nil while the quick sign-in sheet is on screen.
  @Published var prompt: SignInReason?
  var signedIn: Bool { member != nil }
  /// The `signInGate()` hosts on screen, outermost first. The last one presents the sheet.
  @Published var gates = [UUID]()
  private var waiting = [CheckedContinuation<Bool, Never>]()

  init() {
    API.token = { [weak self] fresh in await self?.accessToken(fresh: fresh) }
  }

  func requireAccount(_ reason: SignInReason = .general) async -> Bool {
    if signedIn { return true }
    prompt = reason
    return await withCheckedContinuation { waiting.append($0) }
  }

  /// The sheet calls this when it closes, whatever the outcome.
  func promptClosed() {
    prompt = nil
    let done = signedIn
    waiting.forEach { $0.resume(returning: done) }
    waiting = []
  }

  /// The access token for the app API, renewed first when `fresh` is set. Nil for a guest.
  func accessToken(fresh: Bool) async -> String? { nil }
}

/// Hosts the quick sign-in sheet. The app root has one; every sheet whose content can ask
/// for an account adds its own, because a covered screen cannot present.
struct SignInGate: ViewModifier {
  @EnvironmentObject var session: Session
  @State private var id = UUID()
  func body(content: Content) -> some View {
    content
      .onAppear { session.gates.append(id) }
      .onDisappear { session.gates.removeAll { $0 == id } }
      .sheet(
        item: Binding(
          get: { session.gates.last == id ? session.prompt : nil },
          set: { if $0 == nil { session.prompt = nil } }),
        onDismiss: { session.promptClosed() }
      ) { reason in
        QuickSignIn(reason: reason)
      }
  }
}

extension View {
  func signInGate() -> some View { modifier(SignInGate()) }
}

/// The sheet a guest sees in place when an action needs an account.
struct QuickSignIn: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let reason: SignInReason
  var body: some View {
    StateNote(
      icon: "person.crop.circle.badge.plus",
      text: s.t("Sign in to continue.", "Войдите, чтобы продолжить."))
  }
}

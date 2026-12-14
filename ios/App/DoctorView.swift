import SwiftUI

/// The AI plant doctor: a chat sheet over POST /api/chat with the diagnosis as context. The
/// server keeps the history by session id, the app sends one question per turn.
struct DoctorView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @Environment(\.dismiss) private var dismiss
  let scan: Scan
  @State private var chat: DoctorChat
  @State private var epoch = 0
  @State private var draft = ""
  @State private var sending = false
  @State private var tick = 0
  @FocusState private var typing: Bool

  init(scan: Scan) {
    self.scan = scan
    _chat = State(initialValue: DoctorChat(scan: scan.id))
  }

  var body: some View {
    NavigationStack {
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            Text(DoctorChat.disclosure(s)).font(.caption)
              .card(soft)
            if chat.messages.isEmpty { empty }
            ForEach(chat.messages) { message in
              bubble(message).id(message.id)
            }
            if sending {
              HStack(spacing: 8) {
                ProgressView()
                Text(s.t("The doctor is typing…", "Врач отвечает…"))
              }.id("typing")
            }
          }.padding(Metrics.gap)
        }
        .onChange(of: chat.messages.count) {
          if let last = chat.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
        }
        .scrollDismissesKeyboard(.interactively)
      }
      .navigationTitle(ResultCopy.askDoctor(s)).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(ResultCopy.done(s)) { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
          Button(s.t("New chat", "Новый чат"), systemImage: "square.and.pencil") {
            epoch += 1
            chat.restart(scan: scan.id, epoch: epoch)
          }.disabled(chat.messages.isEmpty || sending)
        }
      }
      .bottomBar { inputBar }
      .task {
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(DoctorChat.hintSeconds))
          tick += 1
        }
      }
    }
  }

  private var empty: some View {
    VStack(spacing: 10) {
      Image(systemName: "stethoscope").font(.system(size: 40)).foregroundStyle(leaf)
      Text(DoctorChat.hint(at: tick)(s)).font(.headline).multilineTextAlignment(.center)
        .id(tick)
        .transition(.opacity)
    }.frame(maxWidth: .infinity).padding(.vertical, 32).animation(.default, value: tick)
  }

  @ViewBuilder private func bubble(_ message: DoctorChat.Message) -> some View {
    switch message.role {
    case .user:
      Text(message.text).padding(12)
        .background(leaf.opacity(0.18), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityLabel(s.t("You: ", "Вы: ") + message.text)
    case .doctor:
      MarkupView(raw: message.text).padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(soft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    case .notice:
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Image(systemName: "info.circle.fill").foregroundStyle(.orange)
        Text(message.text)
      }.card(Color.orange.opacity(0.12))
    }
  }

  private var inputBar: some View {
    ActionBar {
      TextField(
        DoctorChat.hint(at: tick)(s), text: $draft, axis: .vertical
      )
      .lineLimit(1...4).focused($typing).submitLabel(.send)
      .padding(.horizontal, 14).padding(.vertical, 10).glass(corner: 22, interactive: true)
      .accessibilityIdentifier("doctorInput")
      Button {
        send()
      } label: {
        Image(systemName: "arrow.up").font(.headline).frame(width: 32, height: 32)
      }
      .glassButton(prominent: true).disabled(DoctorChat.prepared(draft) == nil || sending)
      .accessibilityLabel(s.t("Send", "Отправить"))
    }
  }

  private func send() {
    guard let text = DoctorChat.prepared(draft), !sending else { return }
    guard !s.demo else { return }
    draft = ""
    chat.ask(text)
    sending = true
    let context = DoctorChat.context(scan.result, russian: s.russian)
    let sessionID = chat.session
    Task {
      defer { sending = false }
      do {
        let reply: DoctorReply = try await API.fetch(
          ScanRequests.chat(
            session: sessionID, message: text, locale: s.locale, diagnosis: context))
        chat.receive(reply, russian: s.russian)
      } catch {
        let problem = session.problem(error, .chat)
        chat.fail(problem.title(s) + ". " + problem.detail(s))
        if problem.refusal?.offer == .signIn { _ = await session.requireAccount(.plans) }
      }
    }
  }
}

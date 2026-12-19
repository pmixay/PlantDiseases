import SwiftUI

// Moderation decisions about the member's own content or account (Android's
// `ModerationNoticesActivity`, `activity_moderation_notices`), each with its reason and an
// Appeal button that works once per decision. A different moderator reviews the appeal.

struct ModerationNoticesView: View {
  @EnvironmentObject var s: Store
  @State private var notices: ModNotices?
  @State private var failure: String?
  @State private var appealing: ModNotice?
  @State private var route: ForumRoute?
  @State private var note: String?

  var body: some View {
    VStack(spacing: 0) {
      if let sanction = notices?.active_sanction { sanctionStrip(sanction) }
      ZStack {
        ScrollView {
          LazyVStack(spacing: Space.sm) {
            ForEach(notices?.items ?? []) { notice in card(notice) }
          }
          .padding(.horizontal, Space.lg).padding(.top, Space.sm).padding(.bottom, Space.lg)
        }
        if let message = emptyText {
          Text(message).appFont(.body).foregroundStyle(ink)
            .multilineTextAlignment(.center)
            .padding(Space.xl)
        }
      }
      .frame(maxHeight: .infinity)
    }
    .pageTitle(s.r("forum_moderation_notices"))
    .navigationDestination(item: $route) { ForumRouteView(route: $0) }
    .task { await load() }
    .refreshable { await load() }
    .sheet(item: $appealing) { notice in
      ModerationAppealSheet(notice: notice) { outcome in
        appealing = nil
        if let outcome { note = outcome }
        Task { await load() }
      }
    }
    .snackbar($note)
  }

  private var emptyText: String? {
    if let failure { return failure }
    if notices?.items.isEmpty == true { return s.r("mod_notices_empty") }
    return nil
  }

  /// `tv_sanction`: the active mute or ban on `disease_red_bg` with `ic_ban`.
  private func sanctionStrip(_ sanction: ActiveSanction) -> some View {
    HStack(alignment: .top, spacing: Space.sm) {
      Icon("ic_ban", size: 20).foregroundStyle(tone("disease_red"))
      Text(sanctionText(sanction)).appFont(.body).foregroundStyle(ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(Space.md)
    .background(tone("disease_red_bg"))
    .accessibilityElement(children: .combine)
  }

  private func sanctionText(_ sanction: ActiveSanction) -> String {
    let until = s.moment(sanction.until)
    if sanction.kind == "ban" {
      guard let until else { return s.r("mod_notice_banned") }
      return s.r("mod_notice_banned_until", until)
    }
    return s.r("mod_notice_muted_until", until ?? "")
  }

  private func card(_ notice: ModNotice) -> some View {
    let title = (notice.post_title ?? "").trimmingCharacters(in: .whitespaces)
    let canOpen = notice.post_id != nil && notice.action != "remove"
    return ModerationCard(
      severity: tone("warning_amber"),
      heading: ModerationText.noticeHeading(notice, s),
      excerpt: title.isEmpty ? nil : title,
      meta: meta(notice),
      primary: notice.can_appeal == true ? s.r("mod_appeal") : nil,
      runPrimary: { appealing = notice },
      open: canOpen ? { if let post = notice.post_id { route = .post(post) } } : nil)
  }

  private func meta(_ notice: ModNotice) -> String {
    var parts = [s.ago(notice.created_at)]
    if notice.automatic == true { parts.append(s.r("mod_notice_automatic")) }
    if let state = notice.appeal_state {
      switch state {
      case "overturned": parts.append(s.r("mod_appeal_state_overturned"))
      case "upheld": parts.append(s.r("mod_appeal_state_upheld"))
      default: parts.append(s.r("mod_appeal_state_pending"))
      }
    }
    return parts.filter { !$0.isEmpty }.joined(separator: ", ")
  }

  private func load() async {
    guard !s.demo else {
      notices = ModNotices(items: [])
      return
    }
    do {
      notices = try await API.fetch(CommunityAPI.notices())
      failure = nil
    } catch {
      if !CommunityFeedModel.cancelled(error) { failure = s.moderationErrorText(error) }
    }
  }
}

/// Android's appeal dialog (title, the explanation, an optional message of up to 500
/// characters) as a form sheet. `done` gets the message to show: "Appeal sent." or the
/// refusal; nil when cancelled.
struct ModerationAppealSheet: View {
  @EnvironmentObject var s: Store
  let notice: ModNotice
  let done: (String?) -> Void
  @State private var text = ""
  @State private var sending = false

  var body: some View {
    FormSheet(
      s.r("mod_appeal"), message: s.r("mod_appeal_message"), confirm: s.r("mod_appeal_send"),
      confirmEnabled: !sending,
      cancel: { done(nil) },
      done: { Task { await send() } }
    ) {
      OutlinedField(
        label: s.r("mod_appeal_hint"), text: $text, limit: ForumLimits.appeal, multiline: true,
        identifier: "appealText")
    }
  }

  private func send() async {
    guard !sending else { return }
    sending = true
    defer { sending = false }
    do {
      let _: ModAppealReply = try await API.fetch(
        try CommunityAPI.appeal(
          notice.action_id, text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
      done(s.r("mod_appeal_sent"))
    } catch {
      done(s.moderationErrorText(error))
    }
  }
}

/// One row of a moderation list (`item_mod_queue`): an `App.GlassCard` with a 4 wide
/// severity bar, the heading (13 medium), an excerpt, the meta line and up to three
/// buttons: the tonal main action, a text button and "Open".
struct ModerationCard: View {
  @EnvironmentObject var s: Store
  let severity: Color
  let heading: String
  var excerpt: String? = nil
  var meta: String = ""
  var primary: String? = nil
  var runPrimary: () -> Void = {}
  var secondary: String? = nil
  var runSecondary: () -> Void = {}
  var open: (() -> Void)? = nil

  var body: some View {
    HStack(alignment: .top, spacing: Space.md) {
      Rectangle().fill(severity).frame(width: 4).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(heading).appFont(size: TextSize.bodySmall, weight: .medium).foregroundStyle(ink)
        if let excerpt, !excerpt.isEmpty {
          Text(excerpt).appFont(.bodySmall).foregroundStyle(ink).lineLimit(4)
        }
        if !meta.isEmpty {
          Text(meta).appFont(.caption).foregroundStyle(ink).lineLimit(1)
        }
        buttons.padding(.top, Space.xs)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .fixedSize(horizontal: false, vertical: true)
    .surfaceCard()
  }

  @ViewBuilder private var buttons: some View {
    if primary != nil || secondary != nil || open != nil {
      HStack(spacing: Space.xs) {
        if let primary {
          Button(primary, action: runPrimary).appButton(.tonal)
        }
        if let secondary {
          Button(secondary, action: runSecondary).appButton(.text)
        }
        if let open {
          Button(s.r("mod_open"), action: open).appButton(.text)
        }
      }
    }
  }
}

/// Wording shared by the notices and the staff queue (`ForumUi.modNoticeHeading`,
/// the reason and action labels of `ModerationActivity`).
enum ModerationText {
  /// "Post removed: Spam": what a moderator did and why.
  @MainActor
  static func noticeHeading(_ notice: ModNotice, _ s: Store) -> String {
    s.r("mod_notice_heading", noticeAction(notice, s), modReason(notice.reason_code, s) ?? s.r("mod_reason_reports"))
  }

  @MainActor
  static func noticeAction(_ notice: ModNotice, _ s: Store) -> String {
    switch notice.action {
    case "remove":
      return notice.target_type == "answer"
        ? s.r("mod_notice_answer_removed") : s.r("mod_notice_post_removed")
    case "hide_auto": return s.r("mod_notice_hidden")
    case "warn": return s.r("mod_notice_warned")
    case "mute": return s.r("mod_notice_muted")
    case "ban": return s.r("mod_notice_ban")
    case "lock": return s.r("mod_notice_locked")
    case "move": return s.r("mod_notice_moved")
    default: return s.r("mod_action_other")
    }
  }

  /// A moderator reason code, or nil for a code the app does not know.
  @MainActor
  static func modReason(_ code: String?, _ s: Store) -> String? {
    switch code {
    case "spam": return s.r("mod_reason_spam")
    case "harassment": return s.r("mod_reason_harassment")
    case "dangerous_advice": return s.r("mod_reason_dangerous_advice")
    case "off_topic": return s.r("mod_reason_off_topic")
    case "inappropriate_image": return s.r("mod_reason_inappropriate_image")
    case "privacy": return s.r("mod_reason_privacy")
    case "duplicate": return s.r("mod_reason_duplicate")
    case "other_rules": return s.r("mod_reason_other")
    default: return nil
    }
  }

  /// A member's report reason first, then a moderator reason, else the raw code.
  @MainActor
  static func reason(_ code: String, _ s: Store) -> String {
    switch code {
    case "spam_or_misleading": return s.r("forum_report_spam")
    case "hate_or_harassment": return s.r("forum_report_harassment")
    case "violence_or_threats": return s.r("forum_report_violence")
    case "sexual_content": return s.r("forum_report_sexual")
    case "illegal_or_dangerous": return s.r("forum_report_dangerous")
    case "privacy_or_impersonation": return s.r("forum_report_privacy")
    case "other_rules_violation": return s.r("forum_report_other")
    default: return modReason(code, s) ?? code
    }
  }

  @MainActor
  static func action(_ action: String?, _ s: Store) -> String {
    switch action {
    case "remove": return s.r("mod_action_remove")
    case "hide_auto": return s.r("mod_action_hide_auto")
    case "warn": return s.r("mod_action_warn")
    case "mute": return s.r("mod_action_mute")
    case "ban": return s.r("mod_action_ban")
    case "lock": return s.r("mod_action_lock")
    case "move": return s.r("mod_action_move")
    default: return s.r("mod_action_other")
    }
  }
}

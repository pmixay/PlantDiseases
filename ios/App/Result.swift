import SwiftUI

struct ResultView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @Environment(\.dismiss) private var dismiss
  let scan: Scan
  @State private var plan: ScanCarePlan?
  @State private var planFailed = false
  @State private var planLoading = false
  @State private var problem: ScanProblem?
  @State private var retry: (() -> Void)?
  @State private var photoOpen = false
  @State private var askDelete = false
  @State private var doctor = false

  init(scan: Scan) { self.scan = scan }

  private var d: Diagnosis { scan.result }
  private var state: ResultState { ResultState(d) }

  var body: some View {
    let state = self.state
    ScrollView {
      VStack(alignment: .leading, spacing: Metrics.gap) {
        photo
        verdict(state)
        if let notice = state.notice { noticeCard(notice) }
        recheck(state)
        if let problem { ScanProblemCard(problem: problem, retry: retry) }
        if state.showsSpecies, let name = ResultState.speciesName(d) {
          SpeciesInfoCard(name: name)
        }
        if state.rejected {
          rejection(state)
        } else {
          details(state)
        }
        if state.showsSymptomChecker, let content = AndroidContent.bundled { symptomCTA(content) }
        FeedbackCard(scan: scan, kind: state.feedback)
        if let key = state.guideKey { guideLink(key) }
      }.padding(.horizontal, Metrics.gap).padding(.top, 8).padding(.bottom, 24)
    }
    .navigationTitle(ResultCopy.diagnosis(s)).navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button(ResultCopy.done(s)) { dismiss() }.accessibilityIdentifier("done")
      }
      ToolbarItem(placement: .topBarLeading) {
        Menu {
          Button(ResultCopy.deleteScan(s), systemImage: "trash", role: .destructive) {
            askDelete = true
          }
        } label: {
          Image(systemName: "ellipsis.circle")
        }.accessibilityLabel(s.t("More", "Ещё"))
      }
    }
    .bottomBar { actions(state) }
    .confirmationDialog(
      ResultCopy.deleteScan(s), isPresented: $askDelete, titleVisibility: .visible
    ) {
      Button(ResultCopy.delete(s), role: .destructive) { s.deleteScan(scan) }
      Button(ResultCopy.cancel(s), role: .cancel) {}
    } message: {
      Text(ResultCopy.deleteScanConfirm(s))
    }
    .fullScreenCover(isPresented: $photoOpen) {
      if let image = s.image(scan) { PhotoViewer(image: image) }
    }
    .sheet(isPresented: $doctor) {
      DoctorView(scan: scan).signInGate()
    }
    .task(id: scan.id) {
      if d.offersFrontier { await s.refresh() }
      await loadPlan()
    }
  }

  // MARK: photo and verdict

  @ViewBuilder private var photo: some View {
    if let image = s.image(scan) {
      Button {
        photoOpen = true
      } label: {
        Image(uiImage: image).resizable().aspectRatio(image.size, contentMode: .fit)
          .overlay { leafBoxes(image) }
          .frame(maxHeight: 320).frame(maxWidth: .infinity)
          .clipShape(RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous))
      }.buttonStyle(.plain).accessibilityLabel(ResultCopy.photoOpen(s))
    }
  }

  /// The leaf boxes of Stage 1, drawn on a disease photo.
  @ViewBuilder private func leafBoxes(_ image: UIImage) -> some View {
    if state.status == .disease, d.detection?.is_diseased != false,
      let width = d.detection?.image_width, let height = d.detection?.image_height,
      width > 0, height > 0, let regions = d.detection?.regions, !regions.isEmpty
    {
      GeometryReader { g in
        ForEach(regions.indices, id: \.self) { i in
          let r = regions[i]
          RoundedRectangle(cornerRadius: 6)
            .stroke(danger, lineWidth: 2)
            .frame(
              width: g.size.width * CGFloat(r.width) / CGFloat(width),
              height: g.size.height * CGFloat(r.height) / CGFloat(height)
            )
            .position(
              x: g.size.width * (CGFloat(r.x) + CGFloat(r.width) / 2) / CGFloat(width),
              y: g.size.height * (CGFloat(r.y) + CGFloat(r.height) / 2) / CGFloat(height))
        }
      }.accessibilityHidden(true)
    }
  }

  private func verdict(_ state: ResultState) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      if state.status == .disease {
        Text(ResultCopy.status(state)(s).uppercased()).font(.caption.bold())
      }
      Label {
        Text(d.title(s.russian))
      } icon: {
        Image(systemName: icon(state)).foregroundStyle(tint(state))
      }.font(.title2.bold()).accessibilityIdentifier("verdict")
      if state.showsConfidence, d.confidence != nil {
        HStack {
          Text(ResultCopy.confidence(s)).font(.body.bold())
          Spacer()
          Text("\(d.percent)%").font(.body.bold())
        }
        ProgressView(value: Double(max(0, min(1, d.confidence ?? 0)))).tint(tint(state))
      }
      if let advisory = state.advisory {
        Chip(text: ResultCopy.advisory(advisory)(s), icon: "exclamationmark.circle", tint: danger)
        if advisory == .veryLow { Text(ResultCopy.advisoryRetake(s)) }
      }
      Text(scan.date, style: .relative).font(.caption)
    }.card(cardTint(state))
  }

  private func icon(_ state: ResultState) -> String {
    switch state.status {
    case .healthy: return "checkmark.seal.fill"
    case .disease: return "exclamationmark.triangle.fill"
    case .notAPlant: return "nosign"
    case .inconclusive: return "questionmark.circle.fill"
    }
  }
  private func tint(_ state: ResultState) -> Color {
    switch state.tone {
    case .good: return leaf
    case .bad: return danger
    case .neutral: return .blue
    }
  }
  private func cardTint(_ state: ResultState) -> Color {
    state.tone == .bad ? danger.opacity(0.10) : tint(state).opacity(0.10)
  }

  private func noticeCard(_ notice: ResultState.Notice) -> some View {
    var label = ""
    if case .suspected(let key) = notice { label = ResultCopy.className(key, s.russian) }
    let text = ResultCopy.notice(notice, label: label)
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Image(systemName: "info.circle.fill").foregroundStyle(.orange)
        Text(text.title(s)).font(.headline)
      }
      Text(text.body(s))
    }.card(Color.orange.opacity(0.12))
  }

  // MARK: rechecks

  @ViewBuilder private func recheck(_ state: ResultState) -> some View {
    if state.offersImprove || state.offersFrontier {
      VStack(alignment: .leading, spacing: 8) {
        if state.offersImprove {
          Button {
            recheck(family: "gamma")
          } label: {
            Label(ResultCopy.improve(s), systemImage: "arrow.triangle.2.circlepath")
              .frame(maxWidth: .infinity)
          }.glassButton().disabled(s.busy).accessibilityIdentifier("improve")
        } else {
          Button {
            recheck(family: "frontier")
          } label: {
            Label(ResultCopy.frontier(s), systemImage: "sparkles").frame(maxWidth: .infinity)
          }.glassButton().disabled(!s.frontier || s.busy).accessibilityIdentifier("frontier")
          if !s.frontier { Text(ResultCopy.frontierUnavailable(s)) }
        }
        if s.busy {
          HStack(spacing: 8) {
            ProgressView()
            Text(ResultCopy.rechecking(s))
          }
        }
      }
    }
  }

  private func recheck(family: String) {
    guard let data = try? Data(contentsOf: s.photo(scan)) else { return }
    problem = nil
    retry = { recheck(family: family) }
    Task {
      do {
        try await s.runScan(data, family: family, allowFallback: false, replacing: scan)
      } catch {
        problem = session.problem(error, family == "frontier" ? .frontier : .analysis)
      }
    }
  }

  // MARK: sections

  private func rejection(_ state: ResultState) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(ResultCopy.rejection(state).indices, id: \.self) { i in
        Text(ResultCopy.rejection(state)[i](s))
      }
      Text(ResultCopy.rejectionHint(s)).font(.body.bold())
    }.card()
  }

  @ViewBuilder private func details(_ state: ResultState) -> some View {
    if let text = s.russian ? d.description_ru : d.description, !text.isEmpty {
      ResultSection(title: ResultCopy.about(s), icon: "doc.text") { Text(text) }
    }
    careCard(state)
    if state.alternatives.count > 1 { alternatives(state) }
    if state.showsDoctor { doctorButton }
    // The server shares only a scan it analysed itself: an offline result has no scan id.
    if d.scan_id != nil, !d.offline, !s.demo { ShareScanButton(scan: scan) }
  }

  private func careCard(_ state: ResultState) -> some View {
    ResultSection(title: ResultCopy.careTitle(s), icon: "heart") {
      if d.offline, let card = AndroidContent.bundled?.cards[d.class_name ?? ""] {
        Text(s.t("Basic offline plan", "Базовый офлайн-план")).font(.caption.bold())
        OfflineCare(card: card)
      } else {
        if let summary = plan?.summary { Text(summary) }
        if let facts = plan?.facts(s.russian), !facts.isEmpty { factPills(facts) }
        if let action = plan?.key_action, plan?.summary == nil { Text(action).bold() }
        if d.class_name == "healthy", plan == nil,
          let card = AndroidContent.bundled?.cards["healthy"]
        {
          Text(s.russian ? card.actionRu : card.actionEn)
        }
        let treatment = nonEmpty(plan?.treatment) ?? (s.russian ? d.treatment_ru : d.treatment) ?? []
        Advice(treatment: treatment, prevention: (s.russian ? d.prevention_ru : d.prevention) ?? [])
        if let sanitation = nonEmpty(plan?.sanitation) {
          Text(s.t("Hygiene", "Гигиена")).font(.headline)
          BulletList(items: sanitation)
        }
        if let flags = nonEmpty(plan?.red_flags) {
          Text(s.t("See a specialist if", "Обратитесь к специалисту, если")).font(.headline)
          BulletList(items: flags)
        }
        if planLoading { ProgressView() }
        if planFailed {
          Text(s.t("The care schedule could not be loaded.", "Не удалось загрузить расписание ухода."))
          Button(s.t("Try again", "Повторить")) { Task { await loadPlan() } }.glassButton()
        }
      }
      toxicity
    }
  }

  private func nonEmpty(_ list: [String]?) -> [String]? {
    guard let list, !list.isEmpty else { return nil }
    return list
  }

  private func factPills(_ facts: [(icon: String, text: String)]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(facts.indices, id: \.self) { i in
        Chip(text: facts[i].text, icon: facts[i].icon)
      }
    }
  }

  @ViewBuilder private var toxicity: some View {
    if d.toxic_to_pets == true {
      let who = ResultCopy.animals(d.toxic_species_list ?? [], s.russian)
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          Image(systemName: "pawprint.fill").foregroundStyle(danger)
          Text(ResultCopy.toxicTitle(s)).font(.headline)
        }
        Text(ResultCopy.toxicBody.filling(who.isEmpty ? s.t("pets", "питомцев") : who)(s))
      }.card(danger.opacity(0.10))
    } else if d.toxic_to_pets == false, ResultState.speciesName(d) != nil {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          Image(systemName: "pawprint.fill").foregroundStyle(leaf)
          Text(ResultCopy.safeTitle(s)).font(.headline)
        }
        Text(ResultCopy.safeBody(s))
      }.card()
    }
  }

  private func alternatives(_ state: ResultState) -> some View {
    ResultSection(title: ResultCopy.otherCandidates(s), icon: "list.number") {
      ForEach(state.alternatives.dropFirst(), id: \.key) { row in
        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text(ResultCopy.className(row.key, s.russian))
            Spacer()
            Text("\(row.percent)%").font(.body.bold())
          }
          ProgressView(value: Double(row.probability)).tint(leaf)
        }
      }
      if !state.undecided.isEmpty {
        Text(ResultCopy.undecided(s)).font(.body.bold())
        FlowChips(items: state.undecided.map { ResultCopy.className($0, s.russian) })
      }
    }
  }

  private var doctorButton: some View {
    Button {
      doctor = true
    } label: {
      Label(ResultCopy.askDoctor(s), systemImage: "stethoscope").frame(maxWidth: .infinity)
    }.glassButton().accessibilityIdentifier("askDoctor")
  }

  private func symptomCTA(_ content: AndroidContent) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(ResultCopy.symptomCheckerHint(s))
      NavigationLink {
        Symptoms(content: content)
      } label: {
        Label(ResultCopy.symptomChecker(s), systemImage: "list.clipboard")
          .frame(maxWidth: .infinity)
      }.glassButton()
    }.card()
  }

  private func guideLink(_ key: String) -> some View {
    NavigationLink {
      GuideTopicView(topic: GuideTopic(id: key))
    } label: {
      Label(ResultCopy.guide(s), systemImage: "book").frame(maxWidth: .infinity)
    }.glassButton()
  }

  // MARK: bottom bar

  private func actions(_ state: ResultState) -> some View {
    ActionBar {
      if state.canAssign {
        NavigationLink {
          Assignment(scan: scan)
        } label: {
          Label(ResultCopy.addToGarden(s), systemImage: "leaf").lineLimit(1)
            .frame(maxWidth: .infinity)
        }.glassButton(prominent: true).accessibilityIdentifier("assign")
      }
      Button {
        dismiss()
        s.tab = 2
      } label: {
        // Beside "Add to garden" there is room for one label only: the camera stands alone.
        if state.canAssign {
          Image(systemName: "camera").frame(minWidth: 28, minHeight: 28)
        } else {
          Label(ResultCopy.newScan(s), systemImage: "camera").lineLimit(1)
            .frame(maxWidth: .infinity)
        }
      }
      .glassButton(prominent: !state.canAssign).accessibilityLabel(ResultCopy.newScan(s))
      .accessibilityIdentifier("newScan")
      if state.showsShare {
        ShareLink(item: s.photo(scan), message: Text(ShareText.make(d, russian: s.russian))) {
          Image(systemName: "square.and.arrow.up").frame(minWidth: 28, minHeight: 28)
        }.glassButton().accessibilityLabel(ResultCopy.share(s))
      }
    }.controlSize(.large)
  }

  // MARK: data

  private func loadPlan() async {
    guard state.showsCare, !d.offline, !s.demo, plan == nil, !planLoading,
      let key = d.class_name
    else { return }
    planLoading = true
    planFailed = false
    defer { planLoading = false }
    do {
      let reply: ScanCarePlan = try await API.fetch(
        ScanRequests.carePlan(
          disease: key, species: ResultState.speciesName(d), locale: s.locale))
      if reply.available == false { planFailed = true } else { plan = reply }
    } catch {
      planFailed = true
    }
  }
}

/// Short labels flowing over several lines.
struct FlowChips: View {
  let items: [String]
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(items, id: \.self) { Chip(text: $0, icon: "circle.dashed", tint: .blue) }
    }
  }
}

struct Assignment: View {
  @EnvironmentObject var s: Store
  let scan: Scan
  var body: some View {
    List {
      NavigationLink {
        PlantEditor(plant: Plant(name: ""), scanID: scan.id)
      } label: {
        Label(s.t("New plant", "Новое растение"), systemImage: "plus")
      }.accessibilityIdentifier("newPlant")
      ForEach(s.garden.plants) { plant in
        Button(plant.name) {
          if s.update({ g in
            if let i = g.scans.firstIndex(where: { $0.id == scan.id }) {
              g.scans[i].plantID = plant.id
            }
          }) {
            s.selected = nil
            s.tab = 3
          }
        }
      }
    }.navigationTitle(s.t("My Garden", "Мой сад"))
  }
}

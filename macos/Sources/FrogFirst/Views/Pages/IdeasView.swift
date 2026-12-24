import SwiftUI
import SwiftData
import FrogCore

struct IdeasView: View {
    @Environment(AppStore.self) private var store
    @Environment(IdeasController.self) private var ideasCtl
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query(sort: \IdeaItem.createdAt, order: .reverse) private var ideas: [IdeaItem]
    @State private var tab = "new"
    @State private var focus = ""
    @State private var count = 5
    @State private var profile = ""
    @State private var showRaw = false
    @State private var converting: IdeaItem?

    var body: some View {
        @Bindable var store = store
        let shown = ideas.filter { $0.status == tab }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(page: .ideas)
                Card {
                    SectionTitle(text: l.t("ideas.profileTitle"))
                    TextEditor(text: $profile).frame(height: 80).font(.body)
                        .scrollContentBackground(.hidden).padding(4)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(alignment: .topLeading) {
                            if profile.isEmpty { Text(l.t("ideas.profilePh")).foregroundStyle(.tertiary).padding(8).allowsHitTesting(false) }
                        }
                    HStack {
                        Button(l.t("ideas.saveProfile")) { store.settings.ideaProfile = profile }
                            .disabled(profile == store.settings.ideaProfile)
                        Spacer()
                    }
                    Text(l.t("ideas.constraints")).font(.subheadline.bold())
                    Toggle(l.t("ideas.computerOnly"), isOn: $store.settings.ideaComputerOnly)
                    Toggle(l.t("ideas.anonymous"), isOn: $store.settings.ideaAnonymous)
                    if store.settings.ideaAnonymous { Text(l.t("ideas.legalNote")).font(.caption).foregroundStyle(.secondary) }
                    HStack {
                        Text(l.t("ideas.capital"))
                        TextField(l.t("ideas.capitalPh"), text: $store.settings.ideaCapital).textFieldStyle(.roundedBorder)
                    }
                    Divider()
                    TextField(l.t("ideas.focusPh"), text: $focus, axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder)
                    HStack {
                        Stepper("\(l.t("ideas.count")): \(count)", value: $count, in: 1...10).frame(width: 180)
                        Spacer()
                        if ideasCtl.running {
                            ProgressView().controlSize(.small)
                            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                                Text(l.t("ideas.generating", ["ai": ideasCtl.agent.displayName,
                                                              "s": Fmt.clock(Int(ctx.date.timeIntervalSince(ideasCtl.startedAt)))]))
                            }
                            Button(l.t("ideas.cancel")) { ideasCtl.cancel() }
                        } else {
                            AiButtons(label: { l.t("ideas.ask", ["ai": $0]) }) { id in
                                if profile != store.settings.ideaProfile { store.settings.ideaProfile = profile }
                                ideasCtl.generate(agent: id, focus: focus, count: count); tab = "new"
                            }
                        }
                    }
                    if !ideasCtl.error.isEmpty {
                        Text(l.t("ideas.failed")).bold().foregroundStyle(.red)
                        Text(ideasCtl.error).font(.callout.monospaced()).foregroundStyle(.red).textSelection(.enabled)
                        if !ideasCtl.hint.isEmpty { Text(ideasCtl.hint) }
                        DisclosureGroup(l.t("ideas.showRaw"), isExpanded: $showRaw) {
                            ScrollView { Text(ideasCtl.raw).font(.caption.monospaced()).textSelection(.enabled) }.frame(maxHeight: 160)
                        }
                    }
                    Text(l.t("ideas.note")).font(.caption).foregroundStyle(.secondary)
                }
                Picker("", selection: $tab) {
                    ForEach(["new", "saved", "converted", "dismissed"], id: \.self) { s in
                        Text(l.t("ideas.tabs.\(s)") + " (\(ideas.filter { $0.status == s }.count))").tag(s)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 560)
                if shown.isEmpty { EmptyHint(text: l.t("ideas.empty")) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(shown) { IdeaCard(idea: $0) { converting = $0 } }
                }
            }
            .padding(24)
        }
        .onAppear { profile = store.settings.ideaProfile }
        .confirmationDialog(converting.map { l.t("ideas.convertConfirm", ["title": $0.title, "n": $0.firstSteps.count]) } ?? "",
                            isPresented: Binding(get: { converting != nil }, set: { if !$0 { converting = nil } })) {
            Button(l.t("ideas.convert")) {
                if let i = converting { ideasCtl.convert(i); ui.page = .goals }
                converting = nil
            }
        }
    }
}

struct IdeaCard: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let idea: IdeaItem
    let onConvert: (IdeaItem) -> Void

    var body: some View {
        Card(accent: idea.status == "saved" ? Theme.orange.opacity(0.6) : nil) {
            HStack(alignment: .top) {
                Text(idea.title).font(.headline)
                Spacer()
                let ideaAgent = AgentId(rawValue: idea.agent)
                Chip(text: ideaAgent?.icon ?? "✨", color: ideaAgent?.tint ?? Theme.aiPurple)
                    .help(ideaAgent?.displayName ?? idea.agent)
            }
            HStack(spacing: 6) {
                Chip(text: l.t("ideas.potential.\(idea.potential)"), color: idea.potential == "high" ? Theme.frog : (idea.potential == "low" ? .gray : .blue))
                Chip(text: l.t("ideas.effort.\(idea.effort)"))
                if let h = idea.hoursPerWeek { Chip(text: l.t("ideas.hours", ["h": h])) }
            }
            if !idea.pitch.isEmpty { Text(idea.pitch) }
            info(l.t("ideas.fit"), idea.fit)
            info(l.t("ideas.revenue"), idea.revenueModel)
            if !idea.timeToFirstRevenue.isEmpty { Text(l.t("ideas.firstRevenue", ["t": idea.timeToFirstRevenue])).font(.callout) }
            if !idea.startupCost.isEmpty { Text(l.t("ideas.cost", ["c": idea.startupCost])).font(.callout) }
            info("🕶 " + l.t("ideas.anonymity"), idea.anonymity)
            if !idea.firstSteps.isEmpty {
                Text(l.t("ideas.steps")).font(.subheadline.bold())
                ForEach(Array(idea.firstSteps.enumerated()), id: \.offset) { i, s in Text("\(i + 1). \(s)").font(.callout) }
            }
            if !idea.risks.isEmpty {
                Text(l.t("ideas.risks")).font(.subheadline.bold())
                ForEach(idea.risks, id: \.self) { Text("• " + $0).font(.callout).foregroundStyle(.secondary) }
            }
            HStack {
                switch idea.status {
                case "new":
                    Button(l.t("ideas.save")) { set("saved") }
                    Button(l.t("ideas.convert")) { onConvert(idea) }.buttonStyle(.borderedProminent).tint(Theme.frog)
                    Button(l.t("ideas.dismiss")) { set("dismissed") }
                case "saved":
                    Button(l.t("ideas.convert")) { onConvert(idea) }.buttonStyle(.borderedProminent).tint(Theme.frog)
                    Button(l.t("ideas.unsave")) { set("new") }
                case "converted":
                    Button(l.t("ideas.openGoal")) { ui.page = .goals }
                default:
                    Button(l.t("ideas.restore")) { set("new") }
                    Button(l.t("ideas.delete"), role: .destructive) { store.context.delete(idea); store.save() }
                }
            }
            .controlSize(.small)
        }
    }

    private func set(_ status: String) { idea.status = status; store.save() }

    @ViewBuilder private func info(_ title: String, _ text: String) -> some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.bold()).foregroundStyle(.secondary)
                Text(text).font(.callout)
            }
        }
    }
}

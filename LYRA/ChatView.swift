import LYRAKit
import SwiftUI

/// Text conversation, laid out as in the design. Shares one temporary conversation with the voice screen.
struct ChatView: View {
    @Bindable var model: TalkModel
    @Environment(AppRouter.self) private var router
    @FocusState private var focused: Bool

    /// Smart suggestions: things LYRA answers well on this device. Career is one of several, not the first.
    static let suggestions: [(symbol: String, text: String)] = [
        ("calendar", "What's on my schedule today?"), ("checklist", "What should I focus on first?"),
        ("moon.stars", "Help me plan my evening"), ("briefcase", "Any new career updates?"),
    ]

    /// Follow-ups offered under the latest reply, by the card it carried.
    static func followUps(_ card: ResponseCard?) -> [String] {
        switch card {
        case .schedule: ["What should I focus on first?", "Am I free this afternoon?"]
        case .tasks: ["What's on my schedule today?", "Which tasks are overdue?"]
        case nil: []
        }
    }

    private var orbState: VoiceOrb.OrbState { model.state == .thinking ? .thinking : .idle }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            if let start = model.startedAt {
                                Text(Self.stamp(start)).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                            } else {
                                EmptyChat(orb: orbState) { s in Task { await model.send(s) } }
                            }
                            ForEach(model.messages) { MessageBubble(message: $0) }
                            if model.state == .thinking {
                                HStack(spacing: 10) {
                                    VoiceOrb(state: .thinking, level: 0, size: 30)
                                    Text("Thinking…").font(.callout).foregroundStyle(.secondary)
                                }
                                .accessibilityElement(children: .combine)
                            } else if let last = model.messages.last, last.role == .lyra, model.pendingConfirmation == nil {
                                let next = Self.followUps(last.card)
                                if !next.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(next, id: \.self) { f in
                                                Button { Task { await model.send(f) } } label: {
                                                    Text(f).font(.subheadline).padding(.horizontal, 14).padding(.vertical, 9)
                                                        .foregroundStyle(Theme.ink).surface(corner: 18)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                            }
                            if let action = model.pendingConfirmation {
                                ConfirmationCard(action: action, confirm: model.confirm, cancel: model.cancel)
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding()
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: model.messages.count) { _, _ in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom") } }
                    .onChange(of: model.pendingConfirmation?.prompt) { _, _ in withAnimation { proxy.scrollTo("bottom") } }
                }
                InputBar(text: $model.typed, focused: $focused, busy: model.state == .thinking || model.pendingConfirmation != nil,
                         suggestions: Self.suggestions.map(\.text),
                         suggest: { s in Task { await model.send(s) } },
                         mic: { router.openVoice(listen: true) },
                         send: { Task { await model.send() } })
            }
            .screenBackground()
            .lyraHeader()
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button { Task { await model.end() } } label: { Image(systemName: "square.and.pencil") }
                        .disabled(model.messages.isEmpty)
                        .accessibilityLabel("New chat (forgets this one)")
                }
                #if os(iOS)
                if LYRACallClient.shared.isPaired {
                    ToolbarItem(placement: .primaryAction) {
                        Button { LYRACallClient.shared.call() } label: { Image(systemName: "phone") }
                            .accessibilityLabel("Call LYRA on your Mac")
                    }
                }
                #endif
            }
        }
    }

    static func stamp(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? "Today, \(d.formatted(date: .omitted, time: .shortened))" : d.formatted(date: .abbreviated, time: .shortened)
    }
}

private struct EmptyChat: View {
    var orb: VoiceOrb.OrbState
    var send: (String) -> Void
    @Environment(AppSettings.self) private var settings
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VoiceOrb(state: orb, level: 0, size: 96).frame(maxWidth: .infinity).padding(.top, 28).padding(.bottom, 8)
            Text(settings.displayName.isEmpty ? "Hello." : "Hello, \(settings.displayName).")
                .font(.title.weight(.semibold)).foregroundStyle(Theme.ink)
            Text("How can I help you today?").font(.title3).foregroundStyle(.secondary)
            Text("Smart suggestions").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 14)
            VStack(spacing: 8) {
                ForEach(ChatView.suggestions, id: \.text) { s in
                    Button { send(s.text) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: s.symbol).foregroundStyle(Theme.accentSoft).frame(width: 22)
                            Text(s.text).font(.callout).foregroundStyle(Theme.ink)
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(14).surface(corner: 18).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Conversations stay on this device and are forgotten when you start a new chat or close LYRA.")
                .font(.caption).foregroundStyle(.secondary).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The live card under a reply: today's schedule as a timeline, or the prioritised tasks. Read-only.
private struct ResponseCardView: View {
    var card: ResponseCard
    @Environment(BriefingModel.self) private var briefing
    @Environment(AppRouter.self) private var router
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(card == .schedule ? "Your Schedule" : "Top Priorities", systemImage: card == .schedule ? "calendar" : "checklist")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer()
                if briefing.isSimulated { Badge(text: "Sample data", tint: Theme.amber) }
            }
            switch card {
            case .schedule:
                let items = TodayPlanCard.entries(briefing).prefix(4)
                if items.isEmpty { Text("Nothing else on your calendar today.").font(.callout).foregroundStyle(.secondary) }
                ForEach(Array(items)) { e in
                    HStack(spacing: 10) {
                        Text(e.time.formatted(date: .omitted, time: .shortened)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 62, alignment: .leading)
                        RoundedRectangle(cornerRadius: 2).fill(e.isFocus ? Theme.teal : Theme.accentSoft).frame(width: 3, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.title).font(.callout).lineLimit(1)
                            Text(e.detail).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            case .tasks:
                if briefing.ranked.isEmpty { Text("Nothing pending.").font(.callout).foregroundStyle(.secondary) }
                ForEach(Array(briefing.ranked.prefix(4).enumerated()), id: \.offset) { i, t in
                    HStack(spacing: 10) {
                        Text("\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(Theme.accentSoft).frame(width: 18)
                        Text(t.item.title).font(.callout).lineLimit(1)
                        Spacer()
                        if let due = t.item.due, due < Date() { Badge(text: "Overdue", tint: Theme.urgent) }
                    }
                }
            }
            Button(card == .schedule ? "Open schedule" : "Open reminders") { router.show(card == .schedule ? .schedule : .tasks) }
                .font(.caption.weight(.semibold)).tint(Theme.accent)
        }
        .padding(12)
        .surface(raised: true, corner: 16)
        .task { if briefing.loadedAt == nil { await briefing.load() } }
    }
}

struct MessageBubble: View {
    var message: TalkModel.Message
    @Environment(AppRouter.self) private var router
    @Environment(SentinelFeed.self) private var feed
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 56)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(message.text)
                    Text(message.time.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.userBubble, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        case .lyra:
            VStack(alignment: .leading, spacing: 10) {
                if message.kind == .action { Badge(text: "Checked action", tint: Theme.teal) }
                HStack(alignment: .top, spacing: 10) {
                    OrbMark(size: 22, glow: false)
                    Text(message.text).textSelection(.enabled)
                }
                if let card = message.card { ResponseCardView(card: card) }
                if let link = message.link {
                    // Opened only by this tap; the search runs in Safari, not in LYRA.
                    Button { openURL(link) } label: {
                        Label("Open in Safari", systemImage: "safari").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
                    .accessibilityHint("Opens \(link.host() ?? "the page") in Safari")
                }
                if !message.updates.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(message.updates.enumerated()), id: \.element.id) { i, item in
                            Button { feed.markSeen(item); feed.filter = .all; router.showCareer() } label: {
                                UpdateRow(item: item, isNew: false)
                            }
                            .buttonStyle(.plain)
                            if i < message.updates.count - 1 { Divider().padding(.leading, 66) }
                        }
                    }
                    .surface(raised: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface()
        case .notice:
            Label(message.text, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct ConfirmationCard: View {
    var action: PendingAction
    var confirm: () -> Void
    var cancel: () -> Void
    var body: some View {
        Card(title: action.kind == .clarification ? "Did you mean…" : "Confirm action", symbol: "hand.raised") {
            Text(action.prompt).font(.callout)
            Text("Nothing happens until you confirm. Searches open in Safari when you tap Open.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(action.kind == .clarification ? "No" : "Cancel", role: .cancel, action: cancel).buttonStyle(.bordered)
                Button(action.kind == .clarification ? "Yes" : "Confirm", action: confirm).buttonStyle(.borderedProminent)
            }
        }
    }
}

/// The design's message bar: “+” (suggestions), a rounded field with a microphone, and send.
struct InputBar: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var busy: Bool
    var suggestions: [String] = []
    var suggest: (String) -> Void = { _ in }
    var mic: (() -> Void)?
    var send: () -> Void

    private var empty: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        HStack(spacing: 10) {
            if !suggestions.isEmpty {
                Menu {
                    ForEach(suggestions, id: \.self) { s in Button(s) { suggest(s) } }
                } label: {
                    Image(systemName: "plus").font(.title3).frame(width: 44, height: 44).background(Theme.card, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityLabel("Suggestions")
            }
            HStack {
                TextField("Message LYRA…", text: $text, axis: .vertical)
                    .lineLimit(1...4)
                    .focused(focused)
                    .onSubmit(send)
                if empty, let mic {
                    Button(action: mic) { Image(systemName: "mic").font(.title3) }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel("Talk instead")
                } else {
                    Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        .buttonStyle(.plain)
                        .foregroundStyle(empty || busy ? Color.secondary : Theme.accent)
                        .disabled(empty || busy)
                        .accessibilityLabel("Send")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(Theme.card, in: Capsule())
        }
        .padding(.horizontal).padding(.vertical, 8)
    }
}

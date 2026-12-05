import LYRAKit
import SwiftUI

/// Text conversation, laid out as in the design. Shares one temporary conversation with the voice screen.
struct ChatView: View {
    @Bindable var model: TalkModel
    @Environment(AppRouter.self) private var router
    @FocusState private var focused: Bool

    static let suggestions = ["Do I have any new job updates?", "Check my schedule", "How can I focus better today?", "Open Safari"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            if let start = model.startedAt {
                                Text(Self.stamp(start)).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                            } else {
                                EmptyChat { s in Task { await model.send(s) } }
                            }
                            ForEach(model.messages) { MessageBubble(message: $0) }
                            if model.state == .thinking {
                                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Thinking…").font(.callout).foregroundStyle(.secondary) }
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
                         suggestions: Self.suggestions,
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
            }
        }
    }

    static func stamp(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? "Today, \(d.formatted(date: .omitted, time: .shortened))" : d.formatted(date: .abbreviated, time: .shortened)
    }
}

private struct EmptyChat: View {
    var send: (String) -> Void
    var body: some View {
        VStack(spacing: 14) {
            LYRASparkle(size: 36).padding(.top, 40)
            Text("How can I help?").font(.title3.weight(.semibold))
            Text("Conversations stay on this device and are forgotten when you start a new chat or close LYRA.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            VStack(spacing: 8) {
                ForEach(ChatView.suggestions, id: \.self) { s in
                    Button { send(s) } label: {
                        Text(s).font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(12).surface()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
    }
}

struct MessageBubble: View {
    var message: TalkModel.Message
    @Environment(AppRouter.self) private var router
    @Environment(SentinelFeed.self) private var feed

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
                if message.kind == .action { Badge(text: "Simulated action", tint: Theme.accentSoft) }
                Text(message.text).textSelection(.enabled)
                if !message.updates.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(message.updates.enumerated()), id: \.element.id) { i, item in
                            Button { feed.markSeen(item); feed.filter = .all; router.tab = .sentinel } label: {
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
            Text("Actions are simulated: nothing will really happen.").font(.caption).foregroundStyle(.secondary)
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

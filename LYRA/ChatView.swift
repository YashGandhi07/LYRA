import LYRAKit
import SwiftUI

/// Text conversation. Shares one temporary conversation with the voice screen.
struct ChatView: View {
    @Bindable var model: TalkModel
    @FocusState private var focused: Bool

    static let suggestions = ["Check my schedule", "How can I focus better today?", "Search for iOS internship tips", "Open Safari"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if model.messages.isEmpty { EmptyChat() }
                            ForEach(model.messages) { MessageBubble(message: $0) }
                            if model.state == .thinking {
                                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Thinking…").font(.callout).foregroundStyle(.secondary) }
                                    .id("thinking")
                            }
                            if let action = model.pendingConfirmation {
                                ConfirmationCard(action: action, confirm: model.confirm, cancel: model.cancel)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: model.messages.count) { _, _ in
                        if let last = model.messages.last { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                if model.messages.isEmpty || model.messages.last?.role == .lyra {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Self.suggestions, id: \.self) { s in
                                Button(s) { Task { await model.send(s) } }
                                    .font(.callout).padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Theme.card, in: Capsule())
                                    .overlay(Capsule().strokeBorder(Theme.cardBorder, lineWidth: 0.5))
                                    .buttonStyle(.plain)
                                    .disabled(model.state == .thinking)
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.bottom, 6)
                }
                InputBar(text: $model.typed, focused: $focused, busy: model.state == .thinking || model.pendingConfirmation != nil) {
                    Task { await model.send() }
                }
            }
            .screenBackground()
            .navigationTitle("Chat")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { TalkButton(compact: true) }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear", systemImage: "trash") { Task { await model.end() } }
                        .disabled(model.messages.isEmpty)
                        .help("End the conversation and forget it")
                }
            }
        }
    }
}

private struct EmptyChat: View {
    var body: some View {
        VStack(spacing: 10) {
            LYRAMark(size: 44)
            Text("Ask LYRA anything").font(.headline)
            Text("Conversations stay on this device and are forgotten when you clear them or close LYRA.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

struct MessageBubble: View {
    var message: TalkModel.Message
    var body: some View {
        switch message.role {
        case .user:
            HStack { Spacer(minLength: 48); Text(message.text).padding(12).foregroundStyle(.white)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
                .id(message.id)
        case .lyra:
            VStack(alignment: .leading, spacing: 6) {
                if message.kind == .action { Badge(text: "Simulated action", tint: Theme.violet) }
                Text(message.text).textSelection(.enabled)
            }
            .padding(12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.cardBorder, lineWidth: 0.5))
            .padding(.trailing, 32)
            .id(message.id)
        case .notice:
            Label(message.text, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary).id(message.id)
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

struct InputBar: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var busy: Bool
    var send: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            TextField("Message LYRA", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .focused(focused)
                .onSubmit(send)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
            }
            .buttonStyle(.plain)
            .foregroundStyle(text.isEmpty || busy ? Color.secondary : Theme.accent)
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || busy)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal).padding(.vertical, 8)
        .background(.bar)
    }
}

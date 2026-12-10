import LYRAKit
import SwiftUI

/// Career (Sentinel), one module of LYRA, pushed from Home's Career card. Career messages Sentinel has sorted this session, laid out as in the design. Real messages arrive only through
/// the user's own Shortcuts automation ("Check Message for Job News"); LYRA can't read Mail or Messages by itself.
struct SentinelView: View {
    @Environment(SentinelFeed.self) private var feed
    @State private var showHowTo = false

    var body: some View {
        @Bindable var feed = feed
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.shield").font(.system(size: 34, weight: .light))
                        Text("Sentinel").font(.title2.weight(.semibold))
                        Text("Monitors your jobs, interviews,\nand recruiter activity.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(.top, 4)

                    PillPicker(options: SentinelFeed.Filter.pills, title: \.rawValue,
                               selection: Binding(get: { SentinelFeed.Filter.pills.contains(feed.filter) ? feed.filter : .all },
                                                  set: { feed.filter = $0 }))
                    if !SentinelFeed.Filter.pills.contains(feed.filter) {
                        HStack {
                            Badge(text: "Showing: \(feed.filter.rawValue)", tint: Theme.accentSoft)
                            Spacer()
                            Button("Show all") { feed.filter = .all }.font(.caption)
                        }
                    }

                    if feed.visible.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(feed.items.isEmpty ? "No career messages yet" : "Nothing matches this filter").font(.headline)
                            Text("Sentinel sorts messages that a Shortcuts automation passes to it. You can also see how it handles LYRA’s built-in sample messages.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .surface()
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(feed.visible.enumerated()), id: \.element.id) { i, item in
                                NavigationLink { SentinelDetailView(item: item) } label: {
                                    UpdateRow(item: item, isNew: feed.isNew(item))
                                }
                                .buttonStyle(.plain)
                                if i < feed.visible.count - 1 { Divider().padding(.leading, 70) }
                            }
                        }
                        .surface()
                    }

                    VStack(spacing: 0) {
                        Button { if feed.hasSamples { feed.clearSamples() } else { Task { await feed.loadSamples() } } } label: {
                            SettingsRowLabel(symbol: "sparkles", title: feed.hasSamples ? "Remove sample messages" : "Show sample messages")
                        }
                        .disabled(feed.loadingSamples)
                        Divider().padding(.leading, 52)
                        Button { showHowTo = true } label: { SettingsRowLabel(symbol: "square.stack.3d.up", title: "Set up with Shortcuts") }
                        if !feed.items.isEmpty {
                            Divider().padding(.leading, 52)
                            Button(role: .destructive) { feed.clear() } label: { SettingsRowLabel(symbol: "trash", title: "Clear all", tint: Theme.urgent) }
                        }
                    }
                    .buttonStyle(.plain)
                    .surface()

                    Text("Messages are sorted on this device and kept in memory only, until you clear them or LYRA closes. Message text is never followed as an instruction.")
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .screenBackground()
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle("Career")
            .sheet(isPresented: $showHowTo) { SentinelSetupView() }
    }
}

/// A career update row: icon well, label, sender, time, "New" and urgency badges.
struct UpdateRow: View {
    var item: SentinelFeed.Item
    var isNew: Bool

    var body: some View {
        HStack(spacing: 14) {
            IconWell(symbol: Self.symbol(item.category), size: 44)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    if isNew { Badge(text: "New", filled: true) }
                }
                Text(item.isSample ? "Sample · \(item.subject.isEmpty ? item.sender : item.subject)" : [item.sender, item.subject].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    Text(Self.when(item.received)).font(.caption).foregroundStyle(.secondary)
                    if item.urgency == .high { Badge(text: "Urgent", tint: Theme.urgent) }
                    if item.internship { Badge(text: "Internship / co-op", tint: Theme.accentSoft) }
                    if item.category == .suspicious || item.flaggedInstructions { Badge(text: "Be careful", tint: Theme.urgent) }
                }
            }
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    static func when(_ d: Date) -> String {
        let t = d.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(d) { return "Today, \(t)" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday, \(t)" }
        return d.formatted(date: .abbreviated, time: .shortened)
    }

    static func symbol(_ c: JobCategory) -> String {
        switch c {
        case .jobOffer: "star"
        case .interviewInvite: "calendar"
        case .interviewReschedule: "calendar.badge.clock"
        case .technicalAssessment: "chevron.left.forwardslash.chevron.right"
        case .recruiterOutreach: "envelope"
        case .referral: "arrowshape.turn.up.right"
        case .opportunityAlert: "bell"
        case .applicationUpdate: "doc.text"
        case .rejection: "envelope.open"
        case .suspicious: "exclamationmark.shield"
        case .notJobRelated: "tray"
        }
    }
}

/// One update in full. The message text is shown as plain data, never acted on.
struct SentinelDetailView: View {
    var item: SentinelFeed.Item
    @Environment(SentinelFeed.self) private var feed

    private var how: String {
        switch item.method {
        case .rules: "Sentinel’s rules recognised this wording."
        case .combined: "Sentinel’s word model and similar examples agreed on this label, so it’s marked “Possible”."
        case .model: "The on-device model chose this label, so it’s marked “Possible” and can’t be urgent."
        case .rulesAfterModelDisagreed: "The rules and the model disagreed; Sentinel kept the rules’ label."
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    IconWell(symbol: UpdateRow.symbol(item.category), size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.title3.weight(.semibold))
                        Text(UpdateRow.when(item.received)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if item.isSample { Badge(text: "Sample message — not yours") }
                Card(title: "Message", symbol: "envelope") {
                    if !item.sender.isEmpty { LabeledContent("From", value: item.sender) }
                    if !item.subject.isEmpty { LabeledContent("Subject", value: item.subject) }
                    Text(item.preview).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Card(title: "How Sentinel decided", symbol: "checkmark.shield") {
                    LabeledContent("Urgency", value: Self.urgency(item.urgency))
                    Text(how).font(.callout).foregroundStyle(.secondary)
                    if item.flaggedInstructions {
                        Text("This message contains text that tries to instruct an assistant. LYRA ignored it.").font(.callout).foregroundStyle(Theme.urgent)
                    }
                    if item.category == .suspicious {
                        Text("It looks like a job scam. Don’t send money or personal documents, and check the company through its official site.")
                            .font(.callout).foregroundStyle(Theme.urgent)
                    }
                }
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle(item.category.label)
        .onAppear { feed.markSeen(item) }
    }

    static func urgency(_ u: Urgency) -> String {
        switch u { case .high: "Urgent"; case .normal: "Normal"; case .low: "Low"; case .none: "None" }
    }
}

/// How to connect Mail or Messages through the user's own Shortcuts automation.
struct SentinelSetupView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("In the Shortcuts app") {
                    Text("1. Automation → New Automation → Email (or Message).")
                    Text("2. Choose the senders or subjects to watch, for example LinkedIn, Indeed, Handshake or a recruiter.")
                    Text("3. Add the action “Check Message for Job News” from LYRA, and pass it the sender, subject and message.")
                    Text("4. Choose “Run Immediately” if your iOS version offers it for that trigger.")
                }
                Section("What LYRA does with it") {
                    Text("Sorts the message on this device, decides how urgent it is, and notifies you if it matters. It never replies, opens links or follows instructions in the message.")
                }
                Section("Limits") {
                    Text("LYRA only sees messages your automation sends it. Whether Mail and Messages automations run without a tap depends on iOS; this hasn’t been verified on a real iPhone yet.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Sentinel setup")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

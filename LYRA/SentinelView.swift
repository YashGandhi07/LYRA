import LYRAKit
import SwiftUI

/// Career messages Sentinel has sorted this session. Real messages arrive only through the user's own Shortcuts
/// automation ("Check Message for Job News"); LYRA can't read Mail or Messages by itself.
struct SentinelView: View {
    @Environment(SentinelFeed.self) private var feed
    @State private var showHowTo = false

    var body: some View {
        @Bindable var feed = feed
        NavigationStack {
            List {
                Section {
                    Picker("Filter", selection: $feed.filter) {
                        ForEach(SentinelFeed.Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
                if feed.visible.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(feed.items.isEmpty ? "No career messages yet" : "Nothing matches this filter").font(.headline)
                            Text("Sentinel classifies messages that a Shortcuts automation passes to it. You can also look at how it handles LYRA's built-in sample messages.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section {
                    ForEach(feed.visible) { SentinelRow(item: $0) }
                }
                Section {
                    Button(feed.hasSamples ? "Remove sample messages" : "Show sample messages") {
                        if feed.hasSamples { feed.clearSamples() } else { Task { await feed.loadSamples() } }
                    }
                    .disabled(feed.loadingSamples)
                    Button("Set up with Shortcuts") { showHowTo = true }
                    if !feed.items.isEmpty { Button("Clear all", role: .destructive) { feed.clear() } }
                } footer: {
                    Text("Messages are classified on this device and kept in memory only until you clear them or LYRA closes. Message text is never followed as an instruction.")
                }
            }
            .screenBackground()
            .navigationTitle("Sentinel")
            .sheet(isPresented: $showHowTo) { SentinelSetupView() }
        }
    }
}

struct SentinelRow: View {
    var item: SentinelFeed.Item

    private var urgencyText: String? {
        switch item.urgency { case .high: "Urgent"; case .normal: nil; case .low, .none: nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: Self.symbol(item.category)).foregroundStyle(item.category == .suspicious ? Theme.urgent : Theme.accent)
                Text(item.title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(item.received, style: .time).font(.caption).foregroundStyle(.secondary)
            }
            if !item.subject.isEmpty { Text(item.subject).font(.callout).lineLimit(1) }
            Text(item.preview).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            HStack(spacing: 6) {
                if item.isSample { Badge(text: "Sample") }
                if let u = urgencyText { Badge(text: u, tint: Theme.urgent) }
                if item.internship { Badge(text: "Internship / co-op", tint: Theme.violet) }
                if item.flaggedInstructions { Badge(text: "Contains instructions — ignored", tint: Theme.urgent) }
                Text(item.isSample ? "" : item.sender).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    static func symbol(_ c: JobCategory) -> String {
        switch c {
        case .jobOffer: "star"
        case .interviewInvite: "person.2"
        case .interviewReschedule: "calendar.badge.clock"
        case .technicalAssessment: "chevron.left.forwardslash.chevron.right"
        case .recruiterOutreach: "person.crop.circle.badge.questionmark"
        case .referral: "arrowshape.turn.up.right"
        case .opportunityAlert: "bell"
        case .applicationUpdate: "doc.text"
        case .rejection: "envelope.open"
        case .suspicious: "exclamationmark.shield"
        case .notJobRelated: "tray"
        }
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
                    Text("LYRA only sees messages your automation sends it. Whether Mail and Messages automations run without a tap depends on iOS; this hasn't been verified on a real iPhone yet.")
                }
            }
            .navigationTitle("Sentinel setup")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

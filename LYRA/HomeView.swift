import LYRAKit
import SwiftUI

struct HomeView: View {
    @Bindable var talk: TalkModel
    @Bindable var briefing: BriefingModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(SentinelFeed.self) private var feed

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 12 ? "Good Morning" : h < 17 ? "Good Afternoon" : "Good Evening"
        return settings.preferredName.isEmpty ? part : "\(part), \(settings.preferredName)"
    }

    private var careerItems: [SentinelFeed.Item] { feed.items.filter { $0.category != .notJobRelated && feed.isNew($0) } }

    private var dueToday: Int {
        briefing.ranked.filter { t in t.item.due.map { Calendar.current.isDateInToday($0) || $0 < Date() } ?? false }.count
    }

    /// "Interview invitation, recruiter message, and 2 more" — each kind once.
    static func summary(_ items: [SentinelFeed.Item]) -> String {
        var kinds: [String] = []
        for i in items where !kinds.contains(i.category.label) { kinds.append(i.category.label) }
        guard !kinds.isEmpty else { return "Nothing new" }
        let shown = kinds.prefix(2).enumerated().map { $0.offset == 0 ? $0.element : $0.element.lowercased() }
        let rest = kinds.count - shown.count
        return shown.joined(separator: ", ") + (rest > 0 ? ", and \(rest) more" : "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spacing) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(greeting) 👋").font(.title.weight(.semibold))
                        Text("Here’s your day at a glance.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)

                    if let why = talk.availabilityMessage {
                        Card(title: "Apple Intelligence", symbol: "exclamationmark.triangle") {
                            Text(why).font(.callout).foregroundStyle(.secondary)
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.spacing), GridItem(.flexible(), spacing: Theme.spacing)],
                              spacing: Theme.spacing) {
                        Tile(symbol: "calendar", title: "Today’s Schedule",
                             value: "\(briefing.upcoming.count) \(briefing.upcoming.count == 1 ? "event" : "events")",
                             detail: briefing.upcoming.first.map { "Next: \($0.title) at \($0.start.formatted(date: .omitted, time: .shortened))" } ?? "Nothing else today",
                             sample: briefing.isSimulated) { router.tab = .briefing }
                        Tile(symbol: "checkmark", filled: true, title: "Tasks",
                             value: "\(briefing.ranked.count) \(briefing.ranked.count == 1 ? "item" : "items")",
                             detail: "\(dueToday) due today", sample: briefing.isSimulated) { router.tab = .briefing }
                        Tile(symbol: "briefcase", title: "Job Updates",
                             value: "\(careerItems.count) new",
                             detail: Self.summary(careerItems),
                             sample: !careerItems.isEmpty && careerItems.allSatisfy(\.isSample)) {
                            feed.filter = .all; router.tab = .sentinel
                        }
                        Tile(symbol: "bell", title: "Alerts",
                             value: "\(feed.newImportant.count) new",
                             detail: feed.newImportant.first?.title ?? "No urgent alerts",
                             sample: !feed.newImportant.isEmpty && feed.newImportant.allSatisfy(\.isSample)) {
                            feed.filter = .important; router.tab = .sentinel
                        }
                    }

                    Button { router.tab = .briefing } label: {
                        HStack(spacing: 14) {
                            IconWell(symbol: "doc.text", size: 48)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(briefing.kind == .evening ? "Evening Review" : "Daily Briefing").font(.headline)
                                Text("Your top priorities, events, and opportunities").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .surface(raised: true)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .screenBackground()
            .lyraHeader()
            .toolbar {
                ToolbarItem(placement: .navigation) { QuickMenu(talk: talk) }
                ToolbarItem(placement: .primaryAction) {
                    Button { router.openVoice(listen: false) } label: { Image(systemName: "waveform") }
                        .accessibilityLabel("Talk to LYRA")
                }
            }
            .refreshable { await briefing.load() }
            .task { if briefing.loadedAt == nil { await briefing.load() } }
        }
    }
}

/// One of Home's four tiles.
struct Tile: View {
    var symbol: String
    var filled = false
    var title: String
    var value: String
    var detail: String
    var sample = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if filled { IconWell(symbol: symbol, size: 32, filled: true) }
                    else { Image(systemName: symbol).font(.system(size: 24, weight: .light)).foregroundStyle(Theme.accentSoft).frame(height: 32) }
                    Spacer()
                    Image(systemName: "chevron.right").font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.bottom, 8)
                Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                Text(value).font(.subheadline)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                if sample { Text("Sample data").font(.caption2).foregroundStyle(.tertiary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .surface(raised: true)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// The design's ☰ button: quick ways to start or end things.
struct QuickMenu: View {
    @Bindable var talk: TalkModel
    @Environment(AppRouter.self) private var router
    var body: some View {
        Menu {
            Button("Talk to LYRA", systemImage: "waveform") { router.openVoice(listen: false) }
            Button("New chat", systemImage: "square.and.pencil") { Task { await talk.end() }; router.tab = .chat }
            Button("Daily briefing", systemImage: "doc.text") { router.tab = .briefing }
            Button("Career updates", systemImage: "checkmark.shield") { router.tab = .sentinel }
            Divider()
            Button("End conversation and forget it", systemImage: "xmark.circle", role: .destructive) { Task { await talk.end() } }
        } label: {
            Image(systemName: "line.3.horizontal")
        }
        .accessibilityLabel("Menu")
    }
}

struct EventRow: View {
    var event: CalendarEvent
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.accentSoft).frame(width: 3, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.callout.weight(.medium)).lineLimit(1)
                Text(event.isAllDay ? "All day" : "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let loc = event.location, !loc.isEmpty {
                Text(loc).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

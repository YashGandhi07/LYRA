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
        let part = h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
        return settings.preferredName.isEmpty ? part : "\(part), \(settings.preferredName)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spacing) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline).foregroundStyle(.secondary)
                        Text(greeting).font(.largeTitle.weight(.semibold))
                    }
                    .padding(.top, 8)

                    TalkButton()

                    if let why = talk.availabilityMessage {
                        Card(title: "Apple Intelligence", symbol: "exclamationmark.triangle") {
                            Text(why).font(.callout).foregroundStyle(.secondary)
                        }
                    }

                    Card(title: "Today", symbol: "calendar", badge: briefing.isSimulated ? "Sample data" : nil) {
                        if briefing.upcoming.isEmpty {
                            Text(briefing.loadedAt == nil ? "Loading…" : "Nothing else on your calendar today.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        ForEach(Array(briefing.upcoming.prefix(4).enumerated()), id: \.offset) { _, e in
                            EventRow(event: e)
                        }
                    }

                    Card(title: "Priorities", symbol: "checklist", badge: briefing.isSimulated ? "Sample data" : nil) {
                        if briefing.ranked.isEmpty { Text("No open reminders.").font(.callout).foregroundStyle(.secondary) }
                        ForEach(Array(briefing.ranked.prefix(3).enumerated()), id: \.offset) { i, t in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(Theme.accent).frame(width: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.item.title).font(.callout)
                                    Text(t.reason).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    Button { router.tab = .sentinel } label: {
                        Card(title: "Career updates", symbol: "briefcase",
                             badge: feed.importantCount > 0 ? "\(feed.importantCount) important" : nil) {
                            if let top = feed.items.first(where: { $0.category != .notJobRelated }) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(top.title).font(.callout.weight(.medium))
                                        Text(top.isSample ? "Sample message" : top.sender).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }
                            } else {
                                Text("No career messages yet. Sentinel checks messages you send it through a Shortcuts automation.")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Button { router.tab = .briefing } label: {
                        Card(title: briefing.kind == .evening ? "Evening review" : "Daily briefing", symbol: "sun.horizon") {
                            HStack {
                                Text(briefing.lines.first ?? "Your briefing is ready when you are.")
                                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding()
            }
            .screenBackground()
            .refreshable { await briefing.load() }
            .task { if briefing.loadedAt == nil { await briefing.load() } }
        }
    }
}

struct EventRow: View {
    var event: CalendarEvent
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.violet).frame(width: 3, height: 34)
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

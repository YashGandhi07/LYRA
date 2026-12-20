import EventKit
#if os(iOS)
import EventKitUI
#endif
import LYRAKit
import Observation
import PhotosUI
import SwiftUI
import UserNotifications

// The four screens pushed from Today in the final design: Calendar, Notifications, Weather and You.

// MARK: - Calendar

/// Month grid with event dots, the chosen day's agenda, and "Add event" (Apple's own event editor). Reads the
/// iPhone's calendars with EventKit, only after the user allows Calendar; nothing is sent anywhere.
struct CalendarScreen: View {
    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var selected = Calendar.current.startOfDay(for: Date())
    @State private var events: [EKEvent] = []
    @State private var busyDays: Set<Date> = []
    @State private var access = EKEventStore.authorizationStatus(for: .event)
    @State private var adding = false
    private let store = EKEventStore()
    private let cal = Calendar.current

    var body: some View {
        StonePlainPage(title: "Calendar") {
            HStack {
                monthButton("chevron.left", -1)
                Spacer()
                Text(month.formatted(.dateTime.month(.abbreviated).year())).font(.system(size: 18))
                    .padding(.horizontal, 26).frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
                Spacer()
                monthButton("chevron.right", 1)
            }
            grid
            Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 1)
            Text(selected.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.system(size: 21, design: .serif)).foregroundStyle(Theme.ink)
            if access != .fullAccess {
                Text("Allow Calendar to see your events here. LYRA reads them on this iPhone only.")
                    .font(.callout).foregroundStyle(Theme.muted)
                StoneSecondaryButton(title: "Allow Calendar", symbol: "calendar") {
                    Task { _ = try? await store.requestFullAccessToEvents(); access = EKEventStore.authorizationStatus(for: .event); load() }
                }
            } else if events.isEmpty {
                Text("Nothing scheduled.").font(.callout).foregroundStyle(Theme.muted)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(events, id: \.calendarItemIdentifier) { e in
                        HStack(spacing: 14) {
                            Circle().fill(Theme.accent).frame(width: 7, height: 7)
                            Text(e.isAllDay ? "All day" : e.startDate.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 15)).frame(width: 78, alignment: .leading)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.title ?? "Event").font(.system(size: 16, weight: .medium))
                                    if let l = e.location, !l.isEmpty { Text(l).font(.system(size: 14)).foregroundStyle(Theme.ink.opacity(0.75)) }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
                        }
                        .foregroundStyle(Theme.ink)
                    }
                }
            }
            if access == .fullAccess {
                StonePrimaryButton(title: "Add event", symbol: "plus") { adding = true }.padding(.top, 6)
            }
        }
        .task { load() }
        .onChange(of: month) { _, _ in load() }
        .onChange(of: selected) { _, _ in load() }
        #if os(iOS)
        .sheet(isPresented: $adding, onDismiss: load) { EventEditor(store: store, day: selected).ignoresSafeArea() }
        #endif
    }

    private func monthButton(_ symbol: String, _ step: Int) -> some View {
        Button { month = cal.date(byAdding: .month, value: step, to: month)! } label: {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
        }
        .foregroundStyle(Theme.ink).accessibilityLabel(step < 0 ? "Previous month" : "Next month")
    }

    private var grid: some View {
        let days = cal.range(of: .day, in: .month, for: month)!.count
        let lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let cells: [Date?] = Array(repeating: nil, count: lead) + (0..<days).map { cal.date(byAdding: .day, value: $0, to: month) }
        return VStack(spacing: 8) {
            HStack { ForEach(cal.shortWeekdaySymbols.rotated(cal.firstWeekday - 1), id: \.self) { Text($0).font(.system(size: 13)).frame(maxWidth: .infinity) } }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 6) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, d in
                    if let d {
                        let on = cal.isDate(d, inSameDayAs: selected)
                        Button { selected = d } label: {
                            VStack(spacing: 2) {
                                Text("\(cal.component(.day, from: d))").font(.system(size: 16))
                                    .foregroundStyle(on ? .white : Theme.ink)
                                    .frame(width: 38, height: 38).background { if on { Circle().fill(Theme.accent) } }
                                Circle().fill(busyDays.contains(cal.startOfDay(for: d)) && !on ? Theme.ink : .clear).frame(width: 4, height: 4)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(d.formatted(date: .complete, time: .omitted))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    } else { Color.clear.frame(height: 44) }
                }
            }
        }
        .foregroundStyle(Theme.ink)
    }

    private func load() {
        access = EKEventStore.authorizationStatus(for: .event)
        guard access == .fullAccess else { events = []; busyDays = []; return }
        let end = cal.date(byAdding: .day, value: 1, to: selected)!
        events = store.events(matching: store.predicateForEvents(withStart: selected, end: end, calendars: nil)).sorted { $0.startDate < $1.startDate }
        let mEnd = cal.date(byAdding: .month, value: 1, to: month)!
        busyDays = Set(store.events(matching: store.predicateForEvents(withStart: month, end: mEnd, calendars: nil)).map { cal.startOfDay(for: $0.startDate) })
    }
}

private extension Array {
    func rotated(_ n: Int) -> [Element] { guard !isEmpty else { return self }; let k = ((n % count) + count) % count; return Array(self[k...] + self[..<k]) }
}

#if os(iOS)
/// Apple's event editor: the user fills in and saves the event themselves.
struct EventEditor: UIViewControllerRepresentable {
    let store: EKEventStore
    let day: Date
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let vc = EKEventEditViewController()
        vc.eventStore = store
        let e = EKEvent(eventStore: store)
        let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        e.startDate = start; e.endDate = start.addingTimeInterval(3600)
        vc.event = e
        vc.editViewDelegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: EKEventEditViewController, context: Context) {}
    final class Coordinator: NSObject, EKEventEditViewDelegate {
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            controller.dismiss(animated: true)
        }
    }
}
#endif

// MARK: - Notifications

/// LYRA's own notifications that iOS still holds (study sessions, assignments, workouts, alerts), plus career
/// updates from Mail. Read state is kept on this device; nothing is invented when there is nothing to show.
@MainActor @Observable
final class NotificationCentreStore {
    static let shared = NotificationCentreStore()
    struct Notice: Identifiable, Equatable {
        let id: String; var title: String; var body: String; var date: Date; var symbol: String
    }
    private(set) var notices: [Notice] = []
    private var read: Set<String>
    private let key = "notifications.read"

    private init() { read = Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }

    var unread: Int { notices.filter { !read.contains($0.id) }.count }
    func isRead(_ n: Notice) -> Bool { read.contains(n.id) }

    func refresh() {
        Task {
            let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
            var list = delivered.map { n in
                Notice(id: n.request.identifier, title: n.request.content.title, body: n.request.content.body,
                       date: n.date, symbol: Self.symbol(n.request.content.categoryIdentifier + " " + n.request.content.title))
            }
            for i in SentinelFeed.shared.items where i.category != .notJobRelated {
                list.append(Notice(id: "mail-\(i.sender)-\(i.received.timeIntervalSince1970)", title: i.category.label,
                                   body: i.subject, date: i.received, symbol: "envelope"))
            }
            notices = list.sorted { $0.date > $1.date }
        }
    }

    func markRead(_ n: Notice) { read.insert(n.id); save() }
    func markAllRead() { read.formUnion(notices.map(\.id)); save() }
    private func save() { UserDefaults.standard.set(Array(read.suffix(500)), forKey: key) }

    static func symbol(_ s: String) -> String {
        let t = s.lowercased()
        if t.contains("study") || t.contains("focus") { return "book" }
        if t.contains("assignment") || t.contains("exam") { return "doc.text" }
        if t.contains("workout") || t.contains("training") { return "dumbbell" }
        if t.contains("summary") { return "chart.bar" }
        return "bell"
    }
}

struct NotificationsScreen: View {
    @State private var store = NotificationCentreStore.shared
    @State private var unreadOnly = false
    var body: some View {
        StonePlainPage(title: "Notifications", trailing: {
            Button("Mark all read") { store.markAllRead() }.font(.system(size: 16)).underline().foregroundStyle(Theme.ink)
                .disabled(store.unread == 0)
        }) {
            StoneSegments(items: [(false, "All"), (true, "Unread")], selection: $unreadOnly)
            let shown = store.notices.filter { !unreadOnly || !store.isRead($0) }
            if shown.isEmpty {
                Text(unreadOnly ? "You're all caught up." : "No notifications yet. LYRA's reminders and alerts will appear here.")
                    .font(.callout).foregroundStyle(Theme.muted).padding(.top, 8)
            }
            let today = shown.filter { Calendar.current.isDateInToday($0.date) }, earlier = shown.filter { !Calendar.current.isDateInToday($0.date) }
            if !today.isEmpty { group("Today", today) }
            if !earlier.isEmpty { group("Earlier", earlier) }
        }
        .task { store.refresh() }
    }

    private func group(_ title: String, _ items: [NotificationCentreStore.Notice]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 21, design: .serif))
            ForEach(items) { n in
                Button { store.markRead(n) } label: {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: n.symbol).font(.system(size: 19, weight: .light)).frame(width: 28).padding(.top, 2)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(n.title).font(.system(size: 16, weight: .medium))
                                Spacer()
                                Text(Calendar.current.isDateInToday(n.date) ? n.date.formatted(date: .omitted, time: .shortened)
                                     : n.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).font(.system(size: 13))
                            }
                            HStack(alignment: .bottom) {
                                Text(n.body).font(.system(size: 14)).foregroundStyle(Theme.ink.opacity(0.8)).multilineTextAlignment(.leading)
                                Spacer()
                                if !store.isRead(n) { Circle().fill(Theme.accent).frame(width: 9, height: 9).accessibilityLabel("Unread") }
                            }
                        }
                    }
                    .foregroundStyle(Theme.ink).padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Theme.ink)
    }
}

// MARK: - Weather

/// Current conditions, the CN Tower photograph, hourly forecast and the next three days (Open-Meteo, only once
/// the user turns weather on).
struct WeatherScreen: View {
    @Environment(WeatherService.self) private var weather
    var body: some View {
        StonePlainPage(title: "Weather") {
            if !weather.isEnabled {
                Text("Weather is off. Turning it on sends an approximate location (about 11 km) to Open-Meteo, a free forecast service.")
                    .font(.callout).foregroundStyle(Theme.muted)
                StonePrimaryButton(title: "Turn on weather", symbol: "cloud.sun") { weather.setEnabled(true); Task { await weather.refresh(userAsked: true) } }
            } else if let w = weather.current {
                Text(weather.placeName ?? "Your area").font(.system(size: 21, design: .serif))
                HStack(spacing: 14) {
                    Image(systemName: w.condition.symbol(isDay: w.isDay)).font(.system(size: 36, weight: .light))
                    Text(Temperature.short(w.temperature)).font(.system(size: 44, weight: .regular, design: .serif))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.condition.label).font(.system(size: 17))
                        Text("Feels like \(Temperature.short(w.apparentTemperature))").font(.system(size: 14))
                    }
                    Spacer()
                    if let d = w.today {
                        Rectangle().fill(Theme.ink.opacity(0.15)).frame(width: 1, height: 36)
                        Text("H \(Temperature.short(d.high))   L \(Temperature.short(d.low))").font(.system(size: 15))
                    }
                }
                .foregroundStyle(Theme.ink)
                Image("Toronto").resizable().scaledToFill().frame(maxWidth: .infinity).frame(height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).accessibilityHidden(true)
                Text("Hourly forecast").font(.system(size: 19, design: .serif))
                HStack(spacing: 0) {
                    ForEach(Array(w.hours.prefix(5).enumerated()), id: \.offset) { _, h in
                        VStack(spacing: 8) {
                            Text(h.time.formatted(.dateTime.hour())).font(.system(size: 13))
                            Image(systemName: WeatherCondition(code: h.code).symbol(isDay: true)).font(.system(size: 18, weight: .light))
                            Text(Temperature.short(h.temperature)).font(.system(size: 15))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .foregroundStyle(Theme.ink).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                Text("Next 3 days").font(.system(size: 19, design: .serif))
                StoneCard {
                    ForEach(Array(w.days.dropFirst().prefix(3).enumerated()), id: \.offset) { i, d in
                        if i > 0 { StoneDivider() }
                        HStack {
                            Text(d.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).frame(width: 110, alignment: .leading)
                            Image(systemName: WeatherCondition(code: d.code).symbol(isDay: true)).font(.system(size: 18, weight: .light))
                            Spacer()
                            Text("\(Temperature.short(d.high)) / \(Temperature.short(d.low))")
                        }
                        .font(.system(size: 15)).foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 10)
                    }
                }
                Text("Forecast from Open-Meteo.").font(.caption2).foregroundStyle(Theme.muted)
            } else {
                Text(statusText).font(.callout).foregroundStyle(Theme.muted)
            }
        }
        .task { if weather.isEnabled { await weather.refresh() } }
        .refreshable { await weather.refresh(userAsked: true) }
    }
    private var statusText: String {
        switch weather.status { case .failed(let m): m; case .locating: "Finding your area…"; default: "Loading the forecast…" }
    }
}

// MARK: - You

/// Account hub: photo and name, account, appearance, notifications, security & privacy, connected services,
/// support, the private Intelligence workspace, and sign out. Each row opens the existing settings page.
struct YouScreen: View {
    @Bindable var talk: TalkModel
    @Bindable var call: CallModel
    @Environment(AppSettings.self) private var settings
    @State private var account = AccountClient.shared

    var body: some View {
        StonePlainPage(title: "You") {
            #if DEBUG
            if let sub = UserDefaults.standard.string(forKey: "debugSub") {
                NavigationLink(isActive: .constant(true)) { DebugSubPage(name: sub, talk: talk, call: call) } label: { EmptyView() }.frame(height: 0)
            }
            #endif
            HStack(spacing: 22) {
                ProfilePhotoPicker()
                VStack(alignment: .leading, spacing: 8) {
                    Text(settings.displayName.isEmpty ? "Your name" : settings.displayName)
                        .font(.system(size: 24, design: .serif)).foregroundStyle(Theme.ink)
                    Label("LYRA Member", systemImage: "star").font(.system(size: 15)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Theme.card))
                }
            }
            .padding(.vertical, 6)
            StoneCard {
                link("person", "Account") { AccountView() }
                StoneDivider()
                link("paintbrush", "Appearance") { PersonalizationView() }
                StoneDivider()
                link("bell", "Notification preferences") { AlertsSettingsView() }
                StoneDivider()
                link("checkmark.shield", "Security & privacy") { SecurityPrivacyView(talk: talk, call: call) }
                StoneDivider()
                link("link", "Connected services") { ConnectedServicesView(talk: talk, call: call) }
                StoneDivider()
                link("lifepreserver", "Support") { SupportCentreView() }
            }
            StoneCard {
                NavigationLink { IntelligenceView() } label: {
                    StoneRow(symbol: "lock", title: "Intelligence", subtitle: "Private workspace")
                }
                .buttonStyle(.plain)
            }
            if account.profile != nil {
                StoneSecondaryButton(title: "Sign out", symbol: "rectangle.portrait.and.arrow.right", outlined: true) {
                    Task { await account.signOut() }
                }
                .padding(.top, 6)
            }
        }
    }

    private func link<D: View>(_ symbol: String, _ title: String, @ViewBuilder _ dest: @escaping () -> D) -> some View {
        NavigationLink { dest().screenBackground().navigationTitle(title) } label: { StoneRow(symbol: symbol, title: title) }.buttonStyle(.plain)
    }
}

#if DEBUG
/// Screenshot hook (launch argument -debugSub <name>; not in release builds): opens one settings page directly.
struct DebugSubPage: View {
    let name: String
    @Bindable var talk: TalkModel
    @Bindable var call: CallModel
    var body: some View {
        Group {
            switch name {
            case "account": AccountView()
            case "appearance": PersonalizationView()
            case "alerts": AlertsSettingsView()
            case "security": SecurityPrivacyView(talk: talk, call: call)
            case "services": ConnectedServicesView(talk: talk, call: call)
            case "support": SupportCentreView()
            case "siri": IntegrationsView()
            case "weatherset": WeatherSettingsView()
            case "food": NutritionView()
            case "calls": CallsSettingsView()
            case "server": AccountServerView()
            case "battery": BatteryView(talk: talk)
            case "system": HealthView(talk: talk)
            case "about": AboutView(talk: talk)
            case "voice": VoiceSettingsView(talk: talk)
            case "manage": WalletStudioView()
            default: Text(name)
            }
        }
        .screenBackground().navigationTitle(name.capitalized)
    }
}
#endif

/// The account photo; tap to choose one from Photos (kept on this iPhone only).
struct ProfilePhotoPicker: View {
    @State private var item: PhotosPickerItem?
    var body: some View {
        PhotosPicker(selection: $item, matching: .images) { ProfileAvatar(size: 92) }
            .buttonStyle(.plain).accessibilityLabel("Change account photo")
            .onChange(of: item) { _, i in Task { await ProfilePhoto.shared.set(i) } }
    }
}

/// Everything LYRA connects to, each with its own on/off and privacy notes (the existing pages).
struct ConnectedServicesView: View {
    @Bindable var talk: TalkModel
    @Bindable var call: CallModel
    @Environment(WeatherService.self) private var weather
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                StoneCard {
                    row("mic.badge.plus", "Siri & Shortcuts") { IntegrationsView() }
                    StoneDivider()
                    row("cloud.sun", "Weather", weather.isEnabled ? "On" : "Off") { WeatherSettingsView() }
                    StoneDivider()
                    row("fork.knife", "Food databases") { NutritionView() }
                    StoneDivider()
                    row("phone", "LYRA Audio calls") { CallsSettingsView() }
                    StoneDivider()
                    row("square.3.layers.3d", "Automations") { AutomationsView(call: call) }
                    StoneDivider()
                    row("server.rack", "LYRA account server") { AccountServerView() }
                }
                StoneCard {
                    row("bolt", "Battery & performance") { BatteryView(talk: talk) }
                    StoneDivider()
                    row("stethoscope", "System health") { HealthView(talk: talk) }
                    StoneDivider()
                    row("info.circle", "About LYRA") { AboutView(talk: talk) }
                }
            }
            .padding(20)
        }
        .background(Theme.background.ignoresSafeArea())
    }
    private func row<D: View>(_ symbol: String, _ title: String, _ value: String? = nil, @ViewBuilder _ dest: @escaping () -> D) -> some View {
        NavigationLink { dest().screenBackground().navigationTitle(title) } label: { StoneRow(symbol: symbol, title: title, value: value) }.buttonStyle(.plain)
    }
}

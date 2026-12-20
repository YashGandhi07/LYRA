import AppIntents
import LYRAKit
import SwiftUI

/// The Automations tab. Every toggle reflects real, stored state and does something real (a scheduled local
/// notification, Sentinel's alerts, or a timed session). Things LYRA can't do yet are shown as such, without a toggle.
struct AutomationsView: View {
    @Bindable var call: CallModel
    @State private var model = AutomationsModel.shared
    @State private var adding = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    sessions
                    section("Routines") {
                        ForEach(Automation.allCases.filter { $0 != .focusSession }) { a in AutomationRow(automation: a, model: model) }
                    }
                    if !model.custom.isEmpty || model.customNote != nil {
                        section("Your routines") {
                            ForEach(model.custom) { r in CustomRoutineRow(routine: r, model: model) }
                            if let note = model.customNote { Text(note).font(.caption).foregroundStyle(Theme.urgent) }
                        }
                    }
                    section("More") {
                        NavigationLink { WakeUpAlarmView(call: call).screenBackground().navigationTitle("Wake-up Alarm") } label: {
                            InfoRow(symbol: "alarm", tint: Theme.amber, title: "Wake-up Alarm",
                                    subtitle: "Rings as a LYRA alarm, then talks you through your morning", chevron: true)
                        }
                        .buttonStyle(.plain)
                        NavigationLink { ShortcutsInfoView().screenBackground().navigationTitle("App Shortcuts") } label: {
                            InfoRow(symbol: "square.stack.3d.up", tint: Theme.accentSoft, title: "App Shortcuts",
                                    subtitle: "Siri phrases and Shortcuts actions LYRA provides", chevron: true)
                        }
                        .buttonStyle(.plain)
                        InfoRow(symbol: "airplane", tint: Theme.silver, title: "Travel Updates",
                                subtitle: "Not available: needs location and a weather or traffic service, which LYRA doesn't use yet",
                                badge: "Planned")
                    }
                    Text("Routines are ordinary notifications scheduled on this device. LYRA doesn't run in the background, listen, or use AI for them.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 22)
                .padding(.bottom)
            }
            .screenBackground()
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .sheet(isPresented: $adding) { NewRoutineSheet(model: model) }
            .onChange(of: scenePhase) { _, p in if p == .active { model.finishElapsedSession() } }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            LYRAHeaderBar { HeaderIconButton(symbol: "plus", label: "New routine") { adding = true }.padding(.trailing, -10) }
                .padding(.top, 4)
            Text("Automations").font(Theme.screenTitle).foregroundStyle(Theme.ink).padding(.top, 18).accessibilityAddTraits(.isHeader)
            Text("Routines LYRA runs for you, on this device.").font(.subheadline).foregroundStyle(Theme.muted).padding(.top, 4)
        }
    }

    /// Focus Mode and Study sessions: a timer here, a notification at the end, and the time saved to Insights.
    private var sessions: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                IconWell(symbol: "scope", size: 44, tint: Theme.teal)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.isFocusing ? (model.focusKind == .study ? "Studying" : "Focusing") : "Focus Mode")
                        .font(.headline).foregroundStyle(Theme.ink)
                    if model.isFocusing, let end = model.focusEnds {
                        HStack(spacing: 4) {
                            Text("Ends in").foregroundStyle(.secondary)
                            Text(timerInterval: Date()...end, countsDown: true).monospacedDigit().foregroundStyle(Theme.teal)
                        }
                        .font(.subheadline)
                    } else {
                        Text("A timed session, saved to Insights").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.isFocusing {
                Button { model.stopSession() } label: {
                    Text("End and save").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered).tint(Theme.accent)
            } else {
                HStack(spacing: 10) {
                    Stepper("\(model.focusMinutes) min", value: $model.focusMinutes, in: 5...120, step: 5)
                        .font(.subheadline).fixedSize()
                    Spacer(minLength: 0)
                    Button("Focus") { Task { await model.startSession(.focus) } }
                        .buttonStyle(.borderedProminent).tint(Theme.accentDeep)
                    Button("Study") { Task { await model.startSession(.study) } }
                        .buttonStyle(.bordered).tint(Theme.accent)
                }
            }
            if let note = model.notes[.focusSession] { Text(note).font(.caption).foregroundStyle(Theme.urgent) }
            Text("LYRA can't silence other apps. For that, also turn on a Focus in Control Center.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .surface(raised: true)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            content()
        }
    }
}

struct AutomationIcon: View {
    var symbol: String
    var tint: Color
    var body: some View { IconWell(symbol: symbol, size: 44, tint: tint) }

    static func symbol(_ a: Automation) -> String {
        switch a {
        case .morningBriefing: "sun.horizon"
        case .smartReminders: "checklist"
        case .focusSession: "scope"
        case .jobAlerts: "briefcase"
        case .followUps: "arrowshape.turn.up.right"
        case .studyRoutine: "book"
        case .planTomorrow: "calendar.badge.clock"
        case .mealLogging: "fork.knife"
        case .hydration: "drop"
        case .activitySummary: "figure.walk"
        }
    }

    static func tint(_ a: Automation) -> Color {
        switch a {
        case .morningBriefing: Theme.amber
        case .smartReminders: Theme.accentSoft
        case .focusSession: Theme.teal
        case .jobAlerts: Theme.silver
        case .followUps: Theme.teal
        case .studyRoutine: Theme.accent
        case .planTomorrow: Theme.accentSoft
        case .mealLogging, .hydration, .activitySummary: Theme.teal
        }
    }
}

/// A row with no toggle: a link or something that isn't available.
private struct InfoRow: View {
    var symbol: String
    var tint: Color
    var title: String
    var subtitle: String
    var badge: String? = nil
    var chevron = false
    var body: some View {
        HStack(spacing: 14) {
            IconWell(symbol: symbol, size: 44, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.headline).foregroundStyle(Theme.ink)
                    if let badge { Badge(text: badge) }
                }
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if chevron { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
        }
        .padding(16)
        .surface()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct AutomationRow: View {
    var automation: Automation
    @Bindable var model: AutomationsModel

    var body: some View {
        let a = automation
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                NavigationLink { AutomationDetailView(automation: a, model: model).screenBackground().navigationTitle(a.title) } label: {
                    HStack(spacing: 14) {
                        AutomationIcon(symbol: AutomationIcon.symbol(a), tint: AutomationIcon.tint(a))
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(a.title).font(.headline).foregroundStyle(Theme.ink)
                                if a == .jobAlerts { Badge(text: "Uses Shortcuts") }
                            }
                            detail
                        }
                        // Full width instead of a Spacer: a Spacer would take half the spare room and wrap the text early.
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Toggle(a.title, isOn: Binding(get: { model.isOn(a) }, set: { v in Task { await model.set(a, on: v) } }))
                    .labelsHidden()
                    .tint(Theme.accentDeep)
                    .fixedSize()
            }
            if let note = model.notes[a] { Text(note).font(.caption).foregroundStyle(Theme.urgent).padding(.leading, 58) }
        }
        .padding(16)
        .surface()
        .sensoryFeedback(.selection, trigger: model.isOn(a))
    }

    @ViewBuilder private var detail: some View {
        let a = automation
        if case .dailyReminder = a.mechanism, model.isOn(a), let t = model.times[a] {
            Text("Every day at \(t.formatted(date: .omitted, time: .shortened))").font(.subheadline).foregroundStyle(.secondary)
        } else {
            Text(a.subtitle).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct CustomRoutineRow: View {
    var routine: CustomRoutine
    @Bindable var model: AutomationsModel
    var body: some View {
        let time = Calendar.current.date(bySettingHour: routine.hour, minute: routine.minute, second: 0, of: Date()) ?? Date()
        HStack(spacing: 14) {
            IconWell(symbol: "bell", size: 44, tint: Theme.accentSoft)
            VStack(alignment: .leading, spacing: 3) {
                Text(routine.title).font(.headline).foregroundStyle(Theme.ink)
                Text("Every day at \(time.formatted(date: .omitted, time: .shortened))").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(routine.title, isOn: Binding(get: { routine.isOn }, set: { v in Task { await model.setCustom(routine.id, on: v) } }))
                .labelsHidden().tint(Theme.accentDeep).fixedSize()
        }
        .padding(16)
        .surface()
        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { model.deleteCustom(routine.id) } }
        .accessibilityAction(named: "Delete") { model.deleteCustom(routine.id) }
    }
}

private struct NewRoutineSheet: View {
    @Bindable var model: AutomationsModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var time = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. Water the plants", text: $title)
                    DatePicker("Every day at", selection: $time, displayedComponents: .hourAndMinute)
                } footer: {
                    Text("A daily notification on this device. Long-press a routine to delete it.")
                }
                if let note = model.customNote { Text(note).font(.caption).foregroundStyle(Theme.urgent) }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(CreamBackground().ignoresSafeArea())
            .navigationTitle("New routine")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            let before = model.custom.count
                            await model.addCustom(title: title, time: time)
                            if model.custom.count > before { dismiss() }
                        }
                    }
                    .disabled(UserName.normalized(title).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct AutomationDetailView: View {
    var automation: Automation
    @Bindable var model: AutomationsModel

    var body: some View {
        let a = automation
        Form {
            Section {
                Toggle("On", isOn: Binding(get: { model.isOn(a) }, set: { v in Task { await model.set(a, on: v) } }))
                    .tint(Theme.accentDeep)
                switch a.mechanism {
                case .dailyReminder:
                    DatePicker("Time", selection: Binding(get: { model.times[a] ?? Date() }, set: { d in Task { await model.setTime(a, d) } }),
                               displayedComponents: .hourAndMinute)
                case .timedSession:
                    Stepper("\(model.focusMinutes) minutes", value: $model.focusMinutes, in: 5...120, step: 5)
                case .sentinelSetting:
                    NavigationLink("Quiet hours and urgent alarms") { AlertsSettingsView().screenBackground().navigationTitle("Notifications & Alerts") }
                }
                if let note = model.notes[a] { Text(note).font(.caption).foregroundStyle(Theme.urgent) }
            } footer: { Text(Self.explanation(a)) }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    static func explanation(_ a: Automation) -> String {
        switch a {
        case .morningBriefing: "A notification every day at this time. Open it and tap play on the Daily Briefing to hear it."
        case .smartReminders: "A notification every day at this time. LYRA then shows what's due and what's overdue from Reminders."
        case .followUps: "An afternoon nudge to look at overdue reminders. LYRA doesn't read your messages or email."
        case .studyRoutine: "A daily reminder to start studying. Start a study session from Automations and it's saved to Insights."
        case .planTomorrow: "An evening notification. Open LYRA to see tomorrow's calendar."
        case .mealLogging: "One daily notification. It never shows what you ate; logging is always optional."
        case .hydration: "One daily notification at the time you choose. It doesn't track how much you drink unless you log water."
        case .activitySummary: "One evening notification. Your numbers stay in the app, not on the lock screen."
        case .jobAlerts: "Needs a Shortcuts automation that passes LYRA a message you received. When Sentinel finds important career news, LYRA notifies you, within your quiet hours and alert limits."
        case .focusSession: "A countdown in Automations and one notification when it ends. The session is saved to Insights."
        }
    }
}

/// What LYRA offers to Siri and Shortcuts. The phrases come from the app's App Shortcuts.
private struct ShortcutsInfoView: View {
    private let phrases: [(String, String)] = [
        ("waveform", "“Talk to LYRA”"), ("sun.horizon", "“Get my LYRA briefing”"), ("calendar", "“Check my schedule with LYRA”"),
        ("sparkles", "“Ask LYRA”"), ("briefcase", "“Check my LYRA updates”"), ("magnifyingglass", "“Search with LYRA”"),
    ]
    var body: some View {
        Form {
            Section {
                ForEach(phrases, id: \.1) { p in Label(p.1, systemImage: p.0) }
            } header: { Text("Say to Siri") } footer: {
                Text("These also appear as actions in the Shortcuts app, where you can build your own automations with them.")
            }
            #if os(iOS)
            Section { ShortcutsLink().frame(maxWidth: .infinity) }
            #endif
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

/// LYRA's AlarmKit wake-up alarm. It rings as an alarm, never as a call.
struct WakeUpAlarmView: View {
    @Bindable var call: CallModel
    var body: some View {
        Form {
            Section {
                DatePicker("Alarm", selection: $call.alarmTime, displayedComponents: .hourAndMinute)
                Button("Set alarm") { Task { await call.scheduleMorningCall() } }
                Button("Practice now") { Task { await call.answer(.morningBriefing) } }
                if !call.note.isEmpty { Text(call.note).font(.caption).foregroundStyle(.secondary) }
            } footer: {
                Text("Rings as a LYRA alarm (never as a phone call). Open it and LYRA talks you through your morning. Needs the Alarms permission on iPhone.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .tint(Theme.accent)
    }
}

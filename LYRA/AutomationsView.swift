import LYRAKit
import SwiftUI

/// The design's Automations tab: routines LYRA handles for you, filtered by Work, Study and Personal.
struct AutomationsView: View {
    @Bindable var call: CallModel
    @State private var model = AutomationsModel.shared
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", work = "Work", study = "Study", personal = "Personal"
        var id: String { rawValue }
        var group: Automation.Group? {
            switch self { case .all: nil; case .work: .work; case .study: .study; case .personal: .personal }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Automations").font(.largeTitle.weight(.bold)).foregroundStyle(Theme.ink)
                        Text("Let LYRA handle the routine for you.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                    PillPicker(options: Filter.allCases, title: \.rawValue, selection: $filter)

                    VStack(spacing: 10) {
                        ForEach(Automation.filtered(filter.group)) { a in
                            AutomationRow(automation: a, model: model)
                        }
                        if filter == .all || filter == .personal {
                            NavigationLink { WakeUpAlarmView(call: call).screenBackground().navigationTitle("Wake-up Alarm") } label: {
                                HStack(spacing: 14) {
                                    AutomationIcon(symbol: "alarm", tint: Theme.accent)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("LYRA Wake-up Alarm").font(.headline).foregroundStyle(Theme.ink)
                                        Text("Rings as an alarm, then talks you through your morning").font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                                }
                                .padding(16)
                                .surface()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .animation(.snappy, value: filter)

                    Text("Reminders are ordinary notifications scheduled on this device. LYRA doesn't run in the background, listen, or use AI for them.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .screenBackground()
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
    }
}

struct AutomationIcon: View {
    var symbol: String
    var tint: Color
    var body: some View {
        Image(systemName: symbol).font(.system(size: 22, weight: .regular)).foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
    }

    static func symbol(_ a: Automation) -> String {
        switch a {
        case .morningBriefing: "sun.max"
        case .jobAlerts: "briefcase"
        case .interviewPrep: "doc.text"
        case .studyRoutine: "book"
        case .focusSession: "target"
        }
    }

    static func tint(_ a: Automation) -> Color {
        switch a {
        case .morningBriefing: Color(red: 0.96, green: 0.62, blue: 0.22)
        case .jobAlerts: Color(red: 0.72, green: 0.30, blue: 0.38)
        case .interviewPrep: Theme.accentDeep
        case .studyRoutine: Theme.accent
        case .focusSession: Color(red: 0.86, green: 0.25, blue: 0.40)
        }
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
                            Text(a.title).font(.headline).foregroundStyle(Theme.ink)
                            detail
                        }
                        // Full width instead of a Spacer: a Spacer would take half the spare room and wrap the text early.
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Toggle(a.title, isOn: Binding(get: { model.isOn(a) }, set: { v in Task { await model.set(a, on: v) } }))
                    .labelsHidden()
                    .tint(Theme.accent)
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
        if a == .focusSession, let end = model.focusEnds, end > Date() {
            HStack(spacing: 4) {
                Text("Ends in").font(.subheadline).foregroundStyle(.secondary)
                Text(timerInterval: Date()...end, countsDown: true).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.accent)
            }
        } else if case .dailyReminder = a.mechanism, model.isOn(a), let t = model.times[a] {
            Text("Every day at \(t.formatted(date: .omitted, time: .shortened))").font(.subheadline).foregroundStyle(.secondary)
        } else {
            Text(a.subtitle).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct AutomationDetailView: View {
    var automation: Automation
    @Bindable var model: AutomationsModel

    var body: some View {
        let a = automation
        Form {
            Section {
                Toggle(a == .focusSession ? "Session running" : "On", isOn: Binding(get: { model.isOn(a) }, set: { v in Task { await model.set(a, on: v) } }))
                    .tint(Theme.accent)
                switch a.mechanism {
                case .dailyReminder:
                    DatePicker("Time", selection: Binding(get: { model.times[a] ?? Date() }, set: { d in Task { await model.setTime(a, d) } }),
                               displayedComponents: .hourAndMinute)
                case .timedSession:
                    Stepper("\(model.focusMinutes) minutes", value: $model.focusMinutes, in: 5...120, step: 5)
                        .disabled(model.isOn(a))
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
        case .jobAlerts: "When your Shortcuts automation passes LYRA a message and Sentinel finds important career news, LYRA notifies you, within your quiet hours and alert limits."
        case .interviewPrep: "A daily reminder. Open LYRA, tap the microphone and ask her to practise an interview question with you."
        case .studyRoutine: "A daily reminder to start studying. Pair it with a focus session."
        case .focusSession: "A countdown on this screen and one notification when it ends. LYRA can't silence other apps; for that, use a Focus in Control Center."
        }
    }
}

/// LYRA's AlarmKit wake-up alarm (moved here from the old Briefing tab). It rings as an alarm, never as a call.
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

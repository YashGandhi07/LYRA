import LYRAKit
import SwiftUI

/// Voice settings → Nicole: on/off, a one-tap preview that says which voice was used and why, and custom names.
struct NicoleCard: View {
    @Environment(AppSettings.self) private var settings
    @AppStorage(NicoleEngine.enabledKey) private var enabled = true
    @AppStorage(NicoleEngine.voiceKey) private var voice = "af_nicole"
    @State private var speaker: NicoleSpeaker?
    @State private var result: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nicole").font(.headline).foregroundStyle(Theme.ink)
                    Text(NicoleEngine.isInstalled ? "Natural voice, on this device" : "Not included in this build")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Nicole", isOn: $enabled).labelsHidden().tint(Theme.accent).disabled(!NicoleEngine.isInstalled)
            }
            if NicoleEngine.availableVoices().count > 1 {
                Picker("Neural voice", selection: $voice) {
                    ForEach(NicoleEngine.availableVoices(), id: \.self) { v in
                        Text(v.replacingOccurrences(of: "af_", with: "").capitalized).tag(v)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: voice) { _, v in Task { try? await NicoleEngine.shared.useVoice(v) } }
            }
            Button {
                Task { await preview() }
            } label: {
                Label(speaker == nil ? "Play a preview" : "Stop", systemImage: speaker == nil ? "play.circle.fill" : "stop.circle.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .disabled(busy)
            if busy { ProgressView().controlSize(.small) }
            if let result { Text(result).font(.caption).foregroundStyle(.secondary) }
            NavigationLink { NicoleNamesView() } label: { Label("Names", systemImage: "person.text.rectangle") }.font(.subheadline)
            Text("Nicole speaks a reply only when she can pronounce every word from her dictionaries or your names. Otherwise the whole reply uses your Apple voice, never a mix. Apple's voice also takes over in Low Power Mode, when the device is hot, or after an error.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(16)
        .surface()
    }

    private func preview() async {
        if let s = speaker { await s.stop(); speaker = nil; return }
        busy = true
        let s = settings.makeSpeaker()
        speaker = s
        let name = settings.preferredName.trimmingCharacters(in: .whitespaces)
        let started = ContinuousClock.now
        let task = Task { await s.speak("Hi\(name.isEmpty ? "" : " \(name)"), I'm LYRA. Your next meeting starts at 10:00, and you have 2 reminders due this afternoon.") }
        try? await Task.sleep(for: .milliseconds(50))
        busy = false
        _ = await task.value
        let secs = (ContinuousClock.now - started) / .seconds(1)
        result = s.lastUsedNicole ? String(format: "Played with Nicole (%.1f s from tap to end).", secs) : "Played with Apple's voice. \(s.lastNote ?? "")"
        if speaker === s { speaker = nil }
    }
}

/// Names Nicole should say, each spelled with ordinary words ("Yash" sounds like "yah sh"), so every sound comes
/// from her verified dictionary.
struct NicoleNamesView: View {
    @State private var names: [String: String] = NicoleEngine.customNames()
    @State private var name = ""
    @State private var soundsLike = ""

    var body: some View {
        Form {
            Section {
                TextField("Name, e.g. Yash", text: $name)
                TextField("Sounds like, e.g. yah sh", text: $soundsLike)
                Button("Add") { save(add: true) }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || soundsLike.trimmingCharacters(in: .whitespaces).isEmpty)
            } footer: { Text("Use ordinary English words or syllables. If Nicole doesn't know one of them, the name isn't used and Apple's voice says it.") }
            Section("Your names") {
                ForEach(names.keys.sorted(), id: \.self) { n in
                    LabeledContent(n, value: names[n] ?? "")
                }
                .onDelete { idx in let keys = names.keys.sorted(); for i in idx { names[keys[i]] = nil }; save(add: false) }
            }
        }
        .navigationTitle("Names")
    }

    private func save(add: Bool) {
        if add {
            names[name.trimmingCharacters(in: .whitespaces)] = soundsLike.trimmingCharacters(in: .whitespaces).lowercased()
            name = ""; soundsLike = ""
        }
        UserDefaults.standard.set(names, forKey: NicoleEngine.namesKey)
        Task { await NicoleEngine.shared.reloadNames() }
    }
}

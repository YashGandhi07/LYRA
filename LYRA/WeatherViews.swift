import LYRAKit
import SwiftUI

/// Soft clouds over the briefing's landscape, as many as the real forecast says. Drawn once, never animated.
struct CloudLayer: View {
    var cover: Double          // 0…1

    var body: some View {
        Canvas { ctx, size in
            guard cover > 0.05 else { return }
            var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
            func next() -> Double {                 // small deterministic generator: the same sky every time
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Double(seed >> 33) / Double(1 << 31)
            }
            ctx.addFilter(.blur(radius: 22))
            let count = Int(4 + cover * 14)
            for _ in 0..<count {
                let w = size.width * (0.35 + next() * 0.5), h = w * (0.22 + next() * 0.12)
                let x = next() * size.width * 1.2 - size.width * 0.2, y = next() * size.height * 0.55
                let shade = 0.78 + next() * 0.2
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)),
                         with: .color(Color(white: shade).opacity(0.10 + cover * 0.28)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The Daily Briefing's weather: the real forecast when Weather is on, otherwise a plain explanation and a way in.
struct WeatherCard: View {
    @Environment(WeatherService.self) private var weather
    @State private var showSetup = false

    var body: some View {
        Group {
            if let w = weather.current { forecast(w) } else { placeholder }
        }
        .sheet(isPresented: $showSetup) { NavigationStack { WeatherSettingsView() } }
    }

    private func forecast(_ w: WeatherSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: w.condition.symbol(isDay: w.isDay)).symbolRenderingMode(.multicolor)
                    .font(.system(size: 38)).frame(width: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Temperature.short(w.temperature)).font(.system(size: 34, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text("\(w.condition.label) · Feels like \(Temperature.short(w.apparentTemperature))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let t = w.today {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("H \(Temperature.short(t.high))  L \(Temperature.short(t.low))").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.ink)
                        if let p = t.precipitationChance { Label("\(p)%", systemImage: "drop").font(.caption).foregroundStyle(Theme.teal) }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            if !w.hours.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 18) {
                        ForEach(Array(w.hours.prefix(8).enumerated()), id: \.offset) { i, h in
                            VStack(spacing: 6) {
                                Text(i == 0 ? "Now" : h.time.formatted(.dateTime.hour())).font(.caption2).foregroundStyle(.secondary)
                                Image(systemName: WeatherCondition(code: h.code).symbol(isDay: true)).symbolRenderingMode(.multicolor).font(.callout)
                                Text(Temperature.short(h.temperature)).font(.caption.monospacedDigit()).foregroundStyle(Theme.ink)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if let t = w.today {
                HStack(spacing: 18) {
                    Label(t.sunrise.formatted(date: .omitted, time: .shortened), systemImage: "sunrise.fill")
                    Label(t.sunset.formatted(date: .omitted, time: .shortened), systemImage: "sunset.fill")
                    Spacer(minLength: 0)
                    Label("\(Int(w.windSpeed.rounded())) km/h", systemImage: "wind")
                }
                .font(.caption).foregroundStyle(.secondary).symbolRenderingMode(.multicolor)
            }
            HStack {
                Text("Updated \(w.fetchedAt.formatted(.relative(presentation: .named)))").font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                Link(OpenMeteo.attribution, destination: OpenMeteo.attributionURL).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    private var placeholder: some View {
        HStack(spacing: 14) {
            IconWell(symbol: "cloud.sun", size: 44, tint: Theme.silver)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("Weather").font(.headline).foregroundStyle(Theme.ink)
                    Badge(text: weather.isEnabled ? "Waiting" : "Off")
                }
                Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !weather.isEnabled {
                    Button("Set up weather") { showSetup = true }.font(.subheadline.weight(.semibold)).tint(Theme.accentSoft)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .surface()
    }

    private var detail: String {
        switch weather.status {
        case .off: "LYRA can show a real forecast from Open-Meteo, using your approximate location. It never guesses."
        case .locating: "Finding your approximate location…"
        case .loading: "Getting the forecast…"
        case .failed(let why): why
        case .idle: "No recent forecast. Pull down to refresh."
        }
    }
}

/// Settings → Weather: what turning it on means, and the switch.
struct WeatherSettingsView: View {
    @Environment(WeatherService.self) private var weather

    var body: some View {
        Form {
            Section {
                Toggle("Show weather", isOn: Binding(get: { weather.isEnabled }, set: { weather.setEnabled($0) }))
            } footer: {
                Text("Off by default. When on, LYRA reads your approximate location once per refresh and sends only that position, rounded to about 11 km, to Open-Meteo over HTTPS. It refreshes only while LYRA is open: at most every 30 minutes, or every 2 hours in Low Power Mode. Turning it off deletes the saved forecast.")
            }
            Section("Source") {
                Link(destination: OpenMeteo.attributionURL) { Label("Open-Meteo.com", systemImage: "link") }
                Text("Forecast data by Open-Meteo, licensed CC BY 4.0. Free for personal, non-commercial use; LYRA makes no paid requests and uses no account or key.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if case .failed(let why) = weather.status { Section { Text(why).foregroundStyle(.secondary) } }
        }
        .navigationTitle("Weather")
    }
}

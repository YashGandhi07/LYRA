import SwiftUI

// Components of the final approved design (16 reference screens, 20 Dec 2026): stone grounds, forest-green
// accents, charcoal type, serif titles. Every screen is built from these so spacing and styling stay consistent.

/// "L Y R A" wordmark row: optional back button, optional trailing items, and the account photo.
struct StoneHeader<Trailing: View>: View {
    var back: (() -> Void)?
    var centered: Bool
    @ViewBuilder var trailing: Trailing
    init(back: (() -> Void)? = nil, centered: Bool = true, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.back = back; self.centered = centered; self.trailing = trailing()
    }
    var body: some View {
        ZStack {
            if centered { Wordmark() }
            HStack(spacing: 18) {
                if let back {
                    Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 20, weight: .regular)) }
                        .foregroundStyle(Theme.ink).accessibilityLabel("Back")
                }
                if !centered { Wordmark() }
                Spacer()
                trailing
                ProfileAvatarButton()
            }
        }
        .frame(height: 44)
    }
}

struct Wordmark: View {
    var body: some View {
        Text("LYRA").font(.system(size: 19, weight: .regular, design: .serif)).tracking(7).foregroundStyle(Theme.ink)
            .accessibilityLabel("LYRA")
    }
}

/// The owner's account photo (chosen in You → Account), or initials. Opens You.
struct ProfileAvatarButton: View {
    @State private var profile = ProfilePhoto.shared
    var body: some View {
        Button { AppRouter.shared.show(.you) } label: { ProfileAvatar(size: 40) }
            .buttonStyle(.plain).accessibilityLabel("You")
    }
}

struct ProfileAvatar: View {
    var size: CGFloat
    @State private var profile = ProfilePhoto.shared
    @Environment(AppSettings.self) private var settings
    var body: some View {
        Group {
            if let img = profile.image {
                img.resizable().scaledToFill()
            } else {
                Text(initials).font(.system(size: size * 0.38, weight: .medium, design: .serif)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.control)
            }
        }
        .frame(width: size, height: size).clipShape(Circle())
    }
    private var initials: String {
        let parts = settings.preferredName.split(separator: " ").prefix(2)
        return parts.isEmpty ? "Y" : parts.map { String($0.prefix(1)) }.joined().uppercased()
    }
}

/// Large serif screen title ("Calendar", "Focus", "Wallet").
struct StoneTitle: View {
    var text: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text).font(.system(size: 34, weight: .regular, design: .serif)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Section heading in serif ("Next up", "Study plan", "Hourly forecast").
struct StoneSection: View {
    var text: String
    var trailing: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.system(size: 21, weight: .regular, design: .serif)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let trailing, let action {
                Button(action: action) { HStack(spacing: 4) { Text(trailing); Image(systemName: "chevron.right").font(.caption) } }
                    .font(.subheadline).foregroundStyle(Theme.ink)
            }
        }
    }
}

/// Two- or three-part segmented control: selected part filled forest green with white text.
struct StoneSegments<T: Hashable>: View {
    var items: [(T, String)]
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { value, title in
                let on = value == selection
                Button { withAnimation(.snappy(duration: 0.2)) { selection = value } } label: {
                    Text(title).font(.system(size: 15, weight: on ? .medium : .regular))
                        .foregroundStyle(on ? .white : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background { if on { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Full-width forest-green button ("Add event", "Log meal", "Apply design").
struct StonePrimaryButton: View {
    var title: String
    var symbol: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 18, weight: .regular, design: .serif))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent))
        }
        .buttonStyle(.plain)
    }
}

/// Quiet outlined or filled-stone button ("Scan barcode", "Card details", "Sign out").
struct StoneSecondaryButton: View {
    var title: String
    var symbol: String? = nil
    var outlined = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 16))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(outlined ? Color.clear : Theme.card)
                    .strokeBorder(Theme.ink.opacity(outlined ? 0.35 : 0.06), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A row in a stone card: icon, title, optional subtitle and value, chevron.
struct StoneRow: View {
    var symbol: String?
    var title: String
    var subtitle: String? = nil
    var value: String? = nil
    var chevron = true
    var body: some View {
        HStack(spacing: 14) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 19, weight: .light)).foregroundStyle(Theme.ink).frame(width: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16)).foregroundStyle(Theme.ink)
                if let subtitle { Text(subtitle).font(.system(size: 14)).foregroundStyle(Theme.ink.opacity(0.75)) }
            }
            Spacer(minLength: 8)
            if let value { Text(value).font(.system(size: 15)).foregroundStyle(Theme.ink) }
            if chevron { Image(systemName: "chevron.right").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.8)) }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// Stone card container with hairline dividers between rows.
struct StoneCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
    }
}

struct StoneDivider: View {
    var body: some View { Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 1).padding(.leading, 14) }
}

/// Screen scaffold: stone background, header, scrollable content, consistent margins.
struct StonePage<Content: View>: View {
    var back: Bool = false
    var centeredHeader = true
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StoneHeader(back: back ? { dismiss() } : nil, centered: centeredHeader)
                content
            }
            .padding(.horizontal, 20).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Back-chevron page without the wordmark (Calendar, Notifications, Weather, You).
struct StonePlainPage<Content: View, Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    init(title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title; self.trailing = trailing(); self.content = content()
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button { dismiss() } label: { Image(systemName: "chevron.left").font(.system(size: 20)) }
                    .foregroundStyle(Theme.ink).frame(height: 44).accessibilityLabel("Back")
                HStack(alignment: .firstTextBaseline) { StoneTitle(text: title); trailing }
                content
            }
            .padding(.horizontal, 20).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

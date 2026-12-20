import SwiftUI

/// The design's list section: every row sits on the stone card colour instead of the system's white.
/// It shadows SwiftUI's `Section` across the app, so every Form and List follows the design with no per-page work.
struct Section<Parent: View, Content: View, Footer: View>: View {
    let parent: Parent
    let content: Content
    let footer: Footer
    var body: some View {
        SwiftUI.Section {
            Group { content }.listRowBackground(Theme.card)
        } header: { parent } footer: { footer }
    }
}

extension Section {
    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent, @ViewBuilder footer: () -> Footer) {
        self.parent = header(); self.content = content(); self.footer = footer()
    }
}
extension Section where Footer == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent) {
        self.parent = header(); self.content = content(); self.footer = EmptyView()
    }
}
extension Section where Parent == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.parent = EmptyView(); self.content = content(); self.footer = footer()
    }
}
extension Section where Parent == EmptyView, Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.parent = EmptyView(); self.content = content(); self.footer = EmptyView()
    }
}
extension Section where Parent == Text, Footer == EmptyView {
    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.parent = Text(title); self.content = content(); self.footer = EmptyView()
    }
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
        self.parent = Text(title); self.content = content(); self.footer = EmptyView()
    }
}

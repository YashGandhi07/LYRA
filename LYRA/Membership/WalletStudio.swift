import LYRAKit
import PhotosUI
import SwiftUI

/// Wallet Studio: choose the cardholder design, import private artwork and fit it, and add, edit, reorder, hide
/// or delete cards. Imported pictures stay in LYRA's storage on this device and are never uploaded.
struct WalletStudioView: View {
    @State private var holder = CardholderStore.shared
    @State private var importItem: PhotosPickerItem?
    @State private var fitting: HolderDesign?
    @State private var editing: DeckCard?
    @State private var adding = false
    @State private var problem: String?
    @State private var removing: HolderDesign?
    @State private var preview: DeckCard?

    var body: some View {
        List {
            Section {
                CardholderView(selected: $preview, previewDesign: holder.design)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    .accessibilityLabel("Preview of \(holder.design.name)")
            }
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(holder.state.designs) { d in designTile(d) }
                        PhotosPicker(selection: $importItem, matching: .images) {
                            VStack(spacing: 6) {
                                Image(systemName: "photo.badge.plus").font(.title2.weight(.light))
                                Text("Import").font(.caption)
                            }
                            .foregroundStyle(Theme.ink)
                            .frame(width: 110, height: 100)
                            .background(Theme.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .accessibilityLabel("Import your own cardholder picture")
                    }
                    .padding(.vertical, 4)
                }
            } header: { Text("Cardholder") } footer: {
                Text("Import a photo of a cardholder you own, or your own artwork. It stays private on this device. LYRA paints over any cards in the photo and stands your cards in its pocket; use Fit to line them up.")
            }

            Section {
                ForEach(holder.allCards) { c in
                    NavigationLink { CardDetailView(cardID: c.id) } label: { cardRow(c) }
                }
                .onMove { holder.move(from: $0, to: $1) }
                if holder.allCards.count < CardholderState.maxCards {
                    Button { adding = true } label: { Label("Add a card", systemImage: "plus.rectangle.on.rectangle") }
                }
            } header: { Text("Cards, back to front") } footer: {
                Text("Up to \(CardholderState.maxCards) cards: credit and debit card profiles, student IDs, membership, loyalty, gift and custom cards. Everything is encrypted on this device and never sent to LYRA's account server or the assistant. Details show only after \(DeviceAuth.biometryName).")
            }
            Section {
                NavigationLink { LYRAPayView().screenBackground() } label: {
                    Label("LYRA Pay", systemImage: "wave.3.right")
                }
            } footer: { Text("Contactless payments: what's prepared, and what activation needs. Not active.") }
        }
        .navigationTitle("Wallet Studio")
        #if os(iOS)
        .toolbar { EditButton() }
        #endif
        .onChange(of: importItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                importItem = nil
                if let data { problem = holder.importDesign(data); if problem == nil { fitting = holder.design } }
                else { problem = "That picture couldn't be opened." }
            }
        }
        .sheet(item: $fitting) { d in NavigationStack { FitDesignView(design: d) } }
        .sheet(item: $editing) { c in NavigationStack { CardEditorView(card: c) } }
        .sheet(isPresented: $adding) { NavigationStack { CardEditorView(card: nil) } }
        .alert("Wallet Studio", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
        .confirmationDialog("Remove this design?", isPresented: .init(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove design", role: .destructive) { if let d = removing { holder.removeDesign(d.id) } }
        } message: { Text("The picture is deleted from this device.") }
    }

    private func designTile(_ d: HolderDesign) -> some View {
        let on = holder.design.id == d.id
        return Button { holder.select(d.id) } label: {
            VStack(spacing: 6) {
                Group {
                    if let img = holder.image(d) { Image(decorative: img, scale: 1).resizable().scaledToFill() } else { Theme.control }
                }
                .frame(width: 110, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Theme.accent : Theme.cardBorder, lineWidth: on ? 2 : 0.8))
                Text(d.name).font(.caption).foregroundStyle(Theme.ink).lineLimit(1).frame(width: 110)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.name + (on ? ", selected" : ""))
        .contextMenu {
            if d.isImported {
                Button { fitting = d } label: { Label("Fit", systemImage: "slider.horizontal.3") }
                Button(role: .destructive) { removing = d } label: { Label("Remove", systemImage: "trash") }
            }
        }
    }

    private func cardRow(_ c: DeckCard) -> some View {
        let (r, g, b) = c.colour.rgb
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(red: r, green: g, blue: b)).frame(width: 38, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.title).foregroundStyle(Theme.ink)
                Text(c.isBuiltIn ? "LYRA card" : c.kind.name).font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            if c.hidden { Text("Hidden").font(.caption).foregroundStyle(Theme.muted) }
        }
        .contentShape(Rectangle())
    }
}

/// Lines LYRA's cards up with an imported picture: where the pocket lip is, where the cards stand, how wide they are.
struct FitDesignView: View {
    @State var design: HolderDesign
    @State private var holder = CardholderStore.shared
    @State private var none: DeckCard?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                CardholderView(selected: $none, previewDesign: design)
            }
            Section("Name") { TextField("Design name", text: $design.name) }
            Section {
                slider("Pocket lip", \.pocketLine, 0.12...0.9)
                slider("Top of the cards", \.cardTop, 0...0.8)
                slider("Top of the holder", \.backTop, 0...0.9)
                slider("Left edge of the cards", \.cardLeft, 0...0.6)
                slider("Right edge of the cards", \.cardRight, 0.3...1)
                Toggle("Hide cards in the photo", isOn: $design.hidesPhotographedCards)
                Toggle("Remove the photo's background", isOn: Binding(get: { design.removesBackground != false }, set: { design.removesBackground = $0 }))
            } header: { Text("Fit") } footer: {
                Text("Move the guides until the cards sit in the photo's pocket. Hiding the photo's cards fills behind them with the photo's own background and leather. Removing the background lifts the holder out of the photo on this device, so it sits on LYRA's page.")
            }
            Section { Button("Reset to standard proportions") { let a = design.geometry.aspect; design.geometry = .reference(aspect: a) } }
        }
        .navigationTitle("Fit design")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { holder.update(design); dismiss() } }
        }
    }

    private func slider(_ title: String, _ key: WritableKeyPath<HolderGeometry, Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline)
            Slider(value: Binding(get: { design.geometry[keyPath: key] },
                                  set: { design.geometry[keyPath: key] = $0; design.geometry = design.geometry.clamped() }), in: range)
                .accessibilityLabel(title)
        }
    }
}

/// Adds or edits a card. LYRA's own cards change colour, finish and visibility only. Payment card profiles take the
/// bank, network, type, nickname and last four digits: there is no field for a full number, CVV or PIN.
struct CardEditorView: View {
    let original: DeckCard?
    @State private var card: DeckCard
    @State private var holder = CardholderStore.shared
    @State private var pick: PhotosPickerItem?
    @State private var problem: String?
    @State private var notice: String?
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(card: DeckCard?) {
        original = card
        _card = State(initialValue: card ?? DeckCard(kind: .payment, title: "", colour: .noir, texture: .matte))
    }

    private func text(_ key: WritableKeyPath<DeckCard, String?>) -> Binding<String> {
        Binding(get: { card[keyPath: key] ?? "" }, set: { card[keyPath: key] = $0 })
    }

    var body: some View {
        Form {
            Section {
                DeckCardFace(card: card, width: 300).frame(height: 300 / HolderGeometry.cardAspect).frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear).accessibilityHidden(true)
            }
            if original == nil {
                Section("Type") {
                    Picker("Card type", selection: $card.kind) {
                        ForEach(DeckCard.Kind.addable, id: \.self) { Text($0.name).tag($0) }
                    }
                }
            }
            if !card.isBuiltIn {
                Section("Card") {
                    TextField("Nickname", text: $card.title)
                    TextField(card.isPayment ? "Bank" : (card.kind == .student ? "School" : "Issuer (optional)"), text: text(\.issuer))
                    if card.kind == .personal { TextField("Line under the name (optional)", text: $card.subtitle) }
                }
                if card.isPayment {
                    Section {
                        Picker("Network", selection: Binding(get: { card.network ?? .visa }, set: { card.network = $0 })) {
                            ForEach(CardNetwork.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        Picker("Card type", selection: Binding(get: { card.funding ?? .debit }, set: { card.funding = $0 })) {
                            ForEach(CardFunding.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        TextField("Last four digits", text: text(\.last4))
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    } header: { Text("Payment card profile") } footer: {
                        Text("Only the last four digits are kept. Never enter the full number, CVV or PIN. This profile can't make payments: use Apple Wallet to pay.")
                    }
                } else if card.kind != .personal {
                    Section {
                        TextField(card.kind == .student ? "Student number" : "Card number (optional)", text: text(\.identifier))
                    } footer: { Text("Shown only after \(DeviceAuth.biometryName). Don't store PINs or security codes.") }
                }
            }
            Section("Colour") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                    ForEach(CardColour.allCases, id: \.self) { c in
                        let (r, g, b) = c.rgb
                        Button { card.colour = c } label: {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(red: r, green: g, blue: b)).frame(height: 34)
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(card.colour == c ? Theme.accent : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain).accessibilityLabel(c.name + (card.colour == c ? ", selected" : ""))
                    }
                }
                .padding(.vertical, 4)
                if card.kind != .membership {
                    Picker("Finish", selection: Binding(get: { card.texture ?? .matte }, set: { card.texture = $0 })) {
                        ForEach(CardTexture.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
            }
            if !card.isBuiltIn {
                if let original {
                    Section {
                        PhotosPicker(selection: $pick, matching: .images) { Label(original.faceImage == nil ? "Use a picture" : "Change picture", systemImage: "photo") }
                        if card.faceImage != nil {
                            Button("Remove picture", role: .destructive) { problem = holder.setFace(nil, for: original.id); refresh() }
                        }
                    } header: { Text("Picture") } footer: {
                        Text("Numbers, dates, codes and barcodes in the picture are covered on this device before it's saved.")
                    }
                }
                Section {
                    TextField("Note (optional)", text: $card.note, axis: .vertical).lineLimit(3...6)
                } header: { Text("Private note") } footer: { Text("Shown only after \(DeviceAuth.biometryName). PINs and security codes are refused.") }
            } else {
                Section { Toggle("Show in the holder", isOn: Binding(get: { !card.hidden }, set: { card.hidden = !$0 })) }
            }
            if let original, !original.isBuiltIn {
                Section { Button("Delete card", role: .destructive) { confirmDelete = true } }
            }
        }
        .navigationTitle(original == nil ? "New card" : card.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(original == nil ? "Add" : "Save") {
                    problem = original == nil ? holder.add(card) : holder.update(card)
                    if problem == nil { dismiss() }
                }
            }
        }
        .onChange(of: pick) { _, item in
            guard let item, let id = original?.id else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                pick = nil
                problem = data == nil ? "That picture couldn't be opened." : holder.setFace(data, for: id)
                if problem == nil, holder.lastRedactions > 0 { notice = "Covered \(holder.lastRedactions) area\(holder.lastRedactions == 1 ? "" : "s") with numbers or codes." }
                refresh()
            }
        }
        .alert("Card", isPresented: .init(get: { problem != nil || notice != nil }, set: { if !$0 { problem = nil; notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? notice ?? "") }
        .confirmationDialog("Delete this card?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete card", role: .destructive) { if let id = original?.id { problem = holder.delete(id); if problem == nil { dismiss() } } }
        }
    }

    /// Picks up the saved picture while keeping unsaved edits.
    private func refresh() {
        guard let saved = holder.allCards.first(where: { $0.id == card.id }) else { return }
        card.faceImage = saved.faceImage
    }
}

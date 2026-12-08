import PackYourBagsCore
import SwiftUI

/// One trip's window: the outline on the left, the 3D view (or the weigh-in board, or the
/// checklist) in the middle, and the inspector on the right. The window structure follows
/// QDVC Response Letter's (a NavigationSplitView with no column-visibility binding and
/// right-hand toolbar items only), which avoids the sidebar glitch in QDVC Cursed Knowledge.
struct TripWindow: View {
    @Binding var document: TripDocument
    let fileURL: URL?
    @State private var ui = TripUIState()
    @Environment(\.newDocument) private var newDocument

    var body: some View {
        NavigationSplitView {
            SidebarView(trip: $document.trip, ui: ui)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 400)
        } detail: {
            DetailView(trip: $document.trip, ui: ui)
        }
        .inspector(isPresented: $ui.showInspector) {
            InspectorView(trip: $document.trip, ui: ui)
                .inspectorColumnWidth(min: 270, ideal: 310, max: 440)
        }
        .focusedSceneValue(\.tripUI, ui)
        .searchable(text: $ui.searchText, placement: .toolbar, prompt: "Where's my…?")
        .onSubmit(of: .search) {
            if let first = document.trip.search(ui.searchText).first {
                ui.reveal(first.objectID, in: document.trip)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("View", selection: $ui.mode) {
                    ForEach(TripUIState.Mode.allCases) { m in
                        Label(m.title, systemImage: m.symbol).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .help("Flatlay ⌘1, packed bags ⌘2, weigh-in ⌘3, or checklist ⌘4")

                AddObjectMenu(trip: $document.trip, ui: ui)

                Menu {
                    Button("Trip Details…") { ui.sheet = .tripDetails }
                    Button("Clothing for the Trip's Length…") { ui.sheet = .clothing }
                    Divider()
                    Button("New Trip From This") { newTripFromThis() }
                    Button("Return Trip…") { ui.sheet = .returnTrip }
                    Divider()
                    Button("Export Packing List (Markdown)…") {
                        PackingListExport.saveMarkdown(document.trip, suggestedName: exportName)
                    }
                    Button("Export Packing List (PDF)…") {
                        PackingListExport.savePDF(document.trip, suggestedName: exportName)
                    }
                } label: {
                    Label("Trip", systemImage: "ellipsis.circle")
                }
                .help("Trip details, new trips from this one, and export")

                Button {
                    ui.showInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help("Show or hide the inspector")
            }
        }
        .sheet(item: $ui.sheet) { sheet in
            switch sheet {
            case .tripDetails: TripDetailsSheet(trip: $document.trip)
            case .clothing: ClothingSheet(trip: $document.trip)
            case .returnTrip: ReturnTripSheet(trip: document.trip) { newTrip in
                newDocument(TripDocument(trip: newTrip))
            }
            }
        }
    }

    /// The trip's name, or the file's while the trip still has the default name.
    private var exportName: String {
        let name = document.trip.name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty || name == "New Trip", let url = fileURL { return url.deletingPathExtension().lastPathComponent }
        return name.isEmpty ? "Packing list" : name
    }

    private func newTripFromThis() {
        let copy = document.trip.copyForNewTrip(named: "\(exportName) (copy)")
        newDocument(TripDocument(trip: copy))
    }
}

struct DetailView: View {
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        switch ui.mode {
        case .flatlay, .packed: SceneScreen(trip: $trip, ui: ui)
        case .weighIn: WeighInBoard(trip: $trip, ui: ui)
        case .checklist: ChecklistView(trip: $trip, ui: ui)
        }
    }
}

/// The + menu: every kind in the catalogue, grouped. A new object goes into the selected bag
/// when it can (or the bag open in the packed view), and is selected so it can be named.
struct AddObjectMenu: View {
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        Menu {
            ForEach(ObjectCategory.allCases, id: \.self) { category in
                let kinds = ObjectKind.allCases.filter { $0.category == category }
                if category == .bags || category == .organisers {
                    Section(category.displayName) { buttons(kinds) }
                } else if !kinds.isEmpty {
                    Menu(category.displayName) { buttons(kinds) }
                }
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
        .help("Add a bag or an item to the trip")
    }

    @ViewBuilder
    private func buttons(_ kinds: [ObjectKind]) -> some View {
        ForEach(kinds, id: \.self) { kind in
            Button {
                add(kind)
            } label: {
                Label(kind.displayName, systemImage: kind.symbolName)
            }
        }
    }

    private func add(_ kind: ObjectKind) {
        var target = Location.unpacked
        for candidate in [ui.selection, ui.mode == .packed ? ui.focus : nil].compactMap({ $0 }) {
            if let o = trip.object(candidate), o.isBag {
                let probe = PackObject(kind: kind)
                var t = trip
                t.objects.append(probe)
                if t.canPlace(probe.id, at: .inside(candidate)).isAllowed {
                    target = .inside(candidate)
                    break
                }
            }
        }
        let id = trip.add(kind, at: target)
        ui.selection = id
        if ui.mode == .weighIn || ui.mode == .checklist { ui.mode = .packed }
        if case .inside(let bag) = target, ui.mode == .packed, ui.focus != bag, kind.level == .item {
            ui.show("Added to \(trip.object(bag)?.displayName ?? "the bag").")
        }
    }
}

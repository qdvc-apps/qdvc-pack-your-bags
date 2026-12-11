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
    @State private var clusterName = ""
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
        // At the top of the sidebar, placed by SwiftUI rather than as a header above the list
        // (a fixed header above a sidebar's list is what made another QDVC app's sidebar glitch).
        .searchable(text: $ui.searchText.guarded(), placement: .sidebar, prompt: "Where's my…?")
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

                Button {
                    ui.sheet = .addItem
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .help("Add bags and items to the trip (⇧⌘A)")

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
        .alert("New Cluster", isPresented: clusterPromptShown, presenting: ui.clusterDraft) { draft in
            TextField("Name", text: $clusterName, prompt: Text("Night things"))
            Button("Create") {
                let name = clusterName.trimmingCharacters(in: .whitespaces)
                let id = document.trip.addCluster(named: name.isEmpty ? "Cluster" : name, at: draft.location,
                                                  containing: draft.members)
                clusterName = ""
                ui.clusterDraft = nil
                ui.selection = id
            }
            Button("Cancel", role: .cancel) {
                clusterName = ""
                ui.clusterDraft = nil
            }
        } message: { draft in
            Text("A named group in \(document.trip.locationName(draft.location)). It gets its own platform in the 3D views.")
        }
        .sheet(item: $ui.sheet) { sheet in
            switch sheet {
            case .tripDetails: TripDetailsSheet(trip: $document.trip)
            case .clothing: ClothingSheet(trip: $document.trip)
            case .returnTrip: ReturnTripSheet(trip: document.trip) { newTrip in
                newDocument(TripDocument(trip: newTrip))
            }
            case .addItem: AddItemSheet(trip: $document.trip, ui: ui)
            }
        }
    }

    private var clusterPromptShown: Binding<Bool> {
        Binding(get: { ui.clusterDraft != nil }, set: { shown in
            if !shown { ui.clusterDraft = nil }
        })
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

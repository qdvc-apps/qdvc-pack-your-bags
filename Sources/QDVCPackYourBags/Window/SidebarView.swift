import PackYourBagsCore
import SwiftUI

struct OutlineNode: Identifiable, Hashable {
    let id: UUID
    var children: [OutlineNode]?
}

/// The trip as an outline: bags with their contents, what each traveller wears, and what
/// isn't packed yet. Rows can be dragged onto bags and section headers.
struct SidebarView: View {
    @Binding var trip: Trip
    @Bindable var ui: TripUIState

    var body: some View {
        List(selection: $ui.selection) {
            if !ui.searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                Section("Where's my…?") {
                    let results = trip.search(ui.searchText)
                    if results.isEmpty {
                        Text("Nothing called “\(ui.searchText)”").foregroundStyle(.secondary)
                    }
                    ForEach(results) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name)
                            Text(r.pathText).font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(r.objectID)
                    }
                }
            } else {
                Section {
                    OutlineGroup(nodes(trip.rootBags), children: \.children) { node in row(node.id) }
                } header: {
                    DropHeader(title: "Bags", target: nil, trip: $trip, ui: ui)
                }
                ForEach(trip.travellers) { t in
                    Section {
                        OutlineGroup(nodes(trip.worn(by: t.id)), children: \.children) { node in row(node.id) }
                    } header: {
                        DropHeader(title: "Worn by \(t.name)", target: .worn(t.id), trip: $trip, ui: ui)
                    }
                }
                Section {
                    OutlineGroup(nodes(trip.unpackedObjects.filter { $0.level != .bag1 }), children: \.children) { node in
                        row(node.id)
                    }
                } header: {
                    DropHeader(title: "Not packed yet", target: .unpacked, trip: $trip, ui: ui)
                }
            }
        }
        .listStyle(.sidebar)
        .onDeleteCommand {
            if let id = ui.selection { trip.remove(id) }
        }
        .onChange(of: ui.selection) { _, id in
            // Selecting something the packed view can't show opens the bags around it.
            guard let id, ui.mode == .packed,
                  LayoutEngine.packed(trip, focus: ui.focus).placement(for: id) == nil else { return }
            ui.reveal(id, in: trip)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarFooter(trip: trip, ui: ui)
        }
    }

    private func nodes(_ list: [PackObject]) -> [OutlineNode] {
        list.map { o in
            let kids = trip.children(of: o.id)
            return OutlineNode(id: o.id, children: kids.isEmpty ? nil : nodes(kids))
        }
    }

    @ViewBuilder
    private func row(_ id: UUID) -> some View {
        if let o = trip.object(id) {
            ObjectRow(object: o, trip: trip) {
                if let i = trip.index(of: id) { trip.objects[i].isPacked.toggle() }
            }
            .tag(id)
            .draggable(id.uuidString)
            .modifier(BagDropTarget(id: id, isBag: o.isBag, trip: $trip, ui: ui))
            .contextMenu { ObjectContextMenu(id: id, trip: $trip, ui: ui) }
        }
    }
}

/// Moves dragged rows (UUID strings) to a place, reporting why if it isn't allowed.
@MainActor
func dropObjects(_ items: [String], at target: Location, trip: Binding<Trip>, ui: TripUIState) -> Bool {
    var moved = false
    for item in items {
        guard let id = UUID(uuidString: item) else { continue }
        do {
            try trip.wrappedValue.move(id, to: target)
            moved = true
        } catch {
            ui.show(error.localizedDescription)
        }
    }
    return moved
}

struct BagDropTarget: ViewModifier {
    let id: UUID
    let isBag: Bool
    @Binding var trip: Trip
    let ui: TripUIState

    @ViewBuilder
    func body(content: Content) -> some View {
        if isBag {
            content.dropDestination(for: String.self) { items, _ in
                dropObjects(items, at: .inside(id), trip: $trip, ui: ui)
            }
        } else {
            content
        }
    }
}

struct DropHeader: View {
    let title: String
    let target: Location?
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        if let target {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .dropDestination(for: String.self) { items, _ in
                    dropObjects(items, at: target, trip: $trip, ui: ui)
                }
                .help("Drop things here")
        } else {
            Text(title)
        }
    }
}

struct ObjectRow: View {
    let object: PackObject
    let trip: Trip
    var togglePacked: () -> Void

    var body: some View {
        let unit = trip.settings.weightUnit
        HStack(spacing: 6) {
            Image(systemName: object.kind.symbolName)
                .foregroundStyle(iconColour)
                .frame(width: 18)
            Text(object.displayName).lineLimit(1)
            if object.quantity > 1 {
                Text("× \(object.quantity)").foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if object.level == .bag1 && trip.bagContainsAirTag(object.id) {
                Image(systemName: "airtag").foregroundStyle(.secondary).help("An AirTag is inside")
            }
            if object.packLast {
                Image(systemName: "clock").foregroundStyle(.orange).help("Pack last")
            }
            Text(WeightFormat.string(grams: object.isBag ? trip.forecastGrams(object.id) : object.ownWeightGrams,
                                     unit: unit, alwaysLarge: object.level == .bag1))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Button(action: togglePacked) {
                Image(systemName: object.isPacked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(object.isPacked ? Theme.ok : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(object.isPacked ? "Packed" : "Not ticked off yet")
        }
    }

    private var iconColour: Color {
        if let owner = trip.traveller(object.ownerID) { return TravellerPalette.color(owner.colourIndex) }
        return Hex.color(Hex.shade(object.options.colourHex ?? object.kind.colourHex, 0.7))
    }
}

struct ObjectContextMenu: View {
    let id: UUID
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        if let o = trip.object(id) {
            if o.isBag {
                Button("Open in Packed View") { ui.open(id, in: trip) }
            }
            Button("Show in 3D") {
                if ui.mode == .weighIn || ui.mode == .checklist { ui.mode = .packed }
                ui.reveal(id, in: trip)
            }
            Menu("Move To") {
                ForEach(trip.destinations(for: id), id: \.self) { place in
                    Button(trip.locationName(place)) {
                        _ = dropObjects([id.uuidString], at: place, trip: $trip, ui: ui)
                    }
                    .disabled(place == o.location)
                }
            }
            Button(o.isPacked ? "Untick" : "Tick Off as Packed") {
                if let i = trip.index(of: id) { trip.objects[i].isPacked.toggle() }
            }
            Divider()
            Button("Duplicate") {
                if let copy = trip.duplicate(id) { ui.selection = copy }
            }
            Button("Delete", role: .destructive) {
                trip.remove(id)
            }
        }
    }
}

struct SidebarFooter: View {
    let trip: Trip
    let ui: TripUIState

    var body: some View {
        let items = trip.objects.filter { !$0.isBag }
        let packed = items.filter(\.isPacked).count
        let issues = trip.checks().filter { $0.severity >= .warning }.count
        VStack(alignment: .leading, spacing: 6) {
            if !items.isEmpty {
                ProgressView(value: Double(packed), total: Double(max(items.count, 1))) {
                    Text("\(packed) of \(items.count) ticked off").font(.caption)
                }
                .tint(Theme.ok)
            }
            Button {
                ui.mode = .checklist
            } label: {
                Label(issues == 0 ? "No problems found" : "\(issues) thing\(issues == 1 ? "" : "s") to check",
                      systemImage: issues == 0 ? "checkmark.seal" : "exclamationmark.triangle")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(issues == 0 ? Color.secondary : Color.orange)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

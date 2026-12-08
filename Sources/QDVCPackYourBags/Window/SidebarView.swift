import PackYourBagsCore
import SwiftUI

struct OutlineNode: Identifiable, Hashable {
    let id: UUID
    var isCluster = false
    var children: [OutlineNode]?
}

/// The trip as an outline: bags with their contents (and named clusters), what each traveller
/// wears, and what isn't packed yet. Rows can be dragged onto bags, clusters and section headers.
/// Selecting something anywhere (here or in the 3D view) unfolds the rows around it and scrolls
/// it into view.
struct SidebarView: View {
    @Binding var trip: Trip
    @Bindable var ui: TripUIState

    var body: some View {
        ScrollViewReader { proxy in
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
                        ForEach(trip.rootBags.map(objectNode)) { node in
                            OutlineBranch(node: node, trip: $trip, ui: ui)
                        }
                    } header: {
                        DropHeader(title: "Bags", target: nil, trip: $trip, ui: ui)
                    }
                    ForEach(trip.travellers) { t in
                        Section {
                            ForEach(placeNodes(.worn(t.id))) { node in
                                OutlineBranch(node: node, trip: $trip, ui: ui)
                            }
                        } header: {
                            DropHeader(title: "Worn by \(t.name)", target: .worn(t.id), trip: $trip, ui: ui)
                        }
                    }
                    Section {
                        ForEach(placeNodes(.unpacked)) { node in
                            OutlineBranch(node: node, trip: $trip, ui: ui)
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
                guard let id else { return }
                ui.unfold(around: id, in: trip)
                DispatchQueue.main.async { proxy.scrollTo(id) }
                // Selecting something the packed view can't show opens the bags around it.
                guard trip.object(id) != nil, ui.mode == .packed,
                      LayoutEngine.packed(trip, focus: ui.focus).placement(for: id) == nil else { return }
                ui.reveal(id, in: trip)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarFooter(trip: trip, ui: ui)
        }
    }

    private func objectNode(_ o: PackObject) -> OutlineNode {
        let kids = placeNodes(.inside(o.id))
        return OutlineNode(id: o.id, children: kids.isEmpty ? nil : kids)
    }

    /// A place's named clusters (with what's in them), then everything else there.
    private func placeNodes(_ location: Location) -> [OutlineNode] {
        func shown(_ o: PackObject) -> Bool { !(location == .unpacked && o.level == .bag1) }
        let clusters = trip.clusters(at: location).map { c in
            let members = trip.members(ofCluster: c.id).filter(shown).map(objectNode)
            return OutlineNode(id: c.id, isCluster: true, children: members.isEmpty ? nil : members)
        }
        return clusters + trip.unclustered(at: location).filter(shown).map(objectNode)
    }
}

/// One row with, if it has any, its contents in a disclosure group that the person can fold.
struct OutlineBranch: View {
    let node: OutlineNode
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        if let kids = node.children, !kids.isEmpty {
            DisclosureGroup(isExpanded: expanded) {
                ForEach(kids) { kid in OutlineBranch(node: kid, trip: $trip, ui: ui) }
            } label: {
                OutlineRow(node: node, trip: $trip, ui: ui)
            }
        } else {
            OutlineRow(node: node, trip: $trip, ui: ui)
        }
    }

    private var expanded: Binding<Bool> {
        Binding(get: { !ui.collapsed.contains(node.id) }, set: { open in
            if open {
                ui.collapsed.remove(node.id)
            } else {
                ui.collapsed.insert(node.id)
            }
        })
    }
}

struct OutlineRow: View {
    let node: OutlineNode
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        if node.isCluster, let c = trip.cluster(node.id) {
            HStack(spacing: 6) {
                Image(systemName: "square.dashed.inset.filled")
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(c.displayName).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(trip.members(ofCluster: c.id).count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .tag(c.id)
            .id(c.id)
            .dropDestination(for: String.self) { items, _ in
                dropObjects(items, at: c.location, cluster: c.id, trip: $trip, ui: ui)
            }
            .contextMenu {
                Button("Remove Cluster (Keep Its Things)") {
                    if ui.selection == c.id { ui.selection = nil }
                    trip.removeCluster(c.id)
                }
            }
            .help("A cluster: a named group of things, shown together in the 3D views")
        } else if let o = trip.object(node.id) {
            let id = o.id
            ObjectRow(object: o, trip: trip) {
                if let i = trip.index(of: id) { trip.objects[i].isPacked.toggle() }
            }
            .tag(id)
            .id(id)
            .draggable(id.uuidString)
            .modifier(BagDropTarget(id: id, isBag: o.isBag, trip: $trip, ui: ui))
            .contextMenu { ObjectContextMenu(id: id, trip: $trip, ui: ui) }
        }
    }
}

/// Moves dragged rows (UUID strings) to a place (and a cluster there), reporting why if it isn't allowed.
@MainActor
func dropObjects(_ items: [String], at target: Location, cluster: UUID? = nil, trip: Binding<Trip>,
                 ui: TripUIState) -> Bool {
    var moved = false
    for item in items {
        guard let id = UUID(uuidString: item) else { continue }
        do {
            try trip.wrappedValue.move(id, to: target, cluster: cluster)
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
            if !(o.level == .bag1 && o.location == .unpacked) {
                Menu("Cluster") {
                    let here = trip.clusters(at: o.location)
                    ForEach(here) { c in
                        Button("Put in “\(c.displayName)”") { try? trip.assign(id, toCluster: c.id) }
                            .disabled(trip.clusterID(of: o) == c.id)
                    }
                    if let current = trip.cluster(trip.clusterID(of: o)) {
                        Button("Take Out of “\(current.displayName)”") { try? trip.assign(id, toCluster: nil) }
                    }
                    if !here.isEmpty { Divider() }
                    Button("New Cluster With This…") { ui.newCluster(with: id, in: trip) }
                }
            }
            if o.isBag {
                Button("New Cluster Inside…") { ui.newCluster(with: id, in: trip, inside: true) }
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

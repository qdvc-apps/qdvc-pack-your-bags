import PackYourBagsCore
import SwiftUI

struct OutlineNode: Identifiable, Hashable {
    let id: UUID
    var isCluster = false
    var children: [OutlineNode]?
}

/// The trip as an outline: bags with their contents (and named clusters), what each traveller
/// wears, and what isn't packed yet. Rows (things and clusters) can be dragged onto bags, clusters
/// and section headers. Selecting something anywhere (here or in the 3D view) unfolds the rows
/// around it and scrolls it into view. Right-clicking a row shows its menu; double-clicking a
/// Level 1 bag in the flatlay zooms the 3D view to its mat.
struct SidebarView: View {
    @Binding var trip: Trip
    @Bindable var ui: TripUIState

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: $ui.selection) {
                if ui.packedFilter != .all && !trip.objects.contains(where: { ui.packedFilter.matches($0) }) {
                    Text(ui.packedFilter == .notPacked ? "Everything's ticked off." : "Nothing's ticked off yet.")
                        .foregroundStyle(.secondary)
                }
                if !ui.searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section("Where's my…?") {
                        let results = trip.search(ui.searchText).filter { r in
                            trip.object(r.objectID).map { ui.packedFilter.matches($0) } ?? true
                        }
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
                        ForEach(trip.rootBags.filter(shown).map(objectNode)) { node in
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
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let id = ids.first {
                    if trip.isCluster(id) {
                        ClusterContextMenu(id: id, trip: $trip, ui: ui)
                    } else {
                        ObjectContextMenu(id: id, trip: $trip, ui: ui)
                    }
                }
            } primaryAction: { ids in
                guard let id = ids.first, let o = trip.object(id), o.level == .bag1, ui.mode == .flatlay else { return }
                ui.zoomToMat(of: id)
            }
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
            .onChange(of: ui.sidebarRevealRequest) { _, _ in
                guard let id = ui.sidebarTarget else { return }
                DispatchQueue.main.async {
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarFooter(trip: trip, ui: ui)
        }
    }

    /// Whether the packed filter leaves an object in the outline.
    private func shown(_ o: PackObject) -> Bool { ui.packedFilter.shows(o, in: trip) }

    private func objectNode(_ o: PackObject) -> OutlineNode {
        let kids = placeNodes(.inside(o.id))
        return OutlineNode(id: o.id, children: kids.isEmpty ? nil : kids)
    }

    /// A place's named clusters (with what's in them), then everything else there, as the packed
    /// filter leaves them.
    private func placeNodes(_ location: Location) -> [OutlineNode] {
        func listed(_ o: PackObject) -> Bool { !(location == .unpacked && o.level == .bag1) && shown(o) }
        let clusters = trip.clusters(at: location).compactMap { c -> OutlineNode? in
            let members = trip.members(ofCluster: c.id).filter(listed).map(objectNode)
            if members.isEmpty && ui.packedFilter != .all { return nil }
            return OutlineNode(id: c.id, isCluster: true, children: members.isEmpty ? nil : members)
        }
        return clusters + trip.unclustered(at: location).filter(listed).map(objectNode)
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
            .background(FlashHighlight(isOn: ui.flashing == c.id))
            .tag(c.id)
            .id(c.id)
            .draggable(clusterDragPrefix + c.id.uuidString)
            .dropDestination(for: String.self) { items, _ in
                dropObjects(items, at: c.location, cluster: c.id, trip: $trip, ui: ui)
            }
            .help("A cluster: a named group of things, shown together in the 3D views. Drag it to move it with everything in it.")
        } else if let o = trip.object(node.id) {
            let id = o.id
            ObjectRow(object: o, trip: trip) {
                if let i = trip.index(of: id) { trip.objects[i].isPacked.toggle() }
            }
            .background(FlashHighlight(isOn: ui.flashing == id))
            .tag(id)
            .id(id)
            .draggable(id.uuidString)
            .modifier(BagDropTarget(id: id, isBag: o.isBag, trip: $trip, ui: ui))
        }
    }
}

/// What a dragged cluster row carries: this, then the cluster's ID.
let clusterDragPrefix = "cluster:"

/// A row's flash when "Show in Sidebar" finds it.
struct FlashHighlight: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(Color.accentColor.opacity(isOn ? 0.35 : 0))
            .padding(.horizontal, -4)
            .padding(.vertical, -2)
            .animation(.easeOut(duration: 0.5), value: isOn)
            .allowsHitTesting(false)
    }
}

/// Moves dragged rows (things' UUID strings, or clusters') to a place (and a cluster there),
/// reporting why if it isn't allowed. A cluster moves with everything in it.
@MainActor
func dropObjects(_ items: [String], at target: Location, cluster: UUID? = nil, trip: Binding<Trip>,
                 ui: TripUIState) -> Bool {
    var moved = false
    for item in items {
        if item.hasPrefix(clusterDragPrefix) {
            guard let clusterID = UUID(uuidString: String(item.dropFirst(clusterDragPrefix.count))),
                  clusterID != cluster else { continue }
            do {
                try trip.wrappedValue.moveCluster(clusterID, to: target)
                moved = true
            } catch {
                ui.show(error.localizedDescription)
            }
            continue
        }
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

/// Where a menu was opened: the sidebar offers "Show in 3D", the 3D view "Show in Sidebar".
enum MenuOrigin {
    case sidebar, scene
}

struct ObjectContextMenu: View {
    let id: UUID
    @Binding var trip: Trip
    let ui: TripUIState
    var origin: MenuOrigin = .sidebar

    var body: some View {
        if let o = trip.object(id) {
            if o.isBag {
                Button("Open in Packed View") { ui.open(id, in: trip) }
            }
            switch origin {
            case .sidebar:
                Button("Show in 3D") {
                    if ui.mode == .weighIn || ui.mode == .checklist { ui.mode = .packed }
                    ui.reveal(id, in: trip)
                }
            case .scene:
                Button("Show in Sidebar") { ui.revealInSidebar(id, in: trip) }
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
            ReplaceMenu(id: id, trip: $trip, ui: ui)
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

/// "Replace With": the kinds this object could become, keeping what's inside it and where it is.
/// Bags list bags of their level; items list other items, by category.
struct ReplaceMenu: View {
    let id: UUID
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        let kinds = trip.replacementKinds(for: id)
        if let o = trip.object(id), !kinds.isEmpty {
            Menu("Replace With") {
                if o.isBag {
                    ForEach(kinds, id: \.self) { kind in
                        Button(kind.displayName) { replace(with: kind) }
                    }
                } else {
                    ForEach(ObjectCategory.allCases.filter { cat in kinds.contains { $0.category == cat } }, id: \.self) { cat in
                        Menu(cat.displayName) {
                            ForEach(kinds.filter { $0.category == cat }, id: \.self) { kind in
                                Button(kind.displayName) { replace(with: kind) }
                            }
                        }
                    }
                }
            }
            .help("Swap this for another kind of thing; what's inside it stays")
        }
    }

    private func replace(with kind: ObjectKind) {
        do {
            try trip.replace(id, with: kind)
        } catch {
            ui.show(error.localizedDescription)
        }
    }
}

/// A named cluster's menu: move it (with everything in it) or remove it.
struct ClusterContextMenu: View {
    let id: UUID
    @Binding var trip: Trip
    let ui: TripUIState
    var origin: MenuOrigin = .sidebar

    var body: some View {
        if let c = trip.cluster(id) {
            if origin == .scene {
                Button("Show in Sidebar") { ui.revealInSidebar(id, in: trip) }
            }
            let places = trip.destinations(forCluster: id)
            Menu("Move To") {
                ForEach(places, id: \.self) { place in
                    Button(trip.locationName(place)) {
                        do {
                            try trip.moveCluster(id, to: place)
                        } catch {
                            ui.show(error.localizedDescription)
                        }
                    }
                }
            }
            .disabled(places.isEmpty)
            Divider()
            Button("Remove Cluster (Keep Its Things)") {
                if ui.selection == c.id { ui.selection = nil }
                trip.removeCluster(c.id)
            }
        }
    }
}

struct SidebarFooter: View {
    let trip: Trip
    @Bindable var ui: TripUIState

    var body: some View {
        let items = trip.objects.filter { !$0.isBag }
        let packed = items.filter(\.isPacked).count
        let issues = trip.checks().filter { $0.severity >= .warning }.count
        VStack(alignment: .leading, spacing: 6) {
            Picker("Show", selection: $ui.packedFilter.guarded()) {
                ForEach(PackedFilter.allCases) { f in Text(f.title).tag(f) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .help("Show everything, or only what is or isn't ticked off as packed")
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
        // Opaque, so the rows scrolling under it don't show through its text.
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

import PackYourBagsCore
import SwiftUI

/// The selected object, or the trip when nothing is selected. Bindings are passed explicitly
/// (inspectors are hosted separately, so `@Environment` models aren't reliable there).
struct InspectorView: View {
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        if let id = ui.selection, let object = $trip.object(id) {
            ObjectInspector(trip: $trip, object: object, ui: ui)
                .id(id)
        } else if let id = ui.selection, trip.isCluster(id) {
            ClusterInspector(trip: $trip, clusterID: id, ui: ui)
                .id(id)
        } else {
            TripSummaryInspector(trip: $trip, ui: ui)
        }
    }
}

struct ObjectInspector: View {
    @Binding var trip: Trip
    @Binding var object: PackObject
    let ui: TripUIState

    var body: some View {
        let unit = trip.settings.weightUnit
        Form {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: object.kind.symbolName)
                        .font(.title2)
                        .foregroundStyle(Hex.color(Hex.shade(object.options.colourHex ?? object.kind.colourHex, 0.7)))
                    VStack(alignment: .leading) {
                        Text(object.displayName).font(.headline)
                        Text(levelText).font(.caption).foregroundStyle(.secondary)
                    }
                }
                CommitTextField(title: "Name", text: $object.name, prompt: object.kind.displayName)
                if object.level == .item {
                    Stepper(value: $object.quantity.guarded(), in: 1...99) {
                        Text("Quantity: \(object.quantity)")
                    }
                }
                if !trip.travellers.isEmpty {
                    Picker("Owner", selection: $object.ownerID.guarded()) {
                        Text("Shared").tag(UUID?.none)
                        ForEach(trip.travellers) { t in Text(t.name).tag(Optional(t.id)) }
                    }
                }
                Picker("Where", selection: locationBinding) {
                    ForEach(trip.destinations(for: object.id), id: \.self) { place in
                        Text(trip.locationName(place)).tag(place)
                    }
                }
                if !(object.level == .bag1 && object.location == .unpacked) {
                    HStack {
                        Picker("Cluster", selection: clusterBinding) {
                            Text("None").tag(UUID?.none)
                            ForEach(trip.clusters(at: object.location)) { c in
                                Text(c.displayName).tag(Optional(c.id))
                            }
                        }
                        Button {
                            ui.newCluster(with: object.id, in: trip)
                        } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(.borderless)
                        .help("Make a new cluster with this in it")
                    }
                }
                Text(trip.pathText(of: object.id)).font(.caption).foregroundStyle(.secondary)
                Toggle("Ticked off as packed", isOn: $object.isPacked.guarded())
                Toggle("Pack last", isOn: $object.packLast.guarded())
                    .help("For things you use until you leave, like a toothbrush or a phone charger")
            }

            Section("Weight") {
                WeightField(title: object.quantity > 1 ? "Each" : "Weight", grams: $object.weightGrams, unit: unit,
                            placeholderGrams: object.kind.defaultWeightGrams(object.options))
                if object.weightGrams != nil {
                    Toggle("Weighed on a scale", isOn: $object.weightWasWeighed.guarded())
                } else {
                    Text("Estimated. Type a weight, or weigh it on a kitchen scale, for better forecasts.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if object.quantity > 1 {
                    LabeledContent("All \(object.quantity)", value: WeightFormat.string(grams: object.ownWeightGrams, unit: unit))
                }
                if object.isBag {
                    LabeledContent("With contents",
                                   value: WeightFormat.string(grams: trip.forecastGrams(object.id), unit: unit,
                                                              alwaysLarge: true))
                }
            }

            OptionsSection(trip: $trip, object: $object)

            if object.level == .bag1 {
                BagSection(trip: $trip, bagID: object.id, ui: ui)
            }

            Section("Notes") {
                CommitTextField(title: "Notes", text: $object.notes, prompt: "Anything to remember", vertical: true)
            }

            Section {
                if object.isBag {
                    Button("Open in Packed View") { ui.open(object.id, in: trip) }
                }
                Button("Duplicate") {
                    if let copy = trip.duplicate(object.id) { ui.selection = copy }
                }
                Button("Delete", role: .destructive) {
                    let id = object.id
                    ui.selection = nil
                    trip.remove(id)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var levelText: String {
        switch object.level {
        case .bag1: return "Level 1 bag · \(object.kind.displayName)"
        case .bag2: return "Level 2 bag · \(object.kind.displayName)"
        case .item: return object.kind.displayName
        }
    }

    private var clusterBinding: Binding<UUID?> {
        Binding(get: { trip.clusterID(of: object) }, set: { new in
            guard new != trip.clusterID(of: object) else { return }
            do {
                try trip.assign(object.id, toCluster: new)
            } catch {
                ui.show(error.localizedDescription)
            }
        })
    }

    private var locationBinding: Binding<Location> {
        Binding(get: { object.location }, set: { new in
            guard new != object.location else { return }
            do {
                try trip.move(object.id, to: new)
            } catch {
                ui.show(error.localizedDescription)
            }
        })
    }
}

/// The options only some kinds have.
struct OptionsSection: View {
    @Binding var trip: Trip
    @Binding var object: PackObject

    var body: some View {
        let kind = object.kind
        if kind.hasPlug || kind == .plugAdapter || kind == .suitcase || kind == .outerwear || kind.isSpareLithiumBattery
            || kind.isLiquid || object.isBag || kind.colourLabel != nil || kind == .wiredEarphones || kind == .towel
            || kind.supportsPattern {
            Section("Details") {
                if kind.hasPlug {
                    Picker("Plug", selection: $object.options.plugType.guarded()) {
                        Text("Not set").tag(PlugType?.none)
                        ForEach(PlugType.allCases, id: \.self) { p in Text(p.displayName).tag(Optional(p)) }
                    }
                }
                if kind == .plugAdapter {
                    Picker("Takes", selection: $object.options.adapterFrom.guarded()) {
                        Text("Not set").tag(PlugType?.none)
                        ForEach(PlugType.allCases, id: \.self) { p in Text(p.displayName + " plugs").tag(Optional(p)) }
                    }
                    Picker("Fits", selection: $object.options.adapterTo.guarded()) {
                        Text("Not set").tag(SocketType?.none)
                        ForEach(SocketType.allCases, id: \.self) { s in Text(s.displayName + " sockets").tag(Optional(s)) }
                    }
                }
                if kind == .suitcase {
                    Picker("Size", selection: Binding($object.options.suitcaseSize, default: .medium)) {
                        ForEach(SuitcaseSize.allCases, id: \.self) { s in
                            Text("\(s.displayName) (\(s.dimensions.description))").tag(s)
                        }
                    }
                }
                if kind == .outerwear {
                    Picker("Kind", selection: Binding($object.options.outerwear, default: .jacket)) {
                        ForEach(Outerwear.allCases, id: \.self) { o in Text(o.displayName).tag(o) }
                    }
                }
                if kind == .wiredEarphones {
                    Picker("Plug", selection: Binding($object.options.earphoneConnector, default: .jack35)) {
                        ForEach(EarphoneConnector.allCases, id: \.self) { c in Text(c.displayName).tag(c) }
                    }
                }
                if kind == .towel {
                    Picker("Size", selection: Binding($object.options.towelSize, default: .medium)) {
                        ForEach(TowelSize.allCases, id: \.self) { t in Text(t.displayName).tag(t) }
                    }
                }
                if kind.supportsPattern {
                    Picker("Pattern", selection: Binding($object.options.pattern, default: .plain)) {
                        ForEach(ClothPattern.allCases, id: \.self) { p in Text(p.displayName).tag(p) }
                    }
                }
                if kind.supportsStripes {
                    Toggle("Stripes", isOn: stripesBinding)
                    if object.options.stripeColourHex != nil {
                        ColorPicker("Stripe colour", selection: stripeColourBinding, supportsOpacity: false)
                    }
                }
                if kind.isSpareLithiumBattery {
                    OptionalIntField(title: "Capacity", value: $object.options.capacityMilliampHours, suffix: "mAh")
                    if let wh = object.options.wattHours {
                        Text("About \(Int(wh.rounded())) Wh (at 3.7 V)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if kind.isLiquid {
                    OptionalIntField(title: "Volume", value: $object.options.volumeMillilitres, suffix: "ml")
                }
                if let label = kind.colourLabel {
                    HStack {
                        ColorPicker(label, selection: colourBinding, supportsOpacity: false)
                        if object.options.colourHex != nil && kind != .other {
                            Button("Reset") { object.options.colourHex = nil }
                                .buttonStyle(.link)
                                .font(.caption)
                        }
                    }
                }
                if object.isBag || kind == .other {
                    DimensionsEditor(object: $object)
                }
            }
        }
    }

    /// Stripes on: white ones to start with, in the pouch's colour and white.
    private var stripesBinding: Binding<Bool> {
        Binding(get: { object.options.stripeColourHex != nil }, set: { on in
            guard on != (object.options.stripeColourHex != nil) else { return }
            object.options.stripeColourHex = on ? "#FFFFFF" : nil
        })
    }

    private var stripeColourBinding: Binding<Color> {
        Binding(get: { Hex.color(object.options.stripeColourHex ?? "#FFFFFF") }, set: { new in
            let hex = Hex.string(from: new)
            if hex != object.options.stripeColourHex { object.options.stripeColourHex = hex }
        })
    }

    private var colourBinding: Binding<Color> {
        Binding(get: { Hex.color(object.options.colourHex ?? object.kind.colourHex) }, set: { new in
            let hex = Hex.string(from: new)
            if hex != object.options.colourHex { object.options.colourHex = hex }
        })
    }
}

struct DimensionsEditor: View {
    @Binding var object: PackObject

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(object.isBag && object.level == .bag1 ? "Size (width × depth × height)" : "Size (width × depth × thickness)")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                OptionalDoubleField(title: "W", value: side(\.width))
                OptionalDoubleField(title: "D", value: side(\.depth))
                OptionalDoubleField(title: "H", value: side(\.height))
            }
            if object.options.dimensionsCm != nil {
                Button("Use the Standard Size") { object.options.dimensionsCm = nil }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
    }

    private func side(_ path: WritableKeyPath<Dimensions, Double>) -> Binding<Double?> {
        Binding(get: { object.dimensions[keyPath: path] }, set: { new in
            guard let new else { return }
            var d = object.dimensions
            d[keyPath: path] = new
            if d != object.options.dimensionsCm { object.options.dimensionsCm = d }
        })
    }
}

/// Allowances and the weigh-in for a Level 1 bag.
struct BagSection: View {
    @Binding var trip: Trip
    let bagID: UUID
    let ui: TripUIState

    var body: some View {
        let unit = trip.settings.weightUnit
        Section("Travels as") {
            if trip.luggageClassComesFromAllowance(bagID) {
                LabeledContent("Travels as", value: "\(trip.luggageClass(ofBag: bagID).displayName) (from its allowance)")
            } else {
                Picker("Travels as", selection: luggageBinding) {
                    ForEach(LuggageClass.allCases, id: \.self) { c in Text(c.displayName).tag(c) }
                }
                .pickerStyle(.segmented)
                Text("The flatlay groups bags as checked or cabin luggage. Matching an allowance decides it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        Section("Airline allowance") {
            if trip.allowances.isEmpty {
                Text("Add the airline's allowances in Trip Details, then match this bag to one.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Trip Details…") { ui.sheet = .tripDetails }
            } else {
                ForEach(groups, id: \.flightID) { group in
                    Picker(group.title, selection: allowanceBinding(for: group.flightID)) {
                        Text("None").tag(UUID?.none)
                        ForEach(trip.allowances.filter { $0.flightID == group.flightID }) { a in
                            Text(allowanceText(a, unit: unit)).tag(Optional(a.id))
                        }
                    }
                }
            }
            if let limit = trip.weightLimitGrams(bagID) {
                LabeledContent("Limit", value: WeightFormat.string(grams: limit, unit: unit, alwaysLarge: true))
            }
            LabeledContent("Now (estimated)",
                           value: WeightFormat.string(grams: trip.estimatedCurrentGrams(bagID), unit: unit, alwaysLarge: true))
            if let last = trip.latestWeighIn(for: bagID) {
                LabeledContent("Last weighed", value: WeightFormat.string(grams: last.grams, unit: unit, alwaysLarge: true))
            }
            if trip.bagContainsAirTag(bagID) {
                Label("An AirTag is inside", systemImage: "airtag")
            }
            Button("Weigh-in…") {
                ui.selection = bagID
                ui.mode = .weighIn
            }
        }
    }

    private var luggageBinding: Binding<LuggageClass> {
        Binding(get: { trip.luggageClass(ofBag: bagID) }, set: { new in
            guard let i = trip.index(of: bagID), trip.objects[i].options.luggageClass != new else { return }
            trip.objects[i].options.luggageClass = new
        })
    }

    private struct FlightGroup {
        let flightID: UUID?
        let title: String
    }

    private var groups: [FlightGroup] {
        var out: [FlightGroup] = []
        if trip.allowances.contains(where: { $0.flightID == nil }) {
            out.append(FlightGroup(flightID: nil, title: trip.flights.isEmpty ? "Allowance" : "All flights"))
        }
        for f in trip.flights where trip.allowances.contains(where: { $0.flightID == f.id }) {
            out.append(FlightGroup(flightID: f.id, title: f.displayName))
        }
        return out
    }

    private func allowanceBinding(for flightID: UUID?) -> Binding<UUID?> {
        Binding(get: {
            trip.object(bagID)?.allowanceIDs.first { trip.allowance($0)?.flightID == flightID }
        }, set: { new in
            let current = trip.object(bagID)?.allowanceIDs.first { trip.allowance($0)?.flightID == flightID }
            if new != current { trip.match(bag: bagID, flight: flightID, to: new) }
        })
    }

    private func allowanceText(_ a: BagAllowance, unit: WeightUnit) -> String {
        var s = a.name
        if let g = a.maxWeightGrams { s += " · " + WeightFormat.string(grams: g, unit: unit, alwaysLarge: true) }
        if let t = trip.traveller(a.travellerID) { s += " · \(t.name)" }
        return s
    }
}

/// A named cluster: its name, what's in it, and removing it.
struct ClusterInspector: View {
    @Binding var trip: Trip
    let clusterID: UUID
    let ui: TripUIState

    var body: some View {
        if let c = trip.cluster(clusterID) {
            let unit = trip.settings.weightUnit
            let members = trip.members(ofCluster: c.id)
            Form {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "square.dashed.inset.filled")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading) {
                            Text(c.displayName).font(.headline)
                            Text("Cluster in \(trip.locationName(c.location))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    CommitTextField(title: "Name", text: nameBinding, prompt: "Cluster")
                    Picker("Where", selection: placeBinding) {
                        ForEach([c.location] + trip.destinations(forCluster: c.id), id: \.self) { place in
                            Text(trip.locationName(place)).tag(place)
                        }
                    }
                    .help("Move the cluster, with everything in it")
                }
                Section("In this cluster") {
                    if members.isEmpty {
                        Text("Nothing yet. Drag things onto it in the sidebar or the 3D view.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(members) { o in
                        Button {
                            ui.selection = o.id
                        } label: {
                            LabeledContent(o.displayName, value: WeightFormat.string(grams: grams(o), unit: unit))
                        }
                        .buttonStyle(.plain)
                    }
                    if members.count > 1 {
                        LabeledContent("Together",
                                       value: WeightFormat.string(grams: members.reduce(0) { $0 + grams($1) }, unit: unit))
                    }
                }
                Section {
                    Button("Remove Cluster", role: .destructive) {
                        ui.selection = nil
                        trip.removeCluster(c.id)
                    }
                    Text("The things in it stay where they are.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }

    private func grams(_ o: PackObject) -> Int { o.isBag ? trip.forecastGrams(o.id) : o.ownWeightGrams }

    private var nameBinding: Binding<String> {
        Binding(get: { trip.cluster(clusterID)?.name ?? "" }, set: { trip.renameCluster(clusterID, to: $0) })
    }

    /// Where the cluster is; choosing another place moves it with everything in it.
    private var placeBinding: Binding<Location> {
        Binding(get: { trip.cluster(clusterID)?.location ?? .unpacked }, set: { place in
            guard place != trip.cluster(clusterID)?.location else { return }
            do {
                try trip.moveCluster(clusterID, to: place)
            } catch {
                ui.show(error.localizedDescription)
            }
        })
    }
}

/// With nothing selected: the trip at a glance.
struct TripSummaryInspector: View {
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        let unit = trip.settings.weightUnit
        Form {
            Section("Trip") {
                CommitTextField(title: "Name", text: $trip.name)
                if let s = trip.startDate {
                    LabeledContent("Dates", value: dateText(s, trip.endDate))
                }
                if let n = trip.nights {
                    LabeledContent("Nights", value: "\(n)")
                }
                let places = trip.destinations.compactMap { Countries.named($0)?.name }
                if !places.isEmpty {
                    LabeledContent("Going to", value: places.joined(separator: ", "))
                }
                if !trip.travellers.isEmpty {
                    LabeledContent("Travellers", value: trip.travellers.map(\.name).joined(separator: ", "))
                }
                Button("Trip Details…") { ui.sheet = .tripDetails }
            }
            Section("Bags") {
                if trip.rootBags.isEmpty {
                    Text("No bags yet.").foregroundStyle(.secondary)
                }
                ForEach(trip.rootBags) { bag in
                    Button {
                        ui.selection = bag.id
                    } label: {
                        LabeledContent(bag.displayName,
                                       value: WeightFormat.string(grams: trip.estimatedCurrentGrams(bag.id), unit: unit,
                                                                  alwaysLarge: true))
                    }
                    .buttonStyle(.plain)
                }
            }
            Section("Helpers") {
                Button("Clothing for the Trip's Length…") { ui.sheet = .clothing }
                    .disabled(trip.nights == nil)
                if trip.nights == nil {
                    Text("Set the trip's dates to get suggestions.").font(.caption).foregroundStyle(.secondary)
                }
                if trip.objects.isEmpty {
                    Button("Add a Starter Set") { trip.addStarterSet() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func dateText(_ start: Date, _ end: Date?) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        return end.map { "\(f.string(from: start)) – \(f.string(from: $0))" } ?? f.string(from: start)
    }
}

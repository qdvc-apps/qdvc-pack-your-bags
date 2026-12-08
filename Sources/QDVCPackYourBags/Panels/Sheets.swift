import PackYourBagsCore
import SwiftUI

// MARK: - Trip details

struct TripDetailsSheet: View {
    @Binding var trip: Trip
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                GeneralTab(trip: $trip).tabItem { Text("General") }
                DestinationsTab(trip: $trip).tabItem { Text("Destinations") }
                TravellersTab(trip: $trip).tabItem { Text("Travellers") }
                AllowancesTab(trip: $trip).tabItem { Text("Flights & Allowances") }
            }
            .padding()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom])
        }
        .frame(width: 680, height: 560)
    }
}

private struct GeneralTab: View {
    @Binding var trip: Trip

    var body: some View {
        Form {
            CommitTextField(title: "Trip name", text: $trip.name)
            OptionalDatePicker(title: "Leaving", date: $trip.startDate)
            OptionalDatePicker(title: "Coming back", date: $trip.endDate)
            if let n = trip.nights {
                LabeledContent("Nights", value: "\(n)")
            }
            Picker("Weights in", selection: $trip.settings.weightUnit.guarded()) {
                ForEach(WeightUnit.allCases, id: \.self) { u in
                    Text(u == .kilograms ? "Kilograms and grams" : "Pounds and ounces").tag(u)
                }
            }
            Stepper(value: $trip.settings.nearLimitPercent.guarded(), in: 50...100, step: 5) {
                Text("Warn from \(trip.settings.nearLimitPercent) % of an allowance")
            }
        }
        .formStyle(.grouped)
    }
}

struct OptionalDatePicker: View {
    let title: String
    @Binding var date: Date?

    var body: some View {
        HStack {
            Toggle(title, isOn: Binding(get: { date != nil }, set: { on in
                if on && date == nil { date = Calendar.current.startOfDay(for: Date()) }
                if !on && date != nil { date = nil }
            }))
            if date != nil {
                DatePicker(title, selection: Binding(get: { date ?? Date() }, set: { new in
                    if new != date { date = new }
                }), displayedComponents: .date)
                .labelsHidden()
            }
        }
    }
}

private struct DestinationsTab: View {
    @Binding var trip: Trip
    @State private var adding = ""

    var body: some View {
        Form {
            Section {
                Picker("Add a country", selection: $adding) {
                    Text("Choose…").tag("")
                    ForEach(Countries.all.filter { !trip.destinations.contains($0.code) }) { c in
                        Text(c.name).tag(c.code)
                    }
                }
                .onChange(of: adding) { _, code in
                    guard !code.isEmpty else { return }
                    trip.destinations.append(code)
                    adding = ""
                }
            } footer: {
                Text("Socket types are used to check your chargers and cables fit, and which adapters to pack.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Going to") {
                if trip.destinations.isEmpty {
                    Text("No destinations yet.").foregroundStyle(.secondary)
                }
                ForEach(trip.destinations, id: \.self) { code in
                    HStack {
                        let country = Countries.named(code)
                        Text(country?.name ?? code)
                        Spacer()
                        Text(country.map { "Sockets: " + $0.sockets.map(\.rawValue).joined(separator: ", ") } ?? "")
                            .foregroundStyle(.secondary)
                        Button {
                            trip.destinations.removeAll { $0 == code }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct TravellersTab: View {
    @Binding var trip: Trip

    var body: some View {
        Form {
            Section {
                ForEach(trip.travellers) { t in
                    if let binding = elementBinding($trip.travellers, id: t.id) {
                        TravellerRow(traveller: binding) { trip.removeTraveller(t.id) }
                    }
                }
                Button("Add Traveller") {
                    trip.travellers.append(Traveller(name: "Traveller \(trip.travellers.count + 1)",
                                                     colourIndex: trip.travellers.count))
                }
            } footer: {
                Text("Travellers can own things and wear or carry them. Each one gets a colour in the outline.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct TravellerRow: View {
    @Binding var traveller: Traveller
    var remove: () -> Void

    var body: some View {
        HStack {
            Menu {
                ForEach(0..<TravellerPalette.hexes.count, id: \.self) { i in
                    Button {
                        if traveller.colourIndex != i { traveller.colourIndex = i }
                    } label: {
                        Label("Colour \(i + 1)", systemImage: i == traveller.colourIndex ? "checkmark.circle.fill" : "circle.fill")
                    }
                }
            } label: {
                Circle().fill(TravellerPalette.color(traveller.colourIndex)).frame(width: 14, height: 14)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .fixedSize()
            CommitTextField(title: "Name", text: $traveller.name)
            Button(action: remove) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Remove. Whatever they wear goes to Not packed yet.")
        }
    }
}

private struct AllowancesTab: View {
    @Binding var trip: Trip

    var body: some View {
        Form {
            Section("Flights") {
                ForEach(trip.flights) { f in
                    if let binding = elementBinding($trip.flights, id: f.id) {
                        FlightRow(flight: binding) { trip.removeFlight(f.id) }
                    }
                }
                Button("Add Flight") { trip.flights.append(Flight()) }
            }
            Section {
                ForEach(trip.allowances) { a in
                    if let binding = elementBinding($trip.allowances, id: a.id) {
                        AllowanceEditor(allowance: binding, trip: $trip)
                    }
                }
                Button("Add Allowance") {
                    trip.allowances.append(BagAllowance(flightID: trip.flights.last?.id, name: "Checked bag",
                                                        kind: .checked, maxWeightGrams: 23_000))
                }
            } header: {
                Text("Allowances")
            } footer: {
                Text("Match each bag to an allowance in the inspector. With several flights, a bag's limit is the strictest one.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct FlightRow: View {
    @Binding var flight: Flight
    var remove: () -> Void

    var body: some View {
        HStack {
            CommitTextField(title: "Airline", text: $flight.airline, prompt: "Airline")
            CommitTextField(title: "Route or flight", text: $flight.label, prompt: "PER → SIN")
            Button(action: remove) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Remove the flight and its allowances")
        }
    }
}

private struct AllowanceEditor: View {
    @Binding var allowance: BagAllowance
    @Binding var trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                CommitTextField(title: "Name", text: $allowance.name, prompt: "Checked bag")
                Picker("Kind", selection: $allowance.kind.guarded()) {
                    ForEach(AllowanceKind.allCases, id: \.self) { k in Text(k.displayName).tag(k) }
                }
                .labelsHidden()
                .fixedSize()
                Button {
                    trip.removeAllowance(allowance.id)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
            }
            HStack {
                Picker("Flight", selection: $allowance.flightID.guarded()) {
                    Text("All flights").tag(UUID?.none)
                    ForEach(trip.flights) { f in Text(f.displayName).tag(Optional(f.id)) }
                }
                if !trip.travellers.isEmpty {
                    Picker("For", selection: $allowance.travellerID.guarded()) {
                        Text("Anyone").tag(UUID?.none)
                        ForEach(trip.travellers) { t in Text(t.name).tag(Optional(t.id)) }
                    }
                }
            }
            HStack {
                WeightField(title: "Max weight", grams: $allowance.maxWeightGrams, unit: trip.settings.weightUnit)
                    .frame(maxWidth: 140)
                Stepper(value: $allowance.pieces.guarded(), in: 1...9) {
                    Text("\(allowance.pieces) piece\(allowance.pieces == 1 ? "" : "s")")
                }
            }
            HStack {
                Text("Max size").foregroundStyle(.secondary)
                OptionalDoubleField(title: "L", value: side(\.width))
                OptionalDoubleField(title: "W", value: side(\.depth))
                OptionalDoubleField(title: "H", value: side(\.height))
                Text("or total").foregroundStyle(.secondary)
                OptionalDoubleField(title: "L+W+H", value: $allowance.maxLinearCm.guarded())
            }
        }
        .padding(.vertical, 4)
    }

    private func side(_ path: WritableKeyPath<Dimensions, Double>) -> Binding<Double?> {
        Binding(get: { allowance.maxDimensionsCm?[keyPath: path] }, set: { new in
            var d = allowance.maxDimensionsCm ?? Dimensions(width: 0, depth: 0, height: 0)
            d[keyPath: path] = new ?? 0
            let stored: Dimensions? = (d.width == 0 && d.depth == 0 && d.height == 0) ? nil : d
            if stored != allowance.maxDimensionsCm { allowance.maxDimensionsCm = stored }
        })
    }
}

// MARK: - Clothing for the trip's length

struct ClothingSheet: View {
    @Binding var trip: Trip
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []

    var body: some View {
        let suggestions = trip.clothingSuggestions()
        VStack(alignment: .leading, spacing: 14) {
            Text("Clothing for the trip's length").font(.title2.weight(.semibold))
            if let n = trip.nights {
                Text("For \(n) night\(n == 1 ? "" : "s"): a pair of socks and underwear a day, a shirt a day up to a week, and a pair of trousers every three days.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Set the trip's dates in Trip Details first.").foregroundStyle(.secondary)
            }
            if suggestions.isEmpty && trip.nights != nil {
                Label("You already have the suggested amounts.", systemImage: "checkmark.seal")
            }
            List(suggestions) { s in
                Toggle(isOn: Binding(get: { chosen.contains(s.id) }, set: { on in
                    if on { chosen.insert(s.id) } else { chosen.remove(s.id) }
                })) {
                    HStack {
                        Text((s.ownerName.map { "\($0): " } ?? "") + s.kind.displayName)
                        Spacer()
                        Text("\(s.currentQuantity) → \(s.suggestedQuantity)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            .frame(minHeight: 200)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    for s in suggestions where chosen.contains(s.id) { trip.apply(s) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520, height: 460)
        .onAppear { chosen = Set(suggestions.map(\.id)) }
    }
}

// MARK: - Return trip

struct ReturnTripSheet: View {
    let trip: Trip
    var create: (Trip) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var usedUp: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Return trip").font(.title2.weight(.semibold))
            Text("Makes a new trip with the same bags and contents for the journey home: flights reversed, nothing ticked off, no scale readings. Tick anything you expect to use up, and it's left out. Add souvenirs as Other items.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if trip.consumables.isEmpty {
                Text("No consumables in this trip.").foregroundStyle(.secondary)
            } else {
                List(trip.consumables) { o in
                    Toggle(isOn: Binding(get: { usedUp.contains(o.id) }, set: { on in
                        if on { usedUp.insert(o.id) } else { usedUp.remove(o.id) }
                    })) {
                        HStack {
                            Text("Used up: \(o.displayName)")
                            Spacer()
                            Text(trip.pathText(of: o.id)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(minHeight: 180)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create Return Trip") {
                    create(trip.copyForReturnTrip(leavingOut: usedUp))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540, height: 440)
    }
}

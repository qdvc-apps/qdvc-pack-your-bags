import PackYourBagsCore
import SwiftUI

/// The packing loop: pack some things, weigh a bag, compare with the allowance, pack more,
/// weigh again. One card per Level 1 bag, the selected bag first.
struct WeighInBoard: View {
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        let bags = orderedBags
        ScrollView {
            if bags.isEmpty {
                ContentUnavailableView("No bags to weigh", systemImage: "scalemass",
                                       description: Text("Add a suitcase or a backpack from the + menu."))
                    .padding(.top, 80)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330, maximum: 460), spacing: 16)], spacing: 16) {
                    ForEach(bags) { bag in
                        WeighInCard(trip: $trip, bagID: bag.id, ui: ui)
                    }
                }
                .padding(16)
            }
        }
    }

    private var orderedBags: [PackObject] {
        var bags = trip.allLevel1Bags
        if let s = ui.selection, let i = bags.firstIndex(where: { $0.id == s }) {
            bags.insert(bags.remove(at: i), at: 0)
        }
        return bags
    }
}

struct WeighInCard: View {
    @Binding var trip: Trip
    let bagID: UUID
    let ui: TripUIState
    @State private var reading = ""
    @State private var invalid = false

    var body: some View {
        if let bag = trip.object(bagID) {
            let unit = trip.settings.weightUnit
            let now = trip.estimatedCurrentGrams(bagID)
            let limit = trip.weightLimitGrams(bagID)
            let status = trip.gaugeStatus(grams: now, limit: limit)
            let last = trip.latestWeighIn(for: bagID)
            VStack(alignment: .leading, spacing: 12) {
                header(bag)
                HStack(alignment: .center, spacing: 16) {
                    WeightGauge(grams: now, limit: limit, nearPercent: trip.settings.nearLimitPercent)
                        .frame(width: 150, height: 110)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(WeightFormat.string(grams: now, unit: unit, alwaysLarge: true))
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(last == nil ? "Estimated (not weighed yet)" : "Last reading, adjusted for changes since")
                            .font(.caption).foregroundStyle(.secondary)
                        headroom(now: now, limit: limit, status: status, unit: unit)
                    }
                }
                readingEntry(unit: unit)
                if let last {
                    sinceLast(last, unit: unit)
                }
                let suggestions = trip.moveSuggestions(for: bagID)
                if !suggestions.isEmpty {
                    suggestionList(suggestions, unit: unit)
                }
                history(unit: unit)
            }
            .padding(16)
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(borderColour(status), lineWidth: ui.selection == bagID ? 2 : 1))
            .simultaneousGesture(TapGesture().onEnded { ui.selection = bagID })
        }
    }

    private func borderColour(_ status: GaugeStatus) -> Color {
        switch status {
        case .over: return Theme.over
        case .near: return Theme.near
        default: return ui.selection == bagID ? Theme.accent : Color.secondary.opacity(0.25)
        }
    }

    private func header(_ bag: PackObject) -> some View {
        HStack {
            Image(systemName: bag.kind.symbolName)
                .foregroundStyle(Hex.color(Hex.shade(bag.options.colourHex ?? bag.kind.colourHex, 0.7)))
            Text(bag.displayName).font(.headline)
            if trip.bagContainsAirTag(bagID) {
                Image(systemName: "airtag").foregroundStyle(.secondary).help("An AirTag is inside")
            }
            Spacer()
            let names = trip.matchedAllowances(bagID).map(\.name)
            Text(names.isEmpty ? "No allowance" : names.joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func headroom(now: Int, limit: Int?, status: GaugeStatus, unit: WeightUnit) -> some View {
        if let limit {
            let diff = limit - now
            Text(diff >= 0 ? "\(WeightFormat.string(grams: diff, unit: unit)) to spare"
                           : "\(WeightFormat.string(grams: -diff, unit: unit)) over")
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(colour(status).opacity(0.18), in: Capsule())
                .foregroundStyle(colour(status))
            Text("Allowance \(WeightFormat.string(grams: limit, unit: unit, alwaysLarge: true))")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Text("Match an allowance in the inspector to compare.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func colour(_ status: GaugeStatus) -> Color {
        switch status {
        case .ok, .noLimit: return Theme.ok
        case .near: return Theme.near
        case .over: return Theme.over
        }
    }

    private func readingEntry(unit: WeightUnit) -> some View {
        HStack {
            TextField("Scale reading (\(unit.symbol))", text: $reading)
                .textFieldStyle(.roundedBorder)
                .foregroundStyle(invalid ? Color.red : Color.primary)
                .onSubmit(record)
                .frame(maxWidth: 180)
            Button("Record", action: record)
                .disabled(reading.trimmingCharacters(in: .whitespaces).isEmpty)
            Spacer()
            Text("Forecast \(WeightFormat.string(grams: trip.forecastGrams(bagID), unit: unit, alwaysLarge: true))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("The empty bag plus the estimated or weighed weights of everything in it")
        }
    }

    private func record() {
        guard let grams = WeightFormat.parse(reading, defaultUnit: trip.settings.weightUnit), grams > 0 else {
            invalid = true
            return
        }
        invalid = false
        trip.recordWeighIn(bag: bagID, grams: grams)
        reading = ""
    }

    @ViewBuilder
    private func sinceLast(_ last: WeighIn, unit: WeightUnit) -> some View {
        let changes = trip.changesSinceLastWeighIn(bagID)
        let gap = last.grams - last.forecastGrams
        VStack(alignment: .leading, spacing: 4) {
            Text("Since the last weigh-in (\(last.date.formatted(date: .omitted, time: .shortened)))")
                .font(.subheadline.weight(.semibold))
            if changes.isEmpty {
                Text("Nothing has gone in or out.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(changes.prefix(6)) { c in
                HStack {
                    Image(systemName: c.quantityDelta > 0 ? "plus.circle.fill" : "minus.circle.fill")
                        .foregroundStyle(c.quantityDelta > 0 ? Theme.near : Theme.ok)
                    Text(c.name + (abs(c.quantityDelta) > 1 ? " × \(abs(c.quantityDelta))" : ""))
                    Spacer()
                    Text(WeightFormat.delta(grams: c.gramsDelta, unit: unit))
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.caption)
            }
            if abs(gap) >= 200 {
                Text("At that weigh-in the scale read \(WeightFormat.string(grams: abs(gap), unit: unit)) \(gap > 0 ? "more" : "less") than the estimates. Weighing a few things on a kitchen scale makes forecasts better.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func suggestionList(_ suggestions: [MoveSuggestion], unit: WeightUnit) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("To get under the allowance").font(.subheadline.weight(.semibold))
            ForEach(suggestions) { s in
                HStack {
                    Text("Move \(s.objectName) (\(WeightFormat.string(grams: s.grams, unit: unit))) to \(s.targetName)")
                        .font(.caption)
                    if s.solvesIt {
                        Image(systemName: "checkmark.circle").foregroundStyle(Theme.ok).help("This alone is enough")
                    }
                    Spacer()
                    Button("Move") {
                        do {
                            try trip.move(s.objectID, to: .inside(s.targetID))
                        } catch {
                            ui.show(error.localizedDescription)
                        }
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private func history(unit: WeightUnit) -> some View {
        let readings = trip.weighIns(for: bagID)
        if !readings.isEmpty {
            DisclosureGroup("History (\(readings.count))") {
                ForEach(Array(readings.reversed().enumerated()), id: \.element.id) { index, w in
                    HStack {
                        Text(w.date.formatted(date: .abbreviated, time: .shortened))
                        Spacer()
                        Text(WeightFormat.string(grams: w.grams, unit: unit, alwaysLarge: true)).monospacedDigit()
                        Button {
                            trip.deleteWeighIn(w.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Delete this reading")
                    }
                    .font(.caption)
                    .foregroundStyle(index == 0 ? Color.primary : Color.secondary)
                }
            }
            .font(.caption)
        }
    }
}

/// A dial from empty to a little past the allowance: green, then amber near the limit, red over it.
struct WeightGauge: View {
    let grams: Int
    let limit: Int?
    let nearPercent: Int

    private static let startAngle: Double = 160
    private static let sweep: Double = 220

    var body: some View {
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height * 0.62)
            let radius: CGFloat = min(size.width / 2, size.height * 0.62) - 8
            let maxValue: Double = Double(limit ?? max(grams, 1)) * 1.25
            func angle(_ value: Double) -> Angle {
                let fraction: Double = min(max(value / maxValue, 0), 1)
                return .degrees(Self.startAngle + Self.sweep * fraction)
            }
            func arc(_ from: Double, _ to: Double, _ colour: Color) {
                var p = Path()
                p.addArc(center: centre, radius: radius, startAngle: angle(from), endAngle: angle(to), clockwise: false)
                context.stroke(p, with: .color(colour), style: StrokeStyle(lineWidth: 12, lineCap: .butt))
            }
            if let limit {
                let l = Double(limit)
                arc(0, l * Double(nearPercent) / 100, Theme.ok)
                arc(l * Double(nearPercent) / 100, l, Theme.near)
                arc(l, maxValue, Theme.over)
            } else {
                arc(0, maxValue, Color.secondary.opacity(0.3))
            }
            let a: Angle = angle(Double(grams))
            let tip = CGPoint(x: centre.x + CGFloat(cos(a.radians)) * (radius - 4),
                              y: centre.y + CGFloat(sin(a.radians)) * (radius - 4))
            var needle = Path()
            needle.move(to: centre)
            needle.addLine(to: tip)
            context.stroke(needle, with: .color(Color(white: 0.2)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            context.fill(Path(ellipseIn: CGRect(x: centre.x - 7, y: centre.y - 7, width: 14, height: 14)),
                         with: .color(Color(white: 0.2)))
        }
        .accessibilityLabel(limit == nil ? "Weight" : "Weight against allowance")
    }
}

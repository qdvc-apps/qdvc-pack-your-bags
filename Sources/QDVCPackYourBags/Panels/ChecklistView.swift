import PackYourBagsCore
import SwiftUI

/// Everything to check before leaving: problems the app found, things to pack last,
/// progress per bag, and which bags have an AirTag.
struct ChecklistView: View {
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        let issues = trip.checks()
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                section("Things to check", systemImage: "exclamationmark.triangle") {
                    if issues.isEmpty {
                        Label("Nothing to report. Add destinations and allowances to get more checks.",
                              systemImage: "checkmark.seal")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(TripIssue.Category.allCases, id: \.self) { category in
                        let group = issues.filter { $0.category == category }
                        if !group.isEmpty {
                            Text(category.displayName).font(.subheadline.weight(.semibold)).padding(.top, 4)
                            ForEach(group) { issue in IssueRow(issue: issue, trip: trip, ui: ui) }
                        }
                    }
                }

                let last = trip.objects.filter(\.packLast)
                section("Before you leave", systemImage: "clock") {
                    if last.isEmpty {
                        Text("Mark things you use until departure as “Pack last” in the inspector.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(last) { o in
                        TickRow(object: o, trip: $trip, ui: ui)
                    }
                }

                section("Progress", systemImage: "suitcase.rolling") {
                    ForEach(trip.rootBags) { bag in
                        let inside = trip.descendants(of: bag.id).filter { !$0.isBag }
                        let ticked = inside.filter(\.isPacked).count
                        HStack {
                            Text(bag.displayName)
                            Spacer()
                            ProgressView(value: Double(ticked), total: Double(max(inside.count, 1)))
                                .frame(width: 160)
                                .tint(Theme.ok)
                            Text("\(ticked)/\(inside.count)").monospacedDigit().foregroundStyle(.secondary)
                                .frame(width: 50, alignment: .trailing)
                        }
                    }
                    let loose = trip.unpackedObjects.filter { $0.level != .bag1 }
                    if !loose.isEmpty {
                        Text("\(loose.count) thing\(loose.count == 1 ? " is" : "s are") not packed yet.")
                            .foregroundStyle(.secondary)
                    }
                }

                section("AirTags", systemImage: "airtag") {
                    ForEach(trip.rootBags) { bag in
                        let has = trip.bagContainsAirTag(bag.id)
                        Label(bag.displayName + (has ? "" : " has no AirTag"),
                              systemImage: has ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(has ? Color.primary : Color.secondary)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func section<Content: View>(_ title: String, systemImage: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage).font(.title3.weight(.semibold))
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct IssueRow: View {
    let issue: TripIssue
    let trip: Trip
    let ui: TripUIState

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(colour).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                Text(issue.detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let first = issue.objectIDs.first, trip.object(first) != nil {
                Button("Show") {
                    ui.mode = .packed
                    ui.reveal(first, in: trip)
                }
                .controlSize(.small)
            }
        }
    }

    private var symbol: String {
        switch issue.severity {
        case .problem: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle"
        }
    }

    private var colour: Color {
        switch issue.severity {
        case .problem: return Theme.over
        case .warning: return Theme.near
        case .info: return .secondary
        }
    }
}

struct TickRow: View {
    let object: PackObject
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        HStack {
            Button {
                if let i = trip.index(of: object.id) { trip.objects[i].isPacked.toggle() }
            } label: {
                Image(systemName: object.isPacked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(object.isPacked ? Theme.ok : Color.secondary)
            }
            .buttonStyle(.plain)
            Text(object.displayName).strikethrough(object.isPacked)
            Spacer()
            Text(trip.pathText(of: object.id)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

import Foundation
import Observation
import PackYourBagsCore

/// Per-window view state. Not saved in the trip file, so looking around never marks the
/// document as edited.
@MainActor
@Observable
final class TripUIState {
    enum Mode: String, CaseIterable, Identifiable {
        case flatlay, packed, weighIn, checklist

        var id: Self { self }

        var title: String {
            switch self {
            case .flatlay: return "Flatlay"
            case .packed: return "Packed"
            case .weighIn: return "Weigh-in"
            case .checklist: return "Checklist"
            }
        }

        var symbol: String {
            switch self {
            case .flatlay: return "square.grid.3x3.square"
            case .packed: return "suitcase.rolling"
            case .weighIn: return "scalemass"
            case .checklist: return "checklist"
            }
        }
    }

    enum Sheet: String, Identifiable {
        case tripDetails, clothing, returnTrip, addItem

        var id: Self { self }
    }

    /// A new named cluster waiting for its name: where it goes, and what goes in it.
    struct ClusterDraft: Identifiable {
        let id = UUID()
        var location: Location
        var members: [UUID]
    }

    var mode: Mode = .packed
    /// An object, or a named cluster.
    var selection: UUID?
    /// Sidebar rows folded up by the person; everything else is unfolded.
    var collapsed: Set<UUID> = []
    var clusterDraft: ClusterDraft?
    /// In the packed view: the bags opened, outermost first. Empty shows all bags.
    var focusPath: [UUID] = []
    var grouping: FlatlayGrouping = .byBag
    /// Three-quarter view rather than straight down.
    var angled = true
    var zoom: Double = 1
    var showInspector = true
    var searchText = ""
    var sheet: Sheet?
    var notice: String?
    /// Bumped to ask the 3D view to frame everything again.
    var fitRequest = 0
    /// Bumped with `flyTarget` to centre the 3D view on an object.
    var flyRequest = 0
    var flyTarget: UUID?

    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    var focus: UUID? { focusPath.last }

    func show(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    /// Opens the packed view down to an object's bag, selects it and centres the view on it.
    func reveal(_ id: UUID, in trip: Trip) {
        selection = id
        if mode != .flatlay {
            mode = .packed
            focusPath = trip.ancestors(of: id).reversed().map(\.id)
        }
        flyTarget = id
        flyRequest += 1
    }

    /// Unfolds the sidebar rows around an object or cluster, so it can be seen there.
    func unfold(around id: UUID, in trip: Trip) {
        var open: [UUID] = []
        var containerID: UUID?
        if let o = trip.object(id) {
            if let c = trip.clusterID(of: o) { open.append(c) }
            containerID = o.location.containerID
        } else if let c = trip.cluster(id) {
            containerID = c.location.containerID
        }
        if let containerID {
            for step in trip.path(of: containerID) {
                open.append(step.id)
                if let c = trip.clusterID(of: step) { open.append(c) }
            }
        }
        let folded = collapsed.intersection(open)
        if !folded.isEmpty { collapsed.subtract(folded) }
    }

    /// Asks for a name for a new cluster in the same place as `id` (an object, which goes in it)
    /// or inside `id` (a bag, empty).
    func newCluster(with id: UUID, in trip: Trip, inside: Bool = false) {
        guard let o = trip.object(id) else { return }
        clusterDraft = inside && o.isBag ? ClusterDraft(location: .inside(id), members: [])
            : ClusterDraft(location: o.location, members: [id])
    }

    /// Opens a bag in the packed view.
    func open(_ bagID: UUID, in trip: Trip) {
        mode = .packed
        focusPath = trip.path(of: bagID).map(\.id)
        selection = bagID
        zoom = 1
    }

    /// Drops focus entries that no longer exist or are no longer bags.
    func validate(against trip: Trip) {
        if let s = selection, trip.object(s) == nil && trip.cluster(s) == nil { selection = nil }
        if let f = focus {
            if trip.object(f)?.isBag != true || trip.path(of: f).map(\.id) != focusPath {
                let path = trip.object(f)?.isBag == true ? trip.path(of: f).map(\.id) : []
                if path != focusPath { focusPath = path }
            }
        }
    }
}

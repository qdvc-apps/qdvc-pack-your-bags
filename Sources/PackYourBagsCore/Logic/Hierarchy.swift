import Foundation

public enum PlacementCheck: Equatable, Sendable {
    case allowed
    case notAllowed(String)

    public var isAllowed: Bool { self == .allowed }
    public var reason: String? {
        if case .notAllowed(let r) = self { return r }
        return nil
    }
}

/// Which things a list shows: everything, or only what is (or isn't yet) ticked off as packed.
public enum PackedFilter: String, CaseIterable, Identifiable, Sendable {
    case all, notPacked, packed

    public var id: Self { self }

    public var title: String {
        switch self {
        case .all: return "All"
        case .notPacked: return "Not packed"
        case .packed: return "Packed"
        }
    }

    /// Whether an object's own tick matches.
    public func matches(_ o: PackObject) -> Bool {
        switch self {
        case .all: return true
        case .notPacked: return !o.isPacked
        case .packed: return o.isPacked
        }
    }

    /// Whether an outline shows an object: it matches, or something inside it does (so the bags
    /// around a match stay, to show where it is).
    public func shows(_ o: PackObject, in trip: Trip) -> Bool {
        self == .all || matches(o) || trip.descendants(of: o.id).contains(where: matches)
    }

    /// Whether an outline shows a cluster: something in it is shown.
    public func shows(cluster id: UUID, in trip: Trip) -> Bool {
        self == .all || trip.members(ofCluster: id).contains { shows($0, in: trip) }
    }
}

public struct PackError: Error, LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

// MARK: - Looking things up

extension Trip {
    public func object(_ id: UUID) -> PackObject? {
        objects.first { $0.id == id }
    }

    public func index(of id: UUID) -> Int? {
        objects.firstIndex { $0.id == id }
    }

    public func traveller(_ id: UUID?) -> Traveller? {
        guard let id else { return nil }
        return travellers.first { $0.id == id }
    }

    public func allowance(_ id: UUID) -> BagAllowance? {
        allowances.first { $0.id == id }
    }

    /// Objects directly inside a container, in trip order.
    public func children(of id: UUID) -> [PackObject] {
        objects.filter { $0.location == .inside(id) }
    }

    /// Everything inside a container, at any depth, parents before their contents.
    public func descendants(of id: UUID) -> [PackObject] {
        var out: [PackObject] = []
        var queue = children(of: id)
        var seen: Set<UUID> = [id]
        while !queue.isEmpty {
            let next = queue.removeFirst()
            guard seen.insert(next.id).inserted else { continue }  // never loop on a damaged file
            out.append(next)
            queue.insert(contentsOf: children(of: next.id), at: 0)
        }
        return out
    }

    /// The containers around an object, innermost first.
    public func ancestors(of id: UUID) -> [PackObject] {
        var out: [PackObject] = []
        var seen: Set<UUID> = [id]
        var current = object(id)?.location.containerID
        while let c = current, seen.insert(c).inserted, let container = object(c) {
            out.append(container)
            current = container.location.containerID
        }
        return out
    }

    /// The outermost containers first, ending with the object itself.
    public func path(of id: UUID) -> [PackObject] {
        guard let me = object(id) else { return [] }
        return ancestors(of: id).reversed() + [me]
    }

    public func isInside(_ id: UUID, _ containerID: UUID) -> Bool {
        ancestors(of: id).contains { $0.id == containerID }
    }

    /// The Level 1 bag that carries an object onto the plane: the outermost
    /// Level 1 bag around it, or the object itself if it is one standing on its own.
    public func carryingBag(of id: UUID) -> PackObject? {
        // Only Level 1 bags can hold Level 1 bags, so the outermost one in the path stands on its own.
        path(of: id).first { $0.level == .bag1 }
    }

    /// Level 1 bags not inside another bag: the ones that go to the airport.
    public var rootBags: [PackObject] {
        objects.filter { $0.level == .bag1 && $0.location.containerID == nil }
    }

    public var allLevel1Bags: [PackObject] { objects.filter { $0.level == .bag1 } }

    public var unpackedObjects: [PackObject] { objects.filter { $0.location == .unpacked } }

    public func worn(by travellerID: UUID) -> [PackObject] {
        objects.filter { $0.location == .worn(travellerID) }
    }

    // MARK: Clusters

    public func cluster(_ id: UUID?) -> ItemCluster? {
        guard let id else { return nil }
        return clusters.first { $0.id == id }
    }

    /// The named clusters in a place, in trip order.
    public func clusters(at location: Location) -> [ItemCluster] {
        clusters.filter { $0.location == location }
    }

    /// The cluster an object is grouped in, if it's still valid (in the same place).
    public func clusterID(of object: PackObject) -> UUID? {
        guard let c = cluster(object.clusterID), c.location == object.location else { return nil }
        return c.id
    }

    /// The things grouped in a cluster.
    public func members(ofCluster id: UUID) -> [PackObject] {
        guard let c = cluster(id) else { return [] }
        return objects.filter { $0.location == c.location && $0.clusterID == id }
    }

    /// The things in a place that aren't in any of its clusters.
    public func unclustered(at location: Location) -> [PackObject] {
        objects.filter { $0.location == location && clusterID(of: $0) == nil }
    }

    /// Whether an ID names a cluster rather than an object.
    public func isCluster(_ id: UUID?) -> Bool { cluster(id) != nil }

    // MARK: Checked or cabin

    /// Whether a Level 1 bag goes in the hold or into the cabin: from the allowances it's matched
    /// to if any (a special item counts as checked), else as the person said, else as its kind
    /// usually does.
    public func luggageClass(ofBag id: UUID) -> LuggageClass {
        let kinds = matchedAllowances(id).map(\.kind)
        if kinds.contains(.checked) || kinds.contains(.special) { return .checked }
        if kinds.contains(where: { $0.isInCabin }) { return .cabin }
        guard let bag = object(id) else { return .cabin }
        return bag.options.luggageClass ?? bag.kind.usualLuggageClass(bag.options)
    }

    /// Whether the bag's allowances decide its class (so it can't be chosen by hand).
    public func luggageClassComesFromAllowance(_ id: UUID) -> Bool {
        !matchedAllowances(id).isEmpty
    }

    /// Who an object is worn by, if it (or a container around it) is worn.
    public func wornBy(_ id: UUID) -> Traveller? {
        for o in path(of: id) {
            if case .worn(let t) = o.location { return traveller(t) }
        }
        return nil
    }
}

// MARK: - Rules

extension Trip {
    /// Whether `objectID` may go to `target`.
    public func canPlace(_ objectID: UUID, at target: Location) -> PlacementCheck {
        guard let o = object(objectID) else { return .notAllowed("That object is no longer in the trip.") }
        switch target {
        case .unpacked:
            return .allowed
        case .worn(let t):
            guard traveller(t) != nil else { return .notAllowed("That traveller is no longer in the trip.") }
            if o.level == .bag1 {
                return .notAllowed("Level 1 bags are matched to allowances instead of being worn.")
            }
            return .allowed
        case .inside(let cid):
            guard let c = object(cid) else { return .notAllowed("That bag is no longer in the trip.") }
            if cid == objectID { return .notAllowed("A bag can't go inside itself.") }
            guard c.isBag else { return .notAllowed("\(c.displayName) isn't a bag.") }
            if isInside(cid, objectID) {
                return .notAllowed("\(c.displayName) is already inside \(o.displayName).")
            }
            switch o.level {
            case .bag1 where c.level != .bag1:
                return .notAllowed("A Level 1 bag can only go inside another Level 1 bag.")
            case .bag2 where c.level != .bag1:
                return .notAllowed("A Level 2 bag can only go inside a Level 1 bag.")
            default:
                break
            }
            if c.kind == .documentFolder && !o.kind.isDocument {
                return .notAllowed("The document folder holds documents only.")
            }
            return .allowed
        }
    }

    /// Every place an object could go, for "Move to" menus.
    public func destinations(for objectID: UUID) -> [Location] {
        var out: [Location] = [.unpacked]
        out += travellers.map { Location.worn($0.id) }
        out += objects.filter(\.isBag).map { Location.inside($0.id) }
        return out.filter { canPlace(objectID, at: $0).isAllowed }
    }

    /// Every place a cluster could go with everything in it: the places all its things are
    /// allowed, other than where it is.
    public func destinations(forCluster clusterID: UUID) -> [Location] {
        guard let c = cluster(clusterID) else { return [] }
        let things = members(ofCluster: clusterID)
        var out: [Location] = [.unpacked]
        out += travellers.map { Location.worn($0.id) }
        out += objects.filter(\.isBag).map { Location.inside($0.id) }
        return out.filter { place in
            place != c.location && things.allSatisfy { canPlace($0.id, at: place).isAllowed }
        }
    }

    /// Whether an object could become another kind where it is, keeping what's inside it: a
    /// document folder only holds documents.
    public func canReplace(_ objectID: UUID, with kind: ObjectKind) -> PlacementCheck {
        guard let o = object(objectID) else { return .notAllowed("That object is no longer in the trip.") }
        guard kind.level == o.level else {
            return .notAllowed("\(o.displayName) can only be replaced with another \(levelName(o.level)).")
        }
        if case .inside(let cid) = o.location, object(cid)?.kind == .documentFolder, !kind.isDocument {
            return .notAllowed("The document folder holds documents only.")
        }
        if kind == .documentFolder, children(of: objectID).contains(where: { !$0.kind.isDocument }) {
            return .notAllowed("A document folder holds documents only, and \(o.displayName) has other things in it.")
        }
        return .allowed
    }

    /// The kinds an object could be replaced with: bags of the same level, or other items.
    public func replacementKinds(for objectID: UUID) -> [ObjectKind] {
        guard let o = object(objectID) else { return [] }
        return ObjectKind.allCases.filter { $0 != o.kind && canReplace(objectID, with: $0).isAllowed }
    }

    private func levelName(_ level: ObjectLevel) -> String {
        switch level {
        case .bag1: return "Level 1 bag"
        case .bag2: return "Level 2 bag"
        case .item: return "item"
        }
    }

    public func locationName(_ location: Location) -> String {
        switch location {
        case .unpacked: return "Not packed yet"
        case .worn(let t): return "Worn by \(traveller(t)?.name ?? "traveller")"
        case .inside(let c): return object(c)?.displayName ?? "Bag"
        }
    }
}

// MARK: - Changes

extension Trip {
    /// Adds a new object and returns its ID. It goes to `location` if allowed, else to Not packed yet.
    @discardableResult
    public mutating func add(_ kind: ObjectKind, name: String? = nil, at location: Location = .unpacked,
                             owner: UUID? = nil) -> UUID {
        var o = PackObject(kind: kind, name: name)
        o.ownerID = owner
        objects.append(o)
        if canPlace(o.id, at: location).isAllowed, let i = index(of: o.id) {
            objects[i].location = location
        }
        return o.id
    }

    /// Moves an object, into one of the target's clusters if `cluster` is given (it must be in
    /// that place); otherwise out of any cluster.
    public mutating func move(_ objectID: UUID, to target: Location, cluster clusterID: UUID? = nil) throws {
        if case .notAllowed(let reason) = canPlace(objectID, at: target) { throw PackError(reason) }
        guard let i = index(of: objectID) else { return }
        let newCluster = cluster(clusterID)?.location == target ? clusterID : nil
        guard objects[i].location != target || objects[i].clusterID != newCluster else { return }
        if objects[i].location != target {
            objects[i].location = target
            if target == .unpacked { objects[i].isPacked = false }
        }
        objects[i].clusterID = newCluster
    }

    /// Removes an object. Anything inside it goes to Not packed yet (its clusters too), and its
    /// scale readings go.
    public mutating func remove(_ objectID: UUID) {
        if isCluster(objectID) {
            removeCluster(objectID)
            return
        }
        for i in objects.indices where objects[i].location == .inside(objectID) {
            objects[i].location = .unpacked
            objects[i].isPacked = false
        }
        for i in clusters.indices where clusters[i].location == .inside(objectID) {
            clusters[i].location = .unpacked
        }
        objects.removeAll { $0.id == objectID }
        weighIns.removeAll { $0.bagID == objectID }
    }

    // MARK: Clusters

    /// Makes a named cluster in a place, with some of the things there in it. Returns its ID.
    @discardableResult
    public mutating func addCluster(named name: String, at location: Location, containing ids: [UUID] = []) -> UUID {
        let c = ItemCluster(name: name, location: location)
        clusters.append(c)
        for id in ids {
            if let i = index(of: id), objects[i].location == location { objects[i].clusterID = c.id }
        }
        return c.id
    }

    public mutating func renameCluster(_ id: UUID, to name: String) {
        guard let i = clusters.firstIndex(where: { $0.id == id }), clusters[i].name != name else { return }
        clusters[i].name = name
    }

    /// Removes a cluster; the things in it stay where they are.
    public mutating func removeCluster(_ id: UUID) {
        for i in objects.indices where objects[i].clusterID == id { objects[i].clusterID = nil }
        clusters.removeAll { $0.id == id }
    }

    /// Puts an object in a cluster (moving it to the cluster's place), or takes it out (nil).
    public mutating func assign(_ objectID: UUID, toCluster clusterID: UUID?) throws {
        if let clusterID, let c = cluster(clusterID) {
            try move(objectID, to: c.location, cluster: clusterID)
        } else if let i = index(of: objectID), objects[i].clusterID != nil {
            objects[i].clusterID = nil
        }
    }

    /// Moves a cluster, with everything in it, to another place.
    public mutating func moveCluster(_ clusterID: UUID, to target: Location) throws {
        guard let ci = clusters.firstIndex(where: { $0.id == clusterID }), clusters[ci].location != target else { return }
        let ids = members(ofCluster: clusterID).map(\.id)
        for id in ids {
            if case .notAllowed(let reason) = canPlace(id, at: target) { throw PackError(reason) }
        }
        clusters[ci].location = target
        for id in ids { try move(id, to: target, cluster: clusterID) }
    }

    /// Replaces an object with another kind of thing, in the same place: a bag keeps what's
    /// inside it, and anything keeps its place, cluster, owner, tick, notes and allowances. A name
    /// that was the old kind's default becomes the new kind's; options start afresh, keeping a
    /// chosen colour where the new kind has one, and a bag's checked-or-cabin choice. A typed or
    /// weighed weight, and a Level 1 bag's scale readings, were the old thing's, so they go.
    public mutating func replace(_ objectID: UUID, with kind: ObjectKind) throws {
        guard let i = index(of: objectID), objects[i].kind != kind else { return }
        if case .notAllowed(let reason) = canReplace(objectID, with: kind) { throw PackError(reason) }
        let old = objects[i]
        var options = kind.defaultOptions()
        if kind.colourLabel != nil, let colour = old.options.colourHex, colour != old.kind.colourHex {
            options.colourHex = colour
        }
        if kind.level == .bag1 { options.luggageClass = old.options.luggageClass }
        var o = old
        o.kind = kind
        o.options = options
        let trimmed = old.name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == PackObject.defaultName(old.kind, old.options) {
            o.name = PackObject.defaultName(kind, options)
        }
        if old.packLast == old.kind.packLastByDefault { o.packLast = kind.packLastByDefault }
        o.weightGrams = nil
        o.weightWasWeighed = false
        if kind.level != .item { o.quantity = 1 }
        objects[i] = o
        weighIns.removeAll { $0.bagID == objectID }
    }

    /// Copies an object (not its contents) next to the original. Returns the copy's ID.
    @discardableResult
    public mutating func duplicate(_ objectID: UUID) -> UUID? {
        guard let i = index(of: objectID) else { return nil }
        var copy = objects[i]
        copy.id = UUID()
        copy.isPacked = false
        copy.allowanceIDs = []
        objects.insert(copy, at: i + 1)
        return copy.id
    }

    /// Matches a Level 1 bag to an allowance for one flight (nil: the trip-wide allowances),
    /// replacing any allowance it had for that flight. Pass nil to unmatch.
    public mutating func match(bag bagID: UUID, flight flightID: UUID?, to allowanceID: UUID?) {
        guard let i = index(of: bagID) else { return }
        let sameFlight = Set(allowances.filter { $0.flightID == flightID }.map(\.id))
        var ids = objects[i].allowanceIDs.filter { !sameFlight.contains($0) }
        if let allowanceID { ids.append(allowanceID) }
        objects[i].allowanceIDs = ids
    }

    /// Removes a traveller; whatever they wore goes to Not packed yet.
    public mutating func removeTraveller(_ id: UUID) {
        for i in objects.indices {
            if objects[i].location == .worn(id) { objects[i].location = .unpacked }
            if objects[i].ownerID == id { objects[i].ownerID = nil }
        }
        for i in clusters.indices where clusters[i].location == .worn(id) {
            clusters[i].location = .unpacked
        }
        for i in allowances.indices where allowances[i].travellerID == id {
            allowances[i].travellerID = nil
        }
        travellers.removeAll { $0.id == id }
    }

    public mutating func removeFlight(_ id: UUID) {
        let gone = Set(allowances.filter { $0.flightID == id }.map(\.id))
        allowances.removeAll { gone.contains($0.id) }
        for i in objects.indices { objects[i].allowanceIDs.removeAll { gone.contains($0) } }
        flights.removeAll { $0.id == id }
    }

    public mutating func removeAllowance(_ id: UUID) {
        allowances.removeAll { $0.id == id }
        for i in objects.indices { objects[i].allowanceIDs.removeAll { $0 == id } }
    }
}

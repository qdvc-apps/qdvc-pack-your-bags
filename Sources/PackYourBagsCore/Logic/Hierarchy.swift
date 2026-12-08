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

    public mutating func move(_ objectID: UUID, to target: Location) throws {
        if case .notAllowed(let reason) = canPlace(objectID, at: target) { throw PackError(reason) }
        guard let i = index(of: objectID), objects[i].location != target else { return }
        objects[i].location = target
        if target == .unpacked { objects[i].isPacked = false }
    }

    /// Removes an object. Anything inside it goes to Not packed yet, and its scale readings go too.
    public mutating func remove(_ objectID: UUID) {
        for i in objects.indices where objects[i].location == .inside(objectID) {
            objects[i].location = .unpacked
            objects[i].isPacked = false
        }
        objects.removeAll { $0.id == objectID }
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

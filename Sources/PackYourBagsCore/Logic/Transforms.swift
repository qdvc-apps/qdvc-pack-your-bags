import Foundation

public struct SearchResult: Identifiable, Equatable, Sendable {
    public var objectID: UUID
    public var name: String
    /// "Backpack › Document folder › Passport".
    public var pathText: String
    public var id: UUID { objectID }
}

public struct ClothingSuggestion: Identifiable, Equatable, Sendable {
    public var kind: ObjectKind
    public var ownerID: UUID?
    public var ownerName: String?
    public var existingObjectID: UUID?
    public var currentQuantity: Int
    public var suggestedQuantity: Int
    public var id: String { "\(kind.rawValue)-\(ownerID?.uuidString ?? "shared")" }
}

extension Trip {
    // MARK: Where's my…?

    public func search(_ query: String) -> [SearchResult] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return objects.compactMap { o in
            let owner = traveller(o.ownerID)?.name ?? ""
            let hit = o.displayName.range(of: q, options: opts) != nil
                || o.kind.displayName.range(of: q, options: opts) != nil
                || (!owner.isEmpty && owner.range(of: q, options: opts) != nil)
            guard hit else { return nil }
            return SearchResult(objectID: o.id, name: o.displayName, pathText: pathText(of: o.id))
        }
    }

    public func pathText(of id: UUID) -> String {
        guard let o = object(id) else { return "" }
        // Each step, with the cluster it's grouped in before it.
        var parts = path(of: id).flatMap { step -> [String] in
            if let c = cluster(clusterID(of: step)) { return [c.displayName, step.displayName] }
            return [step.displayName]
        }
        let outermost = path(of: id).first ?? o
        if case .worn(let t) = outermost.location {
            parts.insert("Worn by \(traveller(t)?.name ?? "traveller")", at: 0)
        } else if outermost.location == .unpacked && outermost.level != .bag1 {
            // Not inside a bag that goes to the airport.
            parts.insert("Not packed yet", at: 0)
        }
        return parts.joined(separator: " › ")
    }

    // MARK: New trips from this one

    /// A fresh copy for planning another trip: new identities, nothing ticked, no scale readings.
    public func copyForNewTrip(named newName: String) -> Trip {
        var map: [UUID: UUID] = [:]
        func newID(_ old: UUID) -> UUID {
            if let n = map[old] { return n }
            let n = UUID()
            map[old] = n
            return n
        }
        var t = self
        t.name = newName
        t.startDate = nil
        t.endDate = nil
        t.weighIns = []
        t.travellers = travellers.map { var x = $0; x.id = newID($0.id); return x }
        t.flights = flights.map { var x = $0; x.id = newID($0.id); x.date = nil; return x }
        t.allowances = allowances.map { a in
            var x = a
            x.id = newID(a.id)
            x.flightID = a.flightID.map(newID)
            x.travellerID = a.travellerID.map(newID)
            return x
        }
        func newLocation(_ l: Location) -> Location {
            switch l {
            case .unpacked: return .unpacked
            case .inside(let c): return .inside(newID(c))
            case .worn(let w): return .worn(newID(w))
            }
        }
        t.objects = objects.map { o in
            var x = o
            x.id = newID(o.id)
            x.ownerID = o.ownerID.map(newID)
            x.allowanceIDs = o.allowanceIDs.map(newID)
            x.clusterID = o.clusterID.map(newID)
            x.isPacked = false
            x.location = newLocation(o.location)
            return x
        }
        t.clusters = clusters.map { c in
            var x = c
            x.id = newID(c.id)
            x.location = newLocation(c.location)
            return x
        }
        return t
    }

    /// Consumables that may be used up by the end of the trip.
    public var consumables: [PackObject] { objects.filter { $0.kind.isConsumable } }

    /// A copy for the journey home: the same bags and contents, minus what was used up,
    /// with the flights in reverse order ("PER → SIN" becomes "SIN → PER") and nothing ticked.
    public func copyForReturnTrip(leavingOut usedUp: Set<UUID>) -> Trip {
        var source = self
        for id in usedUp { source.remove(id) }
        var t = source.copyForNewTrip(named: "\(name) (return)")
        t.startDate = endDate
        t.flights = t.flights.reversed().map { f in
            var x = f
            for arrow in ["→", "->", "–", "-"] where x.label.contains(arrow) {
                let parts = x.label.components(separatedBy: arrow).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2 { x.label = "\(parts[1]) \(arrow) \(parts[0])" }
                break
            }
            return x
        }
        return t
    }

    // MARK: Clothing for the length of the trip

    /// Suggested quantities of everyday clothes, per traveller, from the number of nights.
    public func clothingSuggestions() -> [ClothingSuggestion] {
        guard let nights = nights else { return [] }
        let days = nights + 1
        let targets: [(ObjectKind, Int)] = [
            (.socks, days), (.underwear, days), (.shirt, min(days, 7)), (.trousers, min(4, max(1, (days + 2) / 3))),
        ]
        let owners: [Traveller?] = travellers.isEmpty ? [nil] : travellers.map { Optional($0) }
        var out: [ClothingSuggestion] = []
        for owner in owners {
            for (kind, want) in targets {
                let existing = objects.filter { $0.kind == kind && $0.ownerID == owner?.id }
                let have = existing.reduce(0) { $0 + $1.quantity }
                guard have != want else { continue }
                out.append(ClothingSuggestion(kind: kind, ownerID: owner?.id, ownerName: owner?.name,
                                              existingObjectID: existing.first?.id, currentQuantity: have,
                                              suggestedQuantity: want))
            }
        }
        return out
    }

    /// Applies a suggestion: sets the first matching object's quantity (keeping any others), or adds one.
    public mutating func apply(_ s: ClothingSuggestion) {
        let others = objects.filter { $0.kind == s.kind && $0.ownerID == s.ownerID && $0.id != s.existingObjectID }
            .reduce(0) { $0 + $1.quantity }
        let wanted = max(1, s.suggestedQuantity - others)
        if let id = s.existingObjectID, let i = index(of: id) {
            objects[i].quantity = wanted
        } else {
            let name = s.ownerName.map { "\($0)'s \(s.kind.displayName.lowercased())" }
            let id = add(s.kind, name: name, owner: s.ownerID)
            if let i = index(of: id) { objects[i].quantity = wanted }
        }
    }
}

// MARK: - Packing list

public struct PackingList: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var depth: Int
        public var ticked: Bool
        public var text: String
        public var detail: String
    }

    public struct Section: Equatable, Sendable {
        public var title: String
        public var subtitle: String
        public var lines: [Line]
    }

    public var title: String
    public var subtitle: String
    public var sections: [Section]

    public var markdown: String {
        var out = "# \(title)\n\n"
        if !subtitle.isEmpty { out += "\(subtitle)\n\n" }
        for s in sections {
            out += "## \(s.title)\n\n"
            if !s.subtitle.isEmpty { out += "\(s.subtitle)\n\n" }
            if s.lines.isEmpty { out += "Nothing yet.\n\n"; continue }
            for l in s.lines {
                let indent = String(repeating: "  ", count: l.depth)
                out += "\(indent)- [\(l.ticked ? "x" : " ")] \(l.text)\(l.detail.isEmpty ? "" : " (\(l.detail))")\n"
            }
            out += "\n"
        }
        return out
    }
}

extension Trip {
    public func packingList() -> PackingList {
        let unit = settings.weightUnit
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .none

        func line(_ o: PackObject, depth: Int) -> PackingList.Line {
            var text = o.displayName
            if o.quantity > 1 { text += " × \(o.quantity)" }
            var detail: [String] = []
            if let owner = traveller(o.ownerID) { detail.append(owner.name) }
            detail.append(WeightFormat.string(grams: o.isBag ? forecastGrams(o.id) : o.ownWeightGrams, unit: unit))
            if o.packLast { detail.append("pack last") }
            return PackingList.Line(depth: depth, ticked: o.isPacked, text: text, detail: detail.joined(separator: ", "))
        }
        func tree(_ id: UUID, depth: Int) -> [PackingList.Line] {
            children(of: id).flatMap { [line($0, depth: depth)] + tree($0.id, depth: depth + 1) }
        }

        var sections: [PackingList.Section] = []
        for bag in rootBags {
            var sub = "About \(WeightFormat.string(grams: estimatedCurrentGrams(bag.id), unit: unit, alwaysLarge: true))"
            if let limit = weightLimitGrams(bag.id) {
                sub += " of \(WeightFormat.string(grams: limit, unit: unit, alwaysLarge: true))"
            }
            let names = matchedAllowances(bag.id).map(\.name)
            if !names.isEmpty { sub += " · " + names.joined(separator: ", ") }
            if bagContainsAirTag(bag.id) { sub += " · AirTag inside" }
            sections.append(.init(title: bag.displayName, subtitle: sub, lines: tree(bag.id, depth: 0)))
        }
        for t in travellers {
            let lines = worn(by: t.id).flatMap { [line($0, depth: 0)] + tree($0.id, depth: 1) }
            if !lines.isEmpty { sections.append(.init(title: "Worn or carried by \(t.name)", subtitle: "", lines: lines)) }
        }
        let loose = unpackedObjects.filter { $0.level != .bag1 }
        sections.append(.init(title: "Not packed yet", subtitle: "",
                              lines: loose.flatMap { [line($0, depth: 0)] + tree($0.id, depth: 1) }))
        let last = objects.filter { $0.packLast && !$0.isPacked }
        if !last.isEmpty {
            sections.append(.init(title: "Before you leave", subtitle: "Things to pack last.",
                                  lines: last.map { PackingList.Line(depth: 0, ticked: false, text: $0.displayName,
                                                                     detail: pathText(of: $0.id)) }))
        }

        var subtitle: [String] = []
        if let s = startDate {
            var d = dateFormatter.string(from: s)
            if let e = endDate { d += " – " + dateFormatter.string(from: e) }
            if let n = nights { d += " (\(n) night\(n == 1 ? "" : "s"))" }
            subtitle.append(d)
        }
        let places = destinations.compactMap { Countries.named($0)?.name }
        if !places.isEmpty { subtitle.append(places.joined(separator: ", ")) }
        if !travellers.isEmpty { subtitle.append(travellers.map(\.name).joined(separator: ", ")) }
        return PackingList(title: name, subtitle: subtitle.joined(separator: " · "), sections: sections)
    }
}

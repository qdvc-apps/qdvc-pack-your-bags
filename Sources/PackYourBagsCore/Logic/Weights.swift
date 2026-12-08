import Foundation

public enum GaugeStatus: String, Sendable {
    case noLimit, ok, near, over
}

/// What changed in a bag since its last weigh-in.
public struct ContentsChange: Equatable, Sendable, Identifiable {
    public var objectID: UUID
    public var name: String
    /// Positive: added since; negative: taken out since.
    public var quantityDelta: Int
    public var gramsDelta: Int
    public var id: UUID { objectID }
}

public struct MoveSuggestion: Equatable, Sendable, Identifiable {
    public var objectID: UUID
    public var objectName: String
    public var grams: Int
    public var targetID: UUID
    public var targetName: String
    /// Whether this move alone brings the bag within its allowance.
    public var solvesIt: Bool
    public var id: String { "\(objectID)-\(targetID)" }
}

extension Trip {
    // MARK: Weights

    /// A bag's estimated weight: itself plus everything in it.
    public func forecastGrams(_ id: UUID) -> Int {
        guard let o = object(id) else { return 0 }
        return o.ownWeightGrams + descendants(of: id).reduce(0) { $0 + $1.ownWeightGrams }
    }

    public func weighIns(for bagID: UUID) -> [WeighIn] {
        weighIns.filter { $0.bagID == bagID }.sorted { $0.date < $1.date }
    }

    public func latestWeighIn(for bagID: UUID) -> WeighIn? {
        weighIns(for: bagID).last
    }

    /// The best estimate of what the bag weighs now: the last reading, adjusted by how much the
    /// estimate has changed since; or the estimate alone if it has never been weighed.
    public func estimatedCurrentGrams(_ bagID: UUID) -> Int {
        let forecast = forecastGrams(bagID)
        guard let last = latestWeighIn(for: bagID) else { return forecast }
        return last.grams + (forecast - last.forecastGrams)
    }

    /// The strictest weight limit among the allowances a bag is matched to.
    public func weightLimitGrams(_ bagID: UUID) -> Int? {
        guard let bag = object(bagID) else { return nil }
        return bag.allowanceIDs.compactMap { allowance($0)?.maxWeightGrams }.min()
    }

    public func matchedAllowances(_ bagID: UUID) -> [BagAllowance] {
        guard let bag = object(bagID) else { return [] }
        return bag.allowanceIDs.compactMap { allowance($0) }
    }

    public func gaugeStatus(grams: Int, limit: Int?) -> GaugeStatus {
        guard let limit, limit > 0 else { return .noLimit }
        if grams > limit { return .over }
        if Double(grams) >= Double(limit) * Double(settings.nearLimitPercent) / 100 { return .near }
        return .ok
    }

    public func gaugeStatus(bag bagID: UUID) -> GaugeStatus {
        gaugeStatus(grams: estimatedCurrentGrams(bagID), limit: weightLimitGrams(bagID))
    }

    /// Positive: grams to spare; negative: grams over. Nil without a limit.
    public func headroomGrams(_ bagID: UUID) -> Int? {
        weightLimitGrams(bagID).map { $0 - estimatedCurrentGrams(bagID) }
    }

    public func bagContainsAirTag(_ bagID: UUID) -> Bool {
        descendants(of: bagID).contains { $0.kind == .airTag }
    }

    // MARK: Weigh-ins

    /// What is inside a bag now: object ID → quantity.
    public func contentsSnapshot(_ bagID: UUID) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: descendants(of: bagID).map { ($0.id.uuidString, $0.quantity) })
    }

    @discardableResult
    public mutating func recordWeighIn(bag bagID: UUID, grams: Int, at date: Date = Date()) -> WeighIn {
        let w = WeighIn(bagID: bagID, date: date, grams: grams, contents: contentsSnapshot(bagID),
                        forecastGrams: forecastGrams(bagID))
        weighIns.append(w)
        return w
    }

    public mutating func deleteWeighIn(_ id: UUID) {
        weighIns.removeAll { $0.id == id }
    }

    /// What has gone in or out of a bag since its last weigh-in.
    public func changesSinceLastWeighIn(_ bagID: UUID) -> [ContentsChange] {
        guard let last = latestWeighIn(for: bagID) else { return [] }
        return changes(from: last.contents, to: contentsSnapshot(bagID))
    }

    func changes(from before: [String: Int], to after: [String: Int]) -> [ContentsChange] {
        var out: [ContentsChange] = []
        for key in Set(before.keys).union(after.keys) {
            let delta = (after[key] ?? 0) - (before[key] ?? 0)
            guard delta != 0, let id = UUID(uuidString: key) else { continue }
            let o = object(id)
            out.append(ContentsChange(objectID: id, name: o?.displayName ?? "Removed object",
                                      quantityDelta: delta, gramsDelta: (o?.unitWeightGrams ?? 0) * delta))
        }
        return out.sorted { abs($0.gramsDelta) > abs($1.gramsDelta) }
    }

    // MARK: Suggestions

    /// For a bag over its allowance: things to move to bags that have room.
    public func moveSuggestions(for bagID: UUID, limit maxCount: Int = 3) -> [MoveSuggestion] {
        guard object(bagID) != nil, let headroom = headroomGrams(bagID), headroom < 0 else { return [] }
        let excess = -headroom
        let targets = allLevel1Bags.filter { $0.id != bagID && !isInside($0.id, bagID) && !isInside(bagID, $0.id) }
            .compactMap { t -> (PackObject, Int)? in
                guard let room = headroomGrams(t.id), room > 0 else { return nil }
                return (t, room)
            }
        guard !targets.isEmpty else { return [] }

        // Things directly in the bag, or one level down in its organisers.
        var candidates = children(of: bagID).filter { $0.level != .bag1 }
        for organiser in candidates where organiser.level == .bag2 {
            candidates += children(of: organiser.id)
        }
        let weighed = candidates.map { ($0, forecastGrams($0.id)) }.filter { $0.1 > 0 }
        let solving = weighed.filter { $0.1 >= excess }.sorted { $0.1 < $1.1 }
        let rest = weighed.filter { $0.1 < excess }.sorted { $0.1 > $1.1 }

        var out: [MoveSuggestion] = []
        for (o, grams) in solving + rest {
            let fitting = targets.filter { $0.1 >= grams && canPlace(o.id, at: .inside($0.0.id)).isAllowed
                && !breaksCabinRules(o, goingInto: $0.0.id) }
            guard let best = fitting.max(by: { $0.1 < $1.1 }) else { continue }
            out.append(MoveSuggestion(objectID: o.id, objectName: o.displayName, grams: grams,
                                      targetID: best.0.id, targetName: best.0.displayName,
                                      solvesIt: grams >= excess))
            if out.count == maxCount { break }
        }
        return out
    }
}

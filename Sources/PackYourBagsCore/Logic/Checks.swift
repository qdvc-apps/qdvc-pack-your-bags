import Foundation

public struct TripIssue: Identifiable, Equatable, Sendable {
    public enum Severity: Int, Comparable, Sendable {
        case info = 0, warning = 1, problem = 2
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }

    public enum Category: String, CaseIterable, Sendable {
        case weight, size, plugs, cabinRules, setup

        public var displayName: String {
            switch self {
            case .weight: return "Weight"
            case .size: return "Size"
            case .plugs: return "Plugs and sockets"
            case .cabinRules: return "Cabin rules"
            case .setup: return "Trip setup"
            }
        }
    }

    public var id: String
    public var severity: Severity
    public var category: Category
    public var title: String
    public var detail: String
    public var objectIDs: [UUID]
}

/// How a bag travels on the trip's flights, from the allowances it's matched to.
public struct TravelMode: Equatable, Sendable {
    public var checkedOnSomeFlight: Bool
    public var cabinOnSomeFlight: Bool
    public var known: Bool { checkedOnSomeFlight || cabinOnSomeFlight }
}

extension Trip {
    public func travelMode(ofBag bagID: UUID) -> TravelMode {
        let kinds = matchedAllowances(bagID).map(\.kind)
        return TravelMode(checkedOnSomeFlight: kinds.contains(.checked),
                          cabinOnSomeFlight: kinds.contains { $0.isInCabin })
    }

    /// How an object travels: in its carrying bag's way, or in the cabin when worn.
    public func travelMode(ofObject id: UUID) -> TravelMode {
        if wornBy(id) != nil { return TravelMode(checkedOnSomeFlight: false, cabinOnSomeFlight: true) }
        guard let bag = carryingBag(of: id) else { return TravelMode(checkedOnSomeFlight: false, cabinOnSomeFlight: false) }
        return travelMode(ofBag: bag.id)
    }

    /// Whether moving `o` (with its contents) into a bag would break a cabin rule.
    public func breaksCabinRules(_ o: PackObject, goingInto bagID: UUID) -> Bool {
        let carrier = carryingBag(of: bagID) ?? object(bagID)
        guard let carrier else { return false }
        let mode = travelMode(ofBag: carrier.id)
        let moving = [o] + descendants(of: o.id)
        if mode.checkedOnSomeFlight && moving.contains(where: { $0.kind.isSpareLithiumBattery }) { return true }
        if mode.cabinOnSomeFlight {
            let target = object(bagID)
            if o.kind.isLiquid && target?.kind != .resealableBag { return true }
        }
        return false
    }

    // MARK: All checks

    public func checks() -> [TripIssue] {
        var issues = weightChecks() + sizeChecks() + plugChecks() + cabinChecks() + setupChecks()
        issues.sort { a, b in
            a.severity != b.severity ? a.severity > b.severity : a.category.rawValue < b.category.rawValue
        }
        return issues
    }

    func weightChecks() -> [TripIssue] {
        var out: [TripIssue] = []
        let unit = settings.weightUnit
        for bag in allLevel1Bags {
            guard let limit = weightLimitGrams(bag.id) else { continue }
            let now = estimatedCurrentGrams(bag.id)
            if now > limit {
                out.append(TripIssue(id: "over-\(bag.id)", severity: .problem, category: .weight,
                                     title: "\(bag.displayName) is \(WeightFormat.string(grams: now - limit, unit: unit)) over",
                                     detail: "About \(WeightFormat.string(grams: now, unit: unit, alwaysLarge: true)) against an allowance of \(WeightFormat.string(grams: limit, unit: unit, alwaysLarge: true)).",
                                     objectIDs: [bag.id]))
            } else if gaugeStatus(grams: now, limit: limit) == .near {
                out.append(TripIssue(id: "near-\(bag.id)", severity: .info, category: .weight,
                                     title: "\(bag.displayName) is close to its allowance",
                                     detail: "\(WeightFormat.string(grams: limit - now, unit: unit)) to spare.",
                                     objectIDs: [bag.id]))
            }
        }
        // Allowances shared by more bags than they allow.
        for a in allowances {
            let bags = allLevel1Bags.filter { $0.allowanceIDs.contains(a.id) }
            if bags.count > a.pieces {
                out.append(TripIssue(id: "pieces-\(a.id)", severity: .warning, category: .weight,
                                     title: "\(bags.count) bags share “\(a.name)”",
                                     detail: "It allows \(a.pieces) piece\(a.pieces == 1 ? "" : "s").",
                                     objectIDs: bags.map(\.id)))
            }
        }
        return out
    }

    func sizeChecks() -> [TripIssue] {
        var out: [TripIssue] = []
        for bag in allLevel1Bags {
            let size = bag.dimensions
            for a in matchedAllowances(bag.id) {
                if let maxDims = a.maxDimensionsCm {
                    let fits = zip(size.sortedSides, maxDims.sortedSides).allSatisfy { $0 <= $1 + 0.001 }
                    if !fits {
                        out.append(TripIssue(id: "dims-\(bag.id)-\(a.id)", severity: .warning, category: .size,
                                             title: "\(bag.displayName) may be too big for “\(a.name)”",
                                             detail: "\(size.description) against a limit of \(maxDims.description).",
                                             objectIDs: [bag.id]))
                    }
                }
                if let maxLinear = a.maxLinearCm, size.linear > maxLinear + 0.001 {
                    out.append(TripIssue(id: "linear-\(bag.id)-\(a.id)", severity: .warning, category: .size,
                                         title: "\(bag.displayName) may be too big for “\(a.name)”",
                                         detail: "Its sides add up to \(WeightFormat.decimal(size.linear, places: 0)) cm; the limit is \(WeightFormat.decimal(maxLinear, places: 0)) cm.",
                                         objectIDs: [bag.id]))
                }
            }
        }
        return out
    }

    func plugChecks() -> [TripIssue] {
        var out: [TripIssue] = []
        let plugged = objects.filter { $0.kind.hasPlug }
        for o in plugged where o.options.plugType == nil {
            out.append(TripIssue(id: "plugtype-\(o.id)", severity: .info, category: .plugs,
                                 title: "Choose the plug type of \(o.displayName)",
                                 detail: "Then the app can check it fits the sockets where you're going.",
                                 objectIDs: [o.id]))
        }
        let adapters = objects.filter { $0.kind == .plugAdapter }
        for code in destinations {
            guard let country = Countries.named(code) else { continue }
            let socketList = country.sockets.map(\.rawValue).joined(separator: ", ")
            // Group the devices that need an adapter by plug type.
            var needing: [PlugType: [PackObject]] = [:]
            for o in plugged {
                guard let plug = o.options.plugType else { continue }
                let fits = country.sockets.map { plug.fit(in: $0) }
                if fits.contains(.fits) { continue }
                if let note = fits.compactMap({ f -> String? in if case .mayFit(let n) = f { return n }; return nil }).first {
                    out.append(TripIssue(id: "mayfit-\(o.id)-\(code)", severity: .info, category: .plugs,
                                         title: "\(o.displayName) may fit sockets in \(country.name)",
                                         detail: note, objectIDs: [o.id]))
                    continue
                }
                needing[plug, default: []].append(o)
            }
            for (plug, devices) in needing.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                let suitable = adapters.filter { a in
                    guard let from = a.options.adapterFrom, let to = a.options.adapterTo else { return false }
                    return plug.goesInto(adapterFor: from) && country.sockets.contains(to)
                }
                let names = devices.map(\.displayName).joined(separator: ", ")
                if suitable.isEmpty {
                    let preferred: [SocketType] = [.G, .I, .F]
                    let target = country.sockets.first(where: { preferred.contains($0) }) ?? country.sockets.first
                    out.append(TripIssue(
                        id: "plug-\(plug.rawValue)-\(code)", severity: .warning, category: .plugs,
                        title: "\(plug.shortName) plugs won't fit sockets in \(country.name)",
                        detail: "\(names). Sockets there are Type \(socketList). Pack a \(plug.shortName) → \(target?.displayName ?? "local") adapter.",
                        objectIDs: devices.map(\.id)))
                } else if suitable.allSatisfy({ $0.location == .unpacked }) {
                    out.append(TripIssue(
                        id: "adapter-unpacked-\(plug.rawValue)-\(code)", severity: .info, category: .plugs,
                        title: "Your adapter for \(country.name) isn't packed yet",
                        detail: "\(names) will need \(suitable[0].displayName).",
                        objectIDs: suitable.map(\.id)))
                }
            }
        }
        return out
    }

    func cabinChecks() -> [TripIssue] {
        var out: [TripIssue] = []
        for o in objects {
            let mode = travelMode(ofObject: o.id)
            if o.kind.isSpareLithiumBattery {
                if mode.checkedOnSomeFlight {
                    out.append(TripIssue(id: "battery-checked-\(o.id)", severity: .problem, category: .cabinRules,
                                         title: "\(o.displayName) is in a checked bag",
                                         detail: "Powerbanks and spare lithium batteries must travel in the cabin.",
                                         objectIDs: [o.id]))
                }
                if let wh = o.options.wattHours {
                    if wh > 160 {
                        out.append(TripIssue(id: "battery-160-\(o.id)", severity: .problem, category: .cabinRules,
                                             title: "\(o.displayName) is over 160 Wh",
                                             detail: "About \(Int(wh.rounded())) Wh. Most airlines don't allow it at all.",
                                             objectIDs: [o.id]))
                    } else if wh > 100 {
                        out.append(TripIssue(id: "battery-100-\(o.id)", severity: .warning, category: .cabinRules,
                                             title: "\(o.displayName) needs airline approval",
                                             detail: "About \(Int(wh.rounded())) Wh. Between 100 and 160 Wh, most airlines need you to ask first.",
                                             objectIDs: [o.id]))
                    }
                }
            }
            if o.kind == .laptop && mode.checkedOnSomeFlight {
                out.append(TripIssue(id: "laptop-checked-\(o.id)", severity: .info, category: .cabinRules,
                                     title: "\(o.displayName) is in a checked bag",
                                     detail: "Airlines ask for laptops to travel in the cabin where possible.",
                                     objectIDs: [o.id]))
            }
            if o.kind.isLiquid && mode.cabinOnSomeFlight {
                if let ml = o.options.volumeMillilitres, ml > 100 {
                    out.append(TripIssue(id: "liquid-100-\(o.id)", severity: .problem, category: .cabinRules,
                                         title: "\(o.displayName) is over 100 ml",
                                         detail: "Liquids in cabin baggage are limited to 100 ml per container at most airports.",
                                         objectIDs: [o.id]))
                } else if o.options.volumeMillilitres == nil {
                    out.append(TripIssue(id: "liquid-unknown-\(o.id)", severity: .info, category: .cabinRules,
                                         title: "Check \(o.displayName) is 100 ml or less",
                                         detail: "It travels in the cabin. Enter its volume to have it checked.",
                                         objectIDs: [o.id]))
                }
                if object(o.location.containerID ?? UUID())?.kind != .resealableBag {
                    out.append(TripIssue(id: "liquid-bag-\(o.id)", severity: .warning, category: .cabinRules,
                                         title: "Put \(o.displayName) in the resealable bag",
                                         detail: "Liquids in cabin baggage go in one clear, resealable bag of up to 1 litre.",
                                         objectIDs: [o.id]))
                }
            }
            if o.kind == .waterBottle && mode.cabinOnSomeFlight {
                out.append(TripIssue(id: "bottle-\(o.id)", severity: .info, category: .cabinRules,
                                     title: "Empty \(o.displayName) before security",
                                     detail: "Refill it once you're through.", objectIDs: [o.id]))
            }
        }
        return out
    }

    func setupChecks() -> [TripIssue] {
        var out: [TripIssue] = []
        if destinations.isEmpty && objects.contains(where: { $0.kind.hasPlug }) {
            out.append(TripIssue(id: "no-destinations", severity: .info, category: .setup,
                                 title: "Add your destinations",
                                 detail: "Then the app can check your plugs fit the sockets there.", objectIDs: []))
        }
        if !allowances.isEmpty {
            for bag in rootBags where bag.allowanceIDs.isEmpty {
                out.append(TripIssue(id: "unmatched-\(bag.id)", severity: .info, category: .setup,
                                     title: "Match \(bag.displayName) to an allowance",
                                     detail: "Then it can be checked against the airline's limits.",
                                     objectIDs: [bag.id]))
            }
        }
        return out
    }
}

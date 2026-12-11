import Foundation

public enum SuitcaseSize: String, Codable, CaseIterable, Sendable {
    case cabin, medium, large

    public var displayName: String {
        switch self {
        case .cabin: return "Cabin"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    public var dimensions: Dimensions {
        switch self {
        case .cabin: return Dimensions(width: 36, depth: 23, height: 55)
        case .medium: return Dimensions(width: 44, depth: 27, height: 68)
        case .large: return Dimensions(width: 50, depth: 30, height: 77)
        }
    }

    public var weightGrams: Int {
        switch self {
        case .cabin: return 2400
        case .medium: return 3600
        case .large: return 4500
        }
    }
}

public enum Outerwear: String, Codable, CaseIterable, Sendable {
    case jacket, coat

    public var displayName: String { self == .jacket ? "Jacket" : "Coat" }
}

/// The plug on the end of wired earphones.
public enum EarphoneConnector: String, Codable, CaseIterable, Sendable {
    case jack35, usbC

    public var displayName: String { self == .jack35 ? "3.5 mm jack" : "USB-C" }
}

/// Towels, folded.
public enum TowelSize: String, Codable, CaseIterable, Sendable {
    case small, medium, large

    public var displayName: String {
        switch self {
        case .small: return "Small (hand towel)"
        case .medium: return "Medium (bath towel)"
        case .large: return "Large (beach towel)"
        }
    }

    public var dimensions: Dimensions {
        switch self {
        case .small: return Dimensions(width: 25, depth: 17, height: 3)
        case .medium: return Dimensions(width: 34, depth: 24, height: 5.5)
        case .large: return Dimensions(width: 42, depth: 30, height: 7)
        }
    }

    public var weightGrams: Int {
        switch self {
        case .small: return 150
        case .medium: return 500
        case .large: return 800
        }
    }
}

/// A shirt's fabric.
public enum ClothPattern: String, Codable, CaseIterable, Sendable {
    case plain, checkered

    public var displayName: String { self == .plain ? "Plain" : "Checkered" }
}

/// Whether a Level 1 bag goes in the hold or comes into the cabin.
public enum LuggageClass: String, Codable, CaseIterable, Sendable {
    case checked, cabin

    public var displayName: String { self == .checked ? "Checked" : "Cabin" }
    public var groupTitle: String { self == .checked ? "Checked luggage" : "Cabin luggage" }
}

/// The options that only some kinds use. Every field is optional, so trip
/// files stay readable when fields are added.
public struct ObjectOptions: Codable, Equatable, Hashable, Sendable {
    /// Cables and chargers marked [1] in the spec.
    public var plugType: PlugType?
    /// Plug adapters: the plug they take, and the socket they fit.
    public var adapterFrom: PlugType?
    public var adapterTo: SocketType?
    public var suitcaseSize: SuitcaseSize?
    public var outerwear: Outerwear?
    /// Powerbanks.
    public var capacityMilliampHours: Int?
    /// Liquids.
    public var volumeMillilitres: Int?
    /// A colour of the person's choosing ("#RRGGBB"), used by Other item and any bag.
    public var colourHex: String?
    /// Overrides the kind's size (Other item, or a bag of a particular make).
    public var dimensionsCm: Dimensions?
    /// Wired earphones.
    public var earphoneConnector: EarphoneConnector?
    /// Towels.
    public var towelSize: TowelSize?
    /// Shirts.
    public var pattern: ClothPattern?
    /// Pouches: the second colour of their stripes ("#RRGGBB"); nil means plain.
    public var stripeColourHex: String?
    /// Level 1 bags: checked or cabin, when no allowance says (nil: the kind's usual way).
    public var luggageClass: LuggageClass?

    public init() {}

    /// A powerbank's energy in watt-hours, at the usual 3.7 V cell voltage.
    public var wattHours: Double? {
        capacityMilliampHours.map { Double($0) * 3.7 / 1000 }
    }
}

/// Where an object is: not yet packed, inside a bag, or worn or carried by a traveller.
public enum Location: Hashable, Sendable {
    case unpacked
    case inside(UUID)
    case worn(UUID)

    public var containerID: UUID? {
        if case .inside(let id) = self { return id }
        return nil
    }
}

extension Location: Codable {
    private enum CodingKeys: String, CodingKey { case type, id }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "inside": self = .inside(try c.decode(UUID.self, forKey: .id))
        case "worn": self = .worn(try c.decode(UUID.self, forKey: .id))
        default: self = .unpacked
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .unpacked:
            try c.encode("unpacked", forKey: .type)
        case .inside(let id):
            try c.encode("inside", forKey: .type)
            try c.encode(id, forKey: .id)
        case .worn(let id):
            try c.encode("worn", forKey: .type)
            try c.encode(id, forKey: .id)
        }
    }
}

public struct PackObject: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var kind: ObjectKind
    /// The person's own name for it ("Alice's toothbrush").
    public var name: String
    public var quantity: Int
    public var location: Location
    /// Weight of one unit, when typed or weighed; nil means the kind's estimate.
    public var weightGrams: Int?
    /// Whether `weightGrams` came from a scale rather than being typed.
    public var weightWasWeighed: Bool
    public var ownerID: UUID?
    /// Ticked off as actually packed (separate from where it is planned to go).
    public var isPacked: Bool
    /// Used until departure, so packed last.
    public var packLast: Bool
    public var notes: String
    public var options: ObjectOptions
    /// Level 1 bags: the allowances this bag is matched to (at most one per flight).
    public var allowanceIDs: [UUID]
    /// The named cluster it's grouped in, among the things in the same place.
    public var clusterID: UUID?

    public init(id: UUID = UUID(), kind: ObjectKind, name: String? = nil, quantity: Int = 1,
                location: Location = .unpacked, options: ObjectOptions? = nil) {
        self.id = id
        self.kind = kind
        let opts = options ?? kind.defaultOptions()
        self.name = name ?? PackObject.defaultName(kind, opts)
        self.quantity = max(1, quantity)
        self.location = location
        self.weightGrams = nil
        self.weightWasWeighed = false
        self.ownerID = nil
        self.isPacked = false
        self.packLast = kind.packLastByDefault
        self.notes = ""
        self.options = opts
        self.allowanceIDs = []
        self.clusterID = nil
    }

    public static func defaultName(_ kind: ObjectKind, _ options: ObjectOptions) -> String {
        switch kind {
        case .outerwear: return (options.outerwear ?? .jacket).displayName
        case .suitcase: return "\((options.suitcaseSize ?? .medium).displayName) suitcase"
        default: return kind.displayName
        }
    }

    public var level: ObjectLevel { kind.level }
    public var isBag: Bool { kind.level.isBag }
    public var unitWeightGrams: Int { weightGrams ?? kind.defaultWeightGrams(options) }
    /// This object's own weight (all units), not counting anything inside it.
    public var ownWeightGrams: Int { unitWeightGrams * max(1, quantity) }
    public var dimensions: Dimensions { kind.dimensions(options) }
    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? kind.displayName : trimmed
    }
}

extension PackObject: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, kind, name, quantity, location, weightGrams, weightWasWeighed, ownerID, isPacked, packLast, notes,
             options, allowanceIDs, clusterID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(ObjectKind.self, forKey: .kind)
        options = try c.decodeIfPresent(ObjectOptions.self, forKey: .options) ?? kind.defaultOptions()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? PackObject.defaultName(kind, options)
        // The wireless charging cable took the place of the smart watch charging puck cable (same
        // stored kind): its old default name becomes the new one.
        if kind == .wirelessCharger && name == "Smart watch charging puck cable" { name = kind.displayName }
        quantity = max(1, try c.decodeIfPresent(Int.self, forKey: .quantity) ?? 1)
        location = try c.decodeIfPresent(Location.self, forKey: .location) ?? .unpacked
        weightGrams = try c.decodeIfPresent(Int.self, forKey: .weightGrams)
        weightWasWeighed = try c.decodeIfPresent(Bool.self, forKey: .weightWasWeighed) ?? false
        ownerID = try c.decodeIfPresent(UUID.self, forKey: .ownerID)
        isPacked = try c.decodeIfPresent(Bool.self, forKey: .isPacked) ?? false
        packLast = try c.decodeIfPresent(Bool.self, forKey: .packLast) ?? kind.packLastByDefault
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        allowanceIDs = try c.decodeIfPresent([UUID].self, forKey: .allowanceIDs) ?? []
        clusterID = try c.decodeIfPresent(UUID.self, forKey: .clusterID)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(name, forKey: .name)
        try c.encode(quantity, forKey: .quantity)
        try c.encode(location, forKey: .location)
        try c.encodeIfPresent(weightGrams, forKey: .weightGrams)
        try c.encode(weightWasWeighed, forKey: .weightWasWeighed)
        try c.encodeIfPresent(ownerID, forKey: .ownerID)
        try c.encode(isPacked, forKey: .isPacked)
        try c.encode(packLast, forKey: .packLast)
        try c.encode(notes, forKey: .notes)
        try c.encode(options, forKey: .options)
        try c.encode(allowanceIDs, forKey: .allowanceIDs)
        try c.encodeIfPresent(clusterID, forKey: .clusterID)
    }
}

/// A named group of things in one place (a bag, a traveller, or not packed yet), such as
/// "Night things" inside a suitcase. Shown as a sub-cluster in the 3D views.
public struct ItemCluster: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var location: Location

    public init(id: UUID = UUID(), name: String, location: Location) {
        self.id = id
        self.name = name
        self.location = location
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Cluster" : trimmed
    }
}

public struct Traveller: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Index into the app's palette of traveller colours.
    public var colourIndex: Int

    public init(id: UUID = UUID(), name: String, colourIndex: Int = 0) {
        self.id = id
        self.name = name
        self.colourIndex = colourIndex
    }
}

public struct Flight: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var airline: String
    /// For example "PER → SIN" or "SQ 224".
    public var label: String
    public var date: Date?

    public init(id: UUID = UUID(), airline: String = "", label: String = "", date: Date? = nil) {
        self.id = id
        self.airline = airline
        self.label = label
        self.date = date
    }

    public var displayName: String {
        let parts = [airline, label].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? "Flight" : parts.joined(separator: " ")
    }
}

public enum AllowanceKind: String, Codable, CaseIterable, Sendable {
    case checked, cabin, personalItem, special

    public var displayName: String {
        switch self {
        case .checked: return "Checked"
        case .cabin: return "Cabin"
        case .personalItem: return "Personal item"
        case .special: return "Special item"
        }
    }

    /// Whether a bag with this allowance travels with the passenger.
    public var isInCabin: Bool { self == .cabin || self == .personalItem }
}

public struct BagAllowance: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    /// The flight it applies to; nil applies to the whole trip.
    public var flightID: UUID?
    public var travellerID: UUID?
    public var name: String
    public var kind: AllowanceKind
    public var maxWeightGrams: Int?
    /// Longest side first is not required; sides are compared sorted.
    public var maxDimensionsCm: Dimensions?
    public var maxLinearCm: Double?
    /// How many bags may share this allowance.
    public var pieces: Int

    public init(id: UUID = UUID(), flightID: UUID? = nil, travellerID: UUID? = nil, name: String,
                kind: AllowanceKind = .checked, maxWeightGrams: Int? = nil, maxDimensionsCm: Dimensions? = nil,
                maxLinearCm: Double? = nil, pieces: Int = 1) {
        self.id = id
        self.flightID = flightID
        self.travellerID = travellerID
        self.name = name
        self.kind = kind
        self.maxWeightGrams = maxWeightGrams
        self.maxDimensionsCm = maxDimensionsCm
        self.maxLinearCm = maxLinearCm
        self.pieces = max(1, pieces)
    }
}

/// One reading of the luggage scale.
public struct WeighIn: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var bagID: UUID
    public var date: Date
    public var grams: Int
    /// What was inside at the time: object ID (uuidString) → quantity.
    public var contents: [String: Int]
    /// The app's estimate at the time, to compare with the reading.
    public var forecastGrams: Int

    public init(id: UUID = UUID(), bagID: UUID, date: Date, grams: Int, contents: [String: Int], forecastGrams: Int) {
        self.id = id
        self.bagID = bagID
        self.date = date
        self.grams = grams
        self.contents = contents
        self.forecastGrams = forecastGrams
    }
}

public struct TripSettings: Codable, Equatable, Sendable {
    public var weightUnit: WeightUnit
    /// The gauge turns amber from this share of the allowance.
    public var nearLimitPercent: Int

    public init(weightUnit: WeightUnit = .kilograms, nearLimitPercent: Int = 90) {
        self.weightUnit = weightUnit
        self.nearLimitPercent = nearLimitPercent
    }
}

public struct Trip: Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var name: String
    public var startDate: Date?
    public var endDate: Date?
    /// ISO 3166 two-letter country codes.
    public var destinations: [String]
    public var travellers: [Traveller]
    public var flights: [Flight]
    public var allowances: [BagAllowance]
    public var objects: [PackObject]
    public var clusters: [ItemCluster]
    public var weighIns: [WeighIn]
    public var settings: TripSettings

    public init(name: String = "New Trip") {
        schemaVersion = Trip.currentSchemaVersion
        self.name = name
        startDate = nil
        endDate = nil
        destinations = []
        travellers = []
        flights = []
        allowances = []
        objects = []
        clusters = []
        weighIns = []
        settings = TripSettings()
    }

    /// Nights between the start and end dates, if both are set.
    public var nights: Int? {
        guard let s = startDate, let e = endDate else { return nil }
        let cal = Calendar(identifier: .gregorian)
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: s), to: cal.startOfDay(for: e)).day ?? 0
        return max(0, days)
    }
}

extension Trip: Codable {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, name, startDate, endDate, destinations, travellers, flights, allowances, objects, clusters,
             weighIns, settings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Trip"
        startDate = try c.decodeIfPresent(Date.self, forKey: .startDate)
        endDate = try c.decodeIfPresent(Date.self, forKey: .endDate)
        destinations = try c.decodeIfPresent([String].self, forKey: .destinations) ?? []
        travellers = try c.decodeIfPresent([Traveller].self, forKey: .travellers) ?? []
        flights = try c.decodeIfPresent([Flight].self, forKey: .flights) ?? []
        allowances = try c.decodeIfPresent([BagAllowance].self, forKey: .allowances) ?? []
        objects = try c.decodeIfPresent([PackObject].self, forKey: .objects) ?? []
        clusters = try c.decodeIfPresent([ItemCluster].self, forKey: .clusters) ?? []
        weighIns = try c.decodeIfPresent([WeighIn].self, forKey: .weighIns) ?? []
        settings = try c.decodeIfPresent(TripSettings.self, forKey: .settings) ?? TripSettings()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(startDate, forKey: .startDate)
        try c.encodeIfPresent(endDate, forKey: .endDate)
        try c.encode(destinations, forKey: .destinations)
        try c.encode(travellers, forKey: .travellers)
        try c.encode(flights, forKey: .flights)
        try c.encode(allowances, forKey: .allowances)
        try c.encode(objects, forKey: .objects)
        try c.encode(clusters, forKey: .clusters)
        try c.encode(weighIns, forKey: .weighIns)
        try c.encode(settings, forKey: .settings)
    }
}

public enum TripCodecError: Error, LocalizedError, Equatable {
    case newerVersion(Int)

    public var errorDescription: String? {
        switch self {
        case .newerVersion(let v):
            return "This trip was saved by a newer version of QDVC Pack Your Bags (file format \(v)). Update the app to open it."
        }
    }
}

/// Reading and writing `.packyourbags` files (JSON).
public enum TripCodec {
    public static func encode(_ trip: Trip) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(trip)
    }

    public static func decode(_ data: Data) throws -> Trip {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let trip = try decoder.decode(Trip.self, from: data)
        if trip.schemaVersion > Trip.currentSchemaVersion {
            throw TripCodecError.newerVersion(trip.schemaVersion)
        }
        return trip
    }
}

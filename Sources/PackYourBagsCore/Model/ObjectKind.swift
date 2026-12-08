import Foundation

/// Level 1 bags are the ones an airline counts; Level 2 bags organise things
/// inside them; items are everything else.
public enum ObjectLevel: String, Codable, Sendable {
    case bag1
    case bag2
    case item

    public var isBag: Bool { self != .item }
}

public enum ObjectCategory: String, Codable, CaseIterable, Sendable {
    case bags, organisers, clothing, electronics, toiletries, health, documents, baby, accessories, other

    public var displayName: String {
        switch self {
        case .bags: return "Bags"
        case .organisers: return "Organisers"
        case .clothing: return "Clothing"
        case .electronics: return "Electronics"
        case .toiletries: return "Toiletries"
        case .health: return "Health"
        case .documents: return "Documents"
        case .baby: return "Baby"
        case .accessories: return "Accessories"
        case .other: return "Other"
        }
    }
}

/// Size in centimetres, in the object's resting pose: items lie flat
/// (width across, depth front to back, height = thickness); Level 1 bags
/// stand upright (width across, depth = thickness, height up). The travel pram
/// is the one item that stands: it's shown unfolded, 82 cm long and a metre tall.
public struct Dimensions: Codable, Equatable, Hashable, Sendable {
    public var width: Double
    public var depth: Double
    public var height: Double

    public init(width: Double, depth: Double, height: Double) {
        self.width = width
        self.depth = depth
        self.height = height
    }

    /// The three sides, longest first (for comparing with an allowance's L × W × H).
    public var sortedSides: [Double] { [width, depth, height].sorted(by: >) }
    public var linear: Double { width + depth + height }

    public var description: String {
        func n(_ v: Double) -> String { WeightFormat.decimal(v, places: 1, trimZeros: true) }
        return "\(n(width)) × \(n(depth)) × \(n(height)) cm"
    }
}

/// Every built-in object. Raw values are stored in trip files, so never rename them.
public enum ObjectKind: String, Codable, CaseIterable, Sendable {
    // Level 1 bags
    case weekender, backpack, suitcase, pramBag, slingBag
    // Level 2 bags
    case pouch, resealableBag, documentFolder
    // Items
    case trousers, shirt, underwear, socks, belt, outerwear
    case laptop, iecCable, usbCCable, smallTray, plugAdapter, multiPortCharger, compactUSBPlug, usbFan, powerbank
    case travelPram
    case shampoo, toothpaste, toothbrush, comb, pocketTissues, toiletPaper, faceMask
    case airTag, healthMaterials, penAndPaper, glasses, waterBottle, smartWatch, watchCharger, microfibreCloth
    case simEjectPaperclip
    case passport, vaccinationPapers, hotelBooking, otherDocument
    case other

    public var info: KindInfo { KindInfo.table[self]! }

    public var displayName: String { info.name }
    public var level: ObjectLevel { info.level }
    public var category: ObjectCategory { info.category }
    public var symbolName: String { info.symbol }
    public var colourHex: String { info.colour }
    public var isDocument: Bool { category == .documents }
    public var isLiquid: Bool { self == .shampoo || self == .toothpaste }
    public var isSpareLithiumBattery: Bool { self == .powerbank }
    public var hasPlug: Bool { self == .iecCable || self == .compactUSBPlug }
    public var isConsumable: Bool {
        [.shampoo, .toothpaste, .healthMaterials, .pocketTissues, .toiletPaper, .faceMask].contains(self)
    }
    public var isClothing: Bool { category == .clothing }
    /// Things used until departure: a "pack last" list.
    public var packLastByDefault: Bool {
        [.toothbrush, .toothpaste, .comb, .glasses, .smartWatch, .watchCharger, .compactUSBPlug, .usbCCable].contains(self)
    }

    public func defaultWeightGrams(_ options: ObjectOptions) -> Int {
        switch self {
        case .suitcase: return (options.suitcaseSize ?? .medium).weightGrams
        case .outerwear: return (options.outerwear ?? .jacket) == .coat ? 1500 : 800
        default: return info.grams
        }
    }

    public func dimensions(_ options: ObjectOptions) -> Dimensions {
        if let custom = options.dimensionsCm { return custom }
        switch self {
        case .suitcase: return (options.suitcaseSize ?? .medium).dimensions
        case .outerwear:
            return (options.outerwear ?? .jacket) == .coat
                ? Dimensions(width: 50, depth: 70, height: 5) : Dimensions(width: 49, depth: 52, height: 4)
        default: return info.size
        }
    }

    public func defaultOptions() -> ObjectOptions {
        var o = ObjectOptions()
        switch self {
        case .suitcase: o.suitcaseSize = .medium
        case .outerwear: o.outerwear = .jacket
        case .other: o.colourHex = info.colour
        default: break
        }
        return o
    }

    /// Kinds offered in the Add menu, grouped as shown there.
    public static var menuGroups: [(ObjectCategory, [ObjectKind])] {
        ObjectCategory.allCases.compactMap { cat in
            let kinds = allCases.filter { $0.category == cat }
            return kinds.isEmpty ? nil : (cat, kinds)
        }
    }
}

public struct KindInfo: Sendable {
    public let name: String
    public let level: ObjectLevel
    public let category: ObjectCategory
    /// Estimated weight per unit, in grams.
    public let grams: Int
    public let size: Dimensions
    public let colour: String
    public let symbol: String

    static let table: [ObjectKind: KindInfo] = {
        func k(_ name: String, _ level: ObjectLevel, _ cat: ObjectCategory, _ grams: Int,
               _ w: Double, _ d: Double, _ h: Double, _ colour: String, _ symbol: String) -> KindInfo {
            KindInfo(name: name, level: level, category: cat, grams: grams,
                     size: Dimensions(width: w, depth: d, height: h), colour: colour, symbol: symbol)
        }
        return [
            .weekender: k("Weekender bag", .bag1, .bags, 1000, 50, 26, 30, "#E8B98A", "bag.fill"),
            .backpack: k("Backpack", .bag1, .bags, 900, 30, 18, 45, "#F4A6A6", "backpack.fill"),
            .suitcase: k("Suitcase", .bag1, .bags, 3600, 44, 27, 68, "#9CCBF2", "suitcase.rolling.fill"),
            .pramBag: k("Travel pram bag", .bag1, .bags, 500, 56, 22, 48, "#7D8A99", "case.fill"),
            .slingBag: k("Sling bag", .bag1, .bags, 300, 33, 10, 14, "#B9A2E8", "handbag.fill"),

            .pouch: k("Pouch", .bag2, .organisers, 50, 22, 14, 6, "#F7D07A", "bag"),
            .resealableBag: k("Resealable plastic bag", .bag2, .organisers, 5, 20, 20, 1.5, "#DDF3FF", "drop.fill"),
            .documentFolder: k("Document folder", .bag2, .organisers, 150, 33, 24, 2, "#7FCDBB", "folder.fill"),

            .trousers: k("Trousers", .item, .clothing, 500, 32, 52, 2.6, "#5D7FB8", "figure.walk"),
            .shirt: k("Shirt", .item, .clothing, 200, 26, 32, 3.3, "#A7C7E7", "tshirt.fill"),
            .underwear: k("Underwear", .item, .clothing, 60, 18, 15, 1.6, "#F4C2C2", "tshirt"),
            .socks: k("Socks", .item, .clothing, 50, 15, 14, 2.4, "#F6B26B", "shoeprints.fill"),
            .belt: k("Belt", .item, .clothing, 150, 10, 11.5, 3.6, "#7B5134", "circle.dashed"),
            .outerwear: k("Jacket or coat", .item, .clothing, 800, 49, 52, 4, "#E9967A", "wind.snow"),

            .laptop: k("Laptop", .item, .electronics, 1400, 31, 22, 1.6, "#C9CDD2", "laptopcomputer"),
            .iecCable: k("IEC figure 8 cable", .item, .electronics, 150, 20, 11, 3, "#3A3A3A", "cable.connector"),
            .usbCCable: k("USB-C cable", .item, .electronics, 40, 12, 8, 1.6, "#F2F2F2", "cable.connector.horizontal"),
            .smallTray: k("Small tray", .item, .accessories, 100, 20, 14, 2.5, "#EAD7C3", "tray.fill"),
            .plugAdapter: k("Plug adapter", .item, .electronics, 80, 6, 5, 5, "#FAFAFA", "powerplug.fill"),
            .multiPortCharger: k("Multi-port USB charging block", .item, .electronics, 300, 10, 7, 3, "#EDEDED",
                                 "bolt.fill"),
            .compactUSBPlug: k("Compact USB charging plug", .item, .electronics, 60, 4, 4, 3, "#FFFFFF", "powerplug"),
            .usbFan: k("USB fan", .item, .electronics, 150, 12, 12, 4, "#9ED8C3", "fan.fill"),
            .powerbank: k("Powerbank", .item, .electronics, 300, 15, 7, 1.6, "#4A5568", "battery.100.bolt"),

            .travelPram: k("Travel pram", .item, .baby, 6000, 82, 44, 100, "#C8B6A6", "stroller.fill"),

            .shampoo: k("Shampoo", .item, .toiletries, 100, 4.4, 16.2, 4.4, "#F9C5D1", "drop.fill"),
            .toothpaste: k("Toothpaste", .item, .toiletries, 80, 4, 18, 3, "#FFFFFF", "mouth.fill"),
            .toothbrush: k("Toothbrush", .item, .toiletries, 20, 2, 19, 2, "#7ED9B9", "mouth"),
            .comb: k("Comb", .item, .toiletries, 20, 4, 18, 0.5, "#333F48", "comb.fill"),
            .pocketTissues: k("Pocket tissues", .item, .toiletries, 20, 11, 7, 2.5, "#CDE7F0", "square.stack.fill"),
            .toiletPaper: k("Toilet paper roll", .item, .toiletries, 100, 10, 11, 11, "#FFFFFF", "cylinder.fill"),
            .faceMask: k("Face mask", .item, .toiletries, 5, 17, 10, 0.6, "#CFE8FF", "facemask.fill"),

            .airTag: k("AirTag", .item, .accessories, 11, 3.2, 3.2, 0.8, "#FFFFFF", "airtag.fill"),
            .healthMaterials: k("Health materials", .item, .health, 100, 12, 9, 4, "#FFFFFF", "cross.case.fill"),
            .penAndPaper: k("Pen and paper", .item, .accessories, 50, 15, 21, 1.5, "#FFF6D6", "pencil"),
            .glasses: k("Glasses", .item, .accessories, 30, 14, 6, 2.5, "#2B2230", "eyeglasses"),
            .waterBottle: k("Water bottle", .item, .accessories, 300, 7, 24, 7, "#8FD3C8", "waterbottle.fill"),
            .smartWatch: k("Smart watch", .item, .electronics, 40, 4, 22, 1.2, "#2D2D2D", "applewatch"),
            .watchCharger: k("Smart watch charging puck cable", .item, .electronics, 30, 6, 6, 1, "#FFFFFF",
                             "applewatch.radiowaves.left.and.right"),
            .microfibreCloth: k("Microfibre cloth", .item, .accessories, 10, 15, 15, 0.3, "#FFB5C2", "square.fill"),
            .simEjectPaperclip: k("Paperclip for ejecting SIM card", .item, .accessories, 1, 1, 4, 0.2, "#B0B7BF",
                                  "paperclip"),

            .passport: k("Passport", .item, .documents, 40, 9, 12.5, 0.6, "#2F4A8A", "person.text.rectangle"),
            .vaccinationPapers: k("Vaccination papers", .item, .documents, 10, 14.8, 21, 0.3, "#FFE8A3",
                                  "syringe.fill"),
            .hotelBooking: k("Hotel booking", .item, .documents, 10, 21, 29.7, 0.2, "#FFFFFF", "bed.double.fill"),
            .otherDocument: k("Other document", .item, .documents, 10, 21, 29.7, 0.2, "#F0F0F0", "doc.text.fill"),

            .other: k("Other item", .item, .other, 200, 15, 15, 8, "#C3B1E1", "shippingbox.fill"),
        ]
    }()
}

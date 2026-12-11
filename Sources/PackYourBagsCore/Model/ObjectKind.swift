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
    case bags, organisers, clothing, baby, electronics, toiletries, health, documents, gifts, accessories, other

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
        case .gifts: return "Gifts"
        case .accessories: return "Accessories"
        case .other: return "Other"
        }
    }
}

/// Size in centimetres, in the object's resting pose: items lie flat
/// (width across, depth front to back, height = thickness); Level 1 bags
/// stand upright (width across, depth = thickness, height up). A few items stand
/// rather than lie (the travel pram, shown unfolded; a pack of nappies; a toilet roll;
/// a boxed gift; a baby hat; sneakers): their size is as they stand.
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
    case weekender, backpack, suitcase, pramBag, slingBag, handbag
    // Level 2 bags
    case pouch, resealableBag, documentFolder, garbageBag, laptopSleeve, shoppingBag
    // Items
    case trousers, shirt, underwear, socks, belt, outerwear, flipFlops, sneakers
    case laptop, iecCable, usbCCable, smallTray, plugAdapter, multiPortCharger, compactUSBPlug, usbFan, powerbank
    case travelRouter, portableDrive, wiredEarphones, wirelessEarphones
    case travelPram, babySleepSuit, babyTrousers, babyShirt, babyHat, nappies
    case babySweater, babyJacket, babySneakers, babyWipes
    case giftBoxed, giftSachet
    case luggageScale, coatHanger, sunglasses
    case shampoo, toothpaste, toothbrush, comb, pocketTissues, toiletPaper, faceMask
    case bodyLotion, sunscreen, towel
    case pills, throatLozenges
    case airTag, healthMaterials, penAndPaper, glasses, waterBottle, smartWatch, microfibreCloth
    /// Stored as "watchCharger": it took the place of the smart watch charging puck cable.
    case wirelessCharger = "watchCharger"
    case simEjectPaperclip
    case smartThermometer, shaver, smartphone, wallet
    case wirelessPowerbank, babyChangingMat, ethernetCable, usbCHub
    case analogWatch, nailClippers, vest, keys, padlock
    case passport, vaccinationPapers, hotelBooking, otherDocument, foreignCurrency
    case other

    public var info: KindInfo { KindInfo.table[self]! }

    public var displayName: String { info.name }
    public var level: ObjectLevel { info.level }
    public var category: ObjectCategory { info.category }
    public var symbolName: String { info.symbol }
    public var colourHex: String { info.colour }
    public var isDocument: Bool { category == .documents }
    public var isLiquid: Bool { [.shampoo, .toothpaste, .bodyLotion, .sunscreen].contains(self) }
    public var isSpareLithiumBattery: Bool { self == .powerbank || self == .wirelessPowerbank }
    public var hasPlug: Bool { self == .iecCable || self == .compactUSBPlug }
    public var isConsumable: Bool {
        [.shampoo, .toothpaste, .healthMaterials, .pocketTissues, .toiletPaper, .faceMask, .nappies, .babyWipes,
         .pills, .throatLozenges].contains(self)
    }
    public var isClothing: Bool {
        category == .clothing
            || [.babySleepSuit, .babyTrousers, .babyShirt, .babyHat, .babySweater, .babyJacket, .babySneakers]
                .contains(self)
    }
    /// Shirts can be plain or checkered.
    public var supportsPattern: Bool { self == .shirt || self == .babyShirt }
    /// Pouches can be striped, in their colour and a second one.
    public var supportsStripes: Bool { self == .pouch }

    /// Whether the person can choose this object's colour, and what the colour is called.
    public var colourLabel: String? {
        switch self {
        case .smartWatch: return "Strap colour"
        case .usbFan: return "Accent colour"
        case .travelPram: return "Hood colour"
        case .nappies: return "Packaging colour"
        case .giftBoxed, .giftSachet: return "Wrapping colour"
        case .babyWipes: return "Packaging colour"
        case .pills: return "Pill colour"
        case .sunglasses: return "Frame colour"
        case .smartphone: return "Case colour"
        case .analogWatch: return "Strap colour"
        case .keys: return "Key fob colour"
        case .waterBottle, .comb, .towel, .wiredEarphones, .usbCCable, .shaver, .wallet, .wirelessCharger,
             .smartThermometer, .microfibreCloth, .wirelessPowerbank, .babyChangingMat, .ethernetCable, .smallTray, .powerbank, .padlock,
             .other:
            return "Colour"
        default: return level.isBag || isClothing ? "Colour" : nil
        }
    }

    /// Other words people might search for ("diaper", "stroller", "wifi").
    public var searchTerms: [String] {
        switch self {
        case .weekender: return ["duffel", "duffle", "holdall", "overnight", "carry all"]
        case .suitcase: return ["luggage", "trolley", "case", "roller"]
        case .pramBag: return ["stroller bag", "pushchair bag", "buggy bag"]
        case .slingBag: return ["crossbody", "bum bag", "fanny pack", "chest bag"]
        case .handbag: return ["purse", "tote", "shoulder bag", "pliage", "longchamp"]
        case .pouch: return ["toiletry", "wash bag", "organiser", "organizer", "cube"]
        case .resealableBag: return ["ziplock", "zip lock", "liquids bag", "plastic bag"]
        case .documentFolder: return ["wallet", "papers", "travel documents"]
        case .garbageBag: return ["bin bag", "trash bag", "rubbish bag", "laundry", "dirty clothes"]
        case .flipFlops: return ["thongs", "sandals", "slides", "jandals", "shoes", "footwear"]
        case .sneakers: return ["trainers", "runners", "shoes", "joggers", "footwear"]
        case .wiredEarphones: return ["headphones", "earbuds", "earpods", "audio", "usb-c", "jack"]
        case .wirelessEarphones: return ["airpods", "earbuds", "headphones", "bluetooth", "audio"]
        case .babySweater: return ["jumper", "pullover", "cardigan", "knit"]
        case .babyJacket: return ["coat", "puffer", "parka"]
        case .babySneakers: return ["baby shoes", "trainers", "footwear"]
        case .babyWipes: return ["wipes", "wet wipes", "nappy wipes", "diaper wipes"]
        case .coatHanger: return ["hanger", "clothes hanger"]
        case .sunglasses: return ["shades", "sunnies", "glasses"]
        case .bodyLotion: return ["moisturiser", "moisturizer", "cream", "liquid"]
        case .sunscreen: return ["sunblock", "spf", "sun cream", "liquid"]
        case .towel: return ["bath towel", "beach towel", "hand towel"]
        case .pills: return ["tablets", "medicine", "medication", "capsules", "blister"]
        case .throatLozenges: return ["cough drops", "lozenges", "strepsils", "sore throat", "medicine"]
        case .foreignCurrency: return ["cash", "money", "notes", "coins", "forex", "currency"]
        case .trousers: return ["pants", "jeans", "slacks", "chinos"]
        case .shirt: return ["top", "blouse", "tee", "t-shirt"]
        case .underwear: return ["briefs", "knickers", "undies", "boxers"]
        case .outerwear: return ["jacket", "coat", "parka", "raincoat"]
        case .iecCable: return ["power cord", "mains lead", "c7"]
        case .usbCCable: return ["charging cable", "lead", "cord"]
        case .plugAdapter: return ["travel adapter", "converter", "power adapter"]
        case .multiPortCharger: return ["charger", "gan", "power brick"]
        case .compactUSBPlug: return ["charger", "phone charger", "wall plug"]
        case .powerbank: return ["battery", "power bank", "portable charger"]
        case .travelRouter: return ["wifi", "wi-fi", "router", "network", "ubiquiti", "unifi", "utr"]
        case .portableDrive: return ["ssd", "hard disk", "external drive", "backup", "storage"]
        case .travelPram: return ["stroller", "pushchair", "buggy", "yoyo"]
        case .babySleepSuit: return ["onesie", "romper", "babygrow", "pyjamas", "pajamas", "sleepsuit"]
        case .babyTrousers: return ["baby pants", "leggings"]
        case .babyShirt: return ["baby tee", "baby top", "t-shirt"]
        case .babyHat: return ["beanie", "bonnet", "cap"]
        case .nappies: return ["diapers", "nappy", "diaper"]
        case .giftBoxed: return ["present", "box", "souvenir"]
        case .giftSachet: return ["present", "pouch", "favour", "favor", "souvenir"]
        case .luggageScale: return ["scale", "weigh", "weighing"]
        case .shampoo: return ["conditioner", "body wash", "liquid"]
        case .healthMaterials: return ["first aid", "plasters", "band-aids", "medicine"]
        case .pocketTissues: return ["tissues", "kleenex"]
        case .glasses: return ["spectacles"]
        case .smartWatch: return ["apple watch", "watch"]
        case .simEjectPaperclip: return ["sim tool", "pin"]
        case .wirelessCharger: return ["wireless charger", "charging pad", "phone charger", "charger"]
        case .smartThermometer: return ["thermometer", "temperature", "humidity", "sensor", "smart home"]
        case .shaver: return ["razor", "electric shaver", "portable shaver", "trimmer"]
        case .smartphone: return ["phone", "mobile", "cell phone", "iphone", "android"]
        case .wallet: return ["purse", "billfold", "cards", "card holder"]
        case .wirelessPowerbank: return ["magnetic powerbank", "wireless battery", "battery pack", "power bank",
                                         "portable charger"]
        case .laptopSleeve: return ["laptop case", "laptop bag", "sleeve", "computer case"]
        case .shoppingBag: return ["tote", "grocery bag", "foldable bag", "eco bag", "carrier bag"]
        case .babyChangingMat: return ["changing pad", "nappy mat", "diaper mat", "change mat"]
        case .ethernetCable: return ["lan cable", "network cable", "rj45", "cat6", "patch cable"]
        case .usbCHub: return ["hub", "dongle", "multiport", "usb-c adapter", "hdmi adapter", "docking"]
        case .analogWatch: return ["wristwatch", "watch", "timepiece"]
        case .nailClippers: return ["nail cutter", "clippers", "manicure"]
        case .vest: return ["sweater vest", "sleeveless sweater", "slipover", "tank top", "knit vest", "pullover"]
        case .keys: return ["house keys", "car keys", "keyring", "key ring"]
        case .padlock: return ["lock", "luggage lock", "tsa lock", "combination lock"]
        case .other: return ["souvenir", "misc", "something"]
        default: return []
        }
    }

    /// Whether a search typed in the Add Item picker matches this kind.
    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return ([displayName, category.displayName] + searchTerms).contains { $0.range(of: q, options: opts) != nil }
    }
    /// Things used until departure: a "pack last" list.
    public var packLastByDefault: Bool {
        [.toothbrush, .toothpaste, .comb, .glasses, .smartWatch, .wirelessCharger, .compactUSBPlug, .usbCCable,
         .wirelessEarphones, .smartphone, .wallet, .shaver].contains(self)
    }

    public func defaultWeightGrams(_ options: ObjectOptions) -> Int {
        switch self {
        case .suitcase: return (options.suitcaseSize ?? .medium).weightGrams
        case .outerwear: return (options.outerwear ?? .jacket) == .coat ? 1500 : 800
        case .towel: return (options.towelSize ?? .medium).weightGrams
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
        case .towel: return (options.towelSize ?? .medium).dimensions
        default: return info.size
        }
    }

    public func defaultOptions() -> ObjectOptions {
        var o = ObjectOptions()
        switch self {
        case .suitcase: o.suitcaseSize = .medium
        case .outerwear: o.outerwear = .jacket
        case .wiredEarphones: o.earphoneConnector = .jack35
        case .towel: o.towelSize = .medium
        case .other: o.colourHex = info.colour
        default: break
        }
        return o
    }

    /// Whether a Level 1 bag of this kind usually travels in the hold or in the cabin, when it
    /// isn't matched to an allowance and the person hasn't said.
    public func usualLuggageClass(_ options: ObjectOptions) -> LuggageClass {
        switch self {
        case .suitcase: return (options.suitcaseSize ?? .medium) == .cabin ? .cabin : .checked
        case .pramBag: return .checked
        default: return .cabin
        }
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
            .weekender: k("Weekender bag", .bag1, .bags, 1100, 50, 26, 30, "#3B5B8A", "bag.fill"),
            .backpack: k("Backpack", .bag1, .bags, 900, 30, 18, 45, "#F4A6A6", "backpack.fill"),
            .suitcase: k("Suitcase", .bag1, .bags, 3600, 44, 27, 68, "#9CCBF2", "suitcase.rolling.fill"),
            .pramBag: k("Travel pram bag", .bag1, .bags, 500, 56, 22, 48, "#7D8A99", "case.fill"),
            .slingBag: k("Sling bag", .bag1, .bags, 300, 33, 10, 14, "#B9A2E8", "handbag"),
            .handbag: k("Handbag", .bag1, .bags, 250, 38, 15, 28, "#2B3A55", "handbag.fill"),

            .pouch: k("Pouch", .bag2, .organisers, 50, 22, 14, 6, "#F7D07A", "bag"),
            .resealableBag: k("Resealable plastic bag", .bag2, .organisers, 5, 20, 20, 1.5, "#DDF3FF", "drop.fill"),
            .documentFolder: k("Document folder", .bag2, .organisers, 150, 33, 24, 2, "#7FCDBB", "folder.fill"),
            .garbageBag: k("Garbage bag", .bag2, .organisers, 20, 26, 34, 2.4, "#2B2D31", "trash.fill"),
            .laptopSleeve: k("Laptop sleeve", .bag2, .organisers, 250, 36, 26, 2.5, "#8D99A6", "laptopcomputer"),
            .shoppingBag: k("Reusable shopping bag", .bag2, .organisers, 40, 14, 10, 3.2, "#7DC4A5", "bag.fill"),

            .trousers: k("Trousers", .item, .clothing, 500, 32, 52, 2.6, "#5D7FB8", "figure.walk"),
            .shirt: k("Shirt", .item, .clothing, 200, 26, 32, 3.3, "#A7C7E7", "tshirt.fill"),
            .underwear: k("Underwear", .item, .clothing, 60, 18, 15, 1.6, "#F4C2C2", "tshirt"),
            .socks: k("Socks", .item, .clothing, 50, 15, 14, 2.4, "#F6B26B", "shoeprints.fill"),
            .belt: k("Belt", .item, .clothing, 150, 10, 11.5, 3.6, "#7B5134", "circle.dashed"),
            .outerwear: k("Jacket or coat", .item, .clothing, 800, 49, 52, 4, "#E9967A", "wind.snow"),
            .flipFlops: k("Flip flops", .item, .clothing, 200, 23, 27, 3.2, "#4FB3D9", "beach.umbrella.fill"),
            .sneakers: k("Sneakers", .item, .clothing, 700, 24, 30, 11.5, "#7FA7E8", "shoe.2.fill"),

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
            .travelRouter: k("Travel router", .item, .electronics, 89, 6.5, 9.6, 1.25, "#F4F5F7", "wifi.router.fill"),
            .portableDrive: k("Portable hard drive", .item, .electronics, 180, 8, 11.5, 1.4, "#4A4F57",
                              "externaldrive.fill"),
            .wiredEarphones: k("Wired earphones", .item, .electronics, 20, 9, 10, 1.4, "#F5F5F7", "earbuds"),
            .wirelessEarphones: k("Wireless earphones (in case)", .item, .electronics, 50, 6.1, 4.6, 2.2, "#FAFAFA",
                                  "earbuds.case.fill"),

            .travelPram: k("Travel pram", .item, .baby, 6000, 82, 44, 100, "#C8B6A6", "stroller.fill"),
            .babySleepSuit: k("Baby sleep suit", .item, .baby, 120, 37, 51, 1.9, "#CFE3F7", "moon.zzz.fill"),
            .babyTrousers: k("Baby trousers", .item, .baby, 70, 20, 30, 1.8, "#F6C35B", "figure.walk"),
            .babyShirt: k("Baby shirt", .item, .baby, 60, 27, 26, 1.6, "#F59EB5", "tshirt.fill"),
            .babyHat: k("Baby hat", .item, .baby, 40, 16, 16, 11, "#B79CED", "teddybear.fill"),
            .nappies: k("Pack of nappies", .item, .baby, 1400, 24, 12, 25, "#7FB8F0", "square.stack.3d.up.fill"),
            .babySweater: k("Baby sweater", .item, .baby, 120, 38, 27, 2.2, "#A8D5BA", "tshirt.fill"),
            .babyJacket: k("Baby jacket", .item, .baby, 250, 42, 38, 3.6, "#F28C5B", "cloud.fill"),
            .babySneakers: k("Baby sneakers", .item, .baby, 120, 13, 13, 6.5, "#F6A6C1", "shoe.fill"),
            .babyWipes: k("Baby wet wipes", .item, .baby, 350, 20, 11.5, 5, "#7FC8F8", "drop.circle.fill"),
            .giftBoxed: k("Gift (boxed)", .item, .gifts, 400, 17, 17, 13, "#7FB8F0", "gift.fill"),
            .giftSachet: k("Gift (sachet)", .item, .gifts, 60, 10.5, 13.5, 2.6, "#F28DA8", "gift"),
            .luggageScale: k("Luggage scale", .item, .accessories, 120, 23, 6, 2.8, "#2F3542", "scalemass.fill"),
            .coatHanger: k("Coathanger", .item, .accessories, 40, 42, 21, 1.4, "#FFFFFF", "hanger"),
            .sunglasses: k("Sunglasses", .item, .accessories, 30, 14.5, 6, 4, "#2B2230", "sunglasses.fill"),

            .shampoo: k("Shampoo", .item, .toiletries, 100, 4.4, 16.2, 4.4, "#F9C5D1", "drop.fill"),
            .toothpaste: k("Toothpaste", .item, .toiletries, 80, 4, 18, 3, "#FFFFFF", "mouth.fill"),
            .toothbrush: k("Toothbrush", .item, .toiletries, 20, 2, 19, 2, "#7ED9B9", "mouth"),
            .comb: k("Comb", .item, .toiletries, 20, 4, 18, 0.5, "#333F48", "comb.fill"),
            .pocketTissues: k("Pocket tissues", .item, .toiletries, 20, 11, 7, 2.5, "#CDE7F0", "square.stack.fill"),
            .toiletPaper: k("Toilet paper roll", .item, .toiletries, 100, 11, 11, 10, "#FFFFFF", "cylinder.fill"),
            .faceMask: k("Face mask", .item, .toiletries, 5, 17, 10, 0.6, "#CFE8FF", "facemask.fill"),
            .bodyLotion: k("Body lotion", .item, .toiletries, 250, 6, 22.5, 6, "#F3E3C3", "drop"),
            .sunscreen: k("Sunscreen", .item, .toiletries, 120, 5.6, 18, 3.4, "#FFB347", "sun.max.fill"),
            .towel: k("Towel", .item, .toiletries, 500, 34, 24, 5.5, "#8FD1C9", "rectangle.stack.fill"),

            .airTag: k("AirTag", .item, .accessories, 11, 3.2, 3.2, 0.8, "#FFFFFF", "airtag.fill"),
            .healthMaterials: k("Health materials", .item, .health, 100, 12, 9, 4, "#FFFFFF", "cross.case.fill"),
            .pills: k("Pills", .item, .health, 15, 10, 5.2, 0.9, "#F28D8D", "pills.fill"),
            .throatLozenges: k("Throat lozenges", .item, .health, 40, 9, 6.4, 2.2, "#F4A340", "lungs.fill"),
            .penAndPaper: k("Pen and paper", .item, .accessories, 50, 15, 21, 1.5, "#FFF6D6", "pencil"),
            .glasses: k("Glasses", .item, .accessories, 30, 14, 6, 2.5, "#2B2230", "eyeglasses"),
            .waterBottle: k("Water bottle", .item, .accessories, 300, 7, 24, 7, "#8FD3C8", "waterbottle.fill"),
            .smartWatch: k("Smart watch", .item, .electronics, 40, 4, 22, 1.2, "#9CCBF2", "applewatch"),
            .wirelessCharger: k("Wireless charging cable", .item, .electronics, 60, 13, 7, 1, "#FFFFFF",
                                "bolt.circle.fill"),
            .microfibreCloth: k("Microfibre cloth", .item, .accessories, 10, 15, 15, 0.3, "#FFB5C2", "square.fill"),
            .simEjectPaperclip: k("Paperclip for ejecting SIM card", .item, .accessories, 1, 1, 4, 0.2, "#B0B7BF",
                                  "paperclip"),
            .smartThermometer: k("Smart thermometer", .item, .electronics, 40, 5.4, 5.4, 1.6, "#EEF0F3",
                                 "thermometer.medium"),
            .shaver: k("Shaver", .item, .toiletries, 130, 5, 9, 3.6, "#3A3D44", "mustache.fill"),
            .smartphone: k("Smartphone", .item, .electronics, 190, 7.2, 14.8, 0.85, "#2C2F36", "iphone"),
            .wallet: k("Wallet", .item, .accessories, 90, 11, 9.5, 1.8, "#7B5134", "creditcard.fill"),
            .wirelessPowerbank: k("Wireless powerbank", .item, .electronics, 150, 6.6, 10, 1.4, "#F2F2F4",
                                  "battery.75percent"),
            .babyChangingMat: k("Baby changing mat", .item, .baby, 200, 26, 18, 3, "#B9E0D2", "rectangle.fill"),
            .ethernetCable: k("Ethernet cable", .item, .electronics, 60, 12, 9, 2, "#3E7CC9", "network"),
            .analogWatch: k("Analog watch", .item, .accessories, 45, 4.4, 24, 1.2, "#7B5134", "clock.fill"),
            .nailClippers: k("Nail clippers", .item, .toiletries, 30, 1.6, 6.5, 1.4, "#C7CBD1", "scissors"),
            .vest: k("Vest", .item, .clothing, 250, 42, 56, 1.8, "#8FA9C9", "tshirt"),
            .keys: k("Set of keys", .item, .accessories, 60, 8, 10, 1.2, "#F2A65A", "key.fill"),
            .padlock: k("Combination padlock", .item, .accessories, 50, 3.4, 6.6, 1.6, "#D9483B", "lock.fill"),
            .usbCHub: k("USB-C multiport adapter", .item, .electronics, 80, 11.5, 4.6, 1.4, "#8E949C",
                        "cable.connector"),

            .passport: k("Passport", .item, .documents, 40, 9, 12.5, 0.6, "#2F4A8A", "person.text.rectangle"),
            .vaccinationPapers: k("Vaccination papers", .item, .documents, 10, 14.8, 21, 0.3, "#FFE8A3",
                                  "syringe.fill"),
            .hotelBooking: k("Hotel booking", .item, .documents, 10, 21, 29.7, 0.2, "#FFFFFF", "bed.double.fill"),
            .otherDocument: k("Other document", .item, .documents, 10, 21, 29.7, 0.2, "#F0F0F0", "doc.text.fill"),
            .foreignCurrency: k("Foreign currency (cash)", .item, .documents, 30, 17, 10, 1.3, "#B5D6A7", "banknote.fill"),

            .other: k("Other item", .item, .other, 200, 15, 15, 8, "#C3B1E1", "shippingbox.fill"),
        ]
    }()
}

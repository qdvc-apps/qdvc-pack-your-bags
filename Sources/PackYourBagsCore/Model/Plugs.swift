import Foundation

/// The plug on a device's cable or charger. More types can be added later;
/// the check in `TripChecks` works from `fit(in:)`.
public enum PlugType: String, Codable, CaseIterable, Sendable {
    case typeIEarthed
    case typeIUnearthed
    case typeG
    case typeF

    public var displayName: String {
        switch self {
        case .typeIEarthed: return "Type I (with earth pin)"
        case .typeIUnearthed: return "Type I (no earth pin)"
        case .typeG: return "Type G"
        case .typeF: return "Type F"
        }
    }

    public var shortName: String {
        switch self {
        case .typeIEarthed, .typeIUnearthed: return "Type I"
        case .typeG: return "Type G"
        case .typeF: return "Type F"
        }
    }

    /// How well this plug goes into a socket.
    public func fit(in socket: SocketType) -> PlugFit {
        switch (self, socket) {
        case (.typeIEarthed, .I), (.typeIUnearthed, .I): return .fits
        case (.typeG, .G): return .fits
        case (.typeF, .F): return .fits
        case (.typeF, .E):
            return .mayFit("Type F plugs fit Type E sockets only if they are the CEE 7/7 hybrid (most are): check the plug has a hole for the socket's earth pin.")
        case (.typeF, .K):
            return .mayFit("Danish Type K sockets take Type F plugs, but without earthing.")
        default: return .noFit
        }
    }

    /// Whether this plug goes into an adapter made for `adapterInput` plugs.
    /// An adapter for earthed Type I plugs also takes the two-pin version.
    public func goesInto(adapterFor adapterInput: PlugType) -> Bool {
        if self == adapterInput { return true }
        return self == .typeIUnearthed && adapterInput == .typeIEarthed
    }
}

public enum PlugFit: Equatable, Sendable {
    case fits
    case mayFit(String)
    case noFit
}

/// Socket types, as lettered by the IEC ("World Plugs").
public enum SocketType: String, Codable, CaseIterable, Sendable {
    case A, B, C, D, E, F, G, H, I, J, K, L, M, N, O

    public var displayName: String { "Type \(rawValue)" }
}

public struct Country: Equatable, Sendable, Identifiable {
    public let code: String
    public let name: String
    public let sockets: [SocketType]
    public var id: String { code }
}

/// Socket types by country. Compiled from the IEC's World Plugs list as of
/// 2026; many countries have older sockets of other types too, so the check
/// errs towards a warning.
public enum Countries {
    public static let all: [Country] = {
        let rows: [(String, String, String)] = [
            ("AE", "United Arab Emirates", "CDG"), ("AR", "Argentina", "CI"), ("AT", "Austria", "CF"),
            ("AU", "Australia", "I"), ("BD", "Bangladesh", "CDGK"), ("BE", "Belgium", "CE"),
            ("BN", "Brunei", "G"), ("BR", "Brazil", "CN"), ("CA", "Canada", "AB"),
            ("CH", "Switzerland", "CJ"), ("CL", "Chile", "CL"), ("CN", "China", "ACI"),
            ("CY", "Cyprus", "G"), ("CZ", "Czechia", "CE"), ("DE", "Germany", "CF"),
            ("DK", "Denmark", "CEFK"), ("EG", "Egypt", "CF"), ("ES", "Spain", "CF"),
            ("FI", "Finland", "CF"), ("FJ", "Fiji", "I"), ("FR", "France", "CE"),
            ("GB", "United Kingdom", "G"), ("GR", "Greece", "CF"), ("HK", "Hong Kong", "G"),
            ("HR", "Croatia", "CF"), ("HU", "Hungary", "CF"), ("ID", "Indonesia", "CF"),
            ("IE", "Ireland", "G"), ("IL", "Israel", "CH"), ("IN", "India", "CDM"),
            ("IS", "Iceland", "CF"), ("IT", "Italy", "CFL"), ("JP", "Japan", "AB"),
            ("KE", "Kenya", "G"), ("KH", "Cambodia", "ACG"), ("KR", "South Korea", "CF"),
            ("LA", "Laos", "ABCEF"), ("LK", "Sri Lanka", "DG"), ("MA", "Morocco", "CE"),
            ("MM", "Myanmar", "CDFG"), ("MO", "Macau", "DG"), ("MT", "Malta", "G"),
            ("MU", "Mauritius", "CG"), ("MV", "Maldives", "CDGJKL"), ("MX", "Mexico", "AB"),
            ("MY", "Malaysia", "G"), ("NL", "Netherlands", "CF"), ("NO", "Norway", "CF"),
            ("NP", "Nepal", "CDM"), ("NZ", "New Zealand", "I"), ("PG", "Papua New Guinea", "I"),
            ("PH", "Philippines", "ABC"), ("PK", "Pakistan", "CD"), ("PL", "Poland", "CE"),
            ("PT", "Portugal", "CF"), ("QA", "Qatar", "DG"), ("RO", "Romania", "CF"),
            ("RU", "Russia", "CF"), ("SA", "Saudi Arabia", "ABG"), ("SE", "Sweden", "CF"),
            ("SG", "Singapore", "G"), ("SK", "Slovakia", "CE"), ("TH", "Thailand", "ABCFO"),
            ("TR", "Türkiye", "CF"), ("TW", "Taiwan", "AB"), ("US", "United States", "AB"),
            ("VN", "Vietnam", "ACF"), ("ZA", "South Africa", "CDMN"),
        ]
        return rows.map { code, name, letters in
            Country(code: code, name: name, sockets: letters.compactMap { SocketType(rawValue: String($0)) })
        }
        .sorted { $0.name < $1.name }
    }()

    public static func named(_ code: String) -> Country? {
        all.first { $0.code == code.uppercased() }
    }
}

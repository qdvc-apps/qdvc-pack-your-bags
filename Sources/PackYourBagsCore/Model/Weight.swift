import Foundation

/// Weights are stored as whole grams everywhere, so sums are exact and
/// comparisons with allowances never suffer from floating-point drift.
public enum WeightUnit: String, Codable, CaseIterable, Sendable {
    case kilograms
    case pounds

    public var symbol: String {
        switch self {
        case .kilograms: return "kg"
        case .pounds: return "lb"
        }
    }

    public var gramsPerUnit: Double {
        switch self {
        case .kilograms: return 1000
        case .pounds: return 453.59237
        }
    }
}

public enum WeightFormat {
    /// "12.4 kg", "850 g", "27.3 lb", "4.2 oz". Small weights are shown in
    /// grams (or ounces) unless `alwaysLarge` is set.
    public static func string(grams: Int, unit: WeightUnit, alwaysLarge: Bool = false) -> String {
        let sign = grams < 0 ? "−" : ""
        let g = abs(grams)
        switch unit {
        case .kilograms:
            if !alwaysLarge && g < 1000 {
                return "\(sign)\(g) g"
            }
            return "\(sign)\(decimal(Double(g) / 1000, places: g >= 100_000 ? 0 : 1)) kg"
        case .pounds:
            let ounces = Double(g) / 28.349523125
            if !alwaysLarge && ounces < 16 {
                return "\(sign)\(decimal(ounces, places: ounces < 10 ? 1 : 0)) oz"
            }
            return "\(sign)\(decimal(Double(g) / unit.gramsPerUnit, places: 1)) lb"
        }
    }

    /// A signed difference, "+0.6 kg" or "−120 g".
    public static func delta(grams: Int, unit: WeightUnit) -> String {
        let body = string(grams: abs(grams), unit: unit)
        if grams > 0 { return "+" + body }
        if grams < 0 { return "−" + body }
        return body
    }

    /// The number alone in the large unit, for text fields: "12.4".
    public static func plainNumber(grams: Int, unit: WeightUnit) -> String {
        decimal(Double(grams) / unit.gramsPerUnit, places: 2, trimZeros: true)
    }

    /// Reads what a person types for a weight: "12.4", "12,4", "12.4 kg",
    /// "850 g", "850g", "25 lb", "8 oz". A bare number is in `defaultUnit`.
    public static func parse(_ text: String, defaultUnit: WeightUnit) -> Int? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        s = s.replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty else { return nil }
        let suffixes: [(String, Double)] = [
            ("kg", 1000), ("kgs", 1000), ("g", 1), ("lbs", 453.59237), ("lb", 453.59237), ("oz", 28.349523125),
        ]
        var factor = defaultUnit.gramsPerUnit
        for (suffix, f) in suffixes.sorted(by: { $0.0.count > $1.0.count }) where s.hasSuffix(suffix) {
            let number = String(s.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            // "g" is also the last letter of "kg"; only accept a suffix that leaves a number.
            if Double(number) != nil {
                s = number
                factor = f
                break
            }
        }
        guard let value = Double(s), value.isFinite, value >= 0 else { return nil }
        return Int((value * factor).rounded())
    }

    static func decimal(_ value: Double, places: Int, trimZeros: Bool = false) -> String {
        var text = String(format: "%.\(places)f", value)
        if trimZeros && text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text
    }
}

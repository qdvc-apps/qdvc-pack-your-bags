import AppKit
import SwiftUI

/// Colours from "#RRGGBB" strings, which is how the core and trip files store them.
enum Hex {
    static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return (0.8, 0.8, 0.8) }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    static func nsColor(_ hex: String, alpha: Double = 1) -> NSColor {
        let c = rgb(hex)
        return NSColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(alpha))
    }

    static func cgColor(_ hex: String) -> CGColor {
        let c = rgb(hex)
        return CGColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: 1)
    }

    static func color(_ hex: String) -> Color {
        let c = rgb(hex)
        return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: 1)
    }

    /// Lighter (factor > 1) or darker (factor < 1).
    static func shade(_ hex: String, _ factor: Double) -> String {
        let c = rgb(hex)
        func ch(_ v: Double) -> Int { Int(max(0, min(255, (v * factor * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", ch(c.r), ch(c.g), ch(c.b))
    }

    /// Part way from `a` to `b` (t = 0 is a, 1 is b).
    static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        let x = rgb(a), y = rgb(b)
        func ch(_ u: Double, _ v: Double) -> Int { Int(max(0, min(255, ((u + (v - u) * t) * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", ch(x.r, y.r), ch(x.g, y.g), ch(x.b, y.b))
    }

    static func string(from color: Color) -> String? {
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func ch(_ v: CGFloat) -> Int { Int(max(0, min(255, (v * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", ch(ns.redComponent), ch(ns.greenComponent), ch(ns.blueComponent))
    }
}

/// Pastel colours for travellers (index stored in the trip), matching the app icon's "Sherbet" palette.
enum TravellerPalette {
    static let hexes = ["#F28DA8", "#7FB8F0", "#F6C35B", "#7ED9B9", "#B79CED", "#F59E6C", "#6FCFD6", "#C9A27E"]

    static func hex(_ index: Int) -> String { hexes[((index % hexes.count) + hexes.count) % hexes.count] }
    static func color(_ index: Int) -> Color { Hex.color(hex(index)) }
}

enum Theme {
    static let accent = Color(red: 0.93, green: 0.45, blue: 0.58)
    static let ok = Color(red: 0.20, green: 0.70, blue: 0.40)
    static let near = Color(red: 0.95, green: 0.70, blue: 0.10)
    static let over = Color(red: 0.92, green: 0.30, blue: 0.27)
}

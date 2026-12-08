import Foundation

/// The colour of the table the 3D view is set on. Each theme has a light and a dark palette;
/// the dark one is used when macOS is in Dark Mode. Chosen in the View menu (Table Colour)
/// or the 3D view's palette button, and remembered for all windows.
enum TableTheme: String, CaseIterable, Identifiable {
    case linen, sage, blush, sky, slate, oak

    static let storageKey = "tableTheme"
    static let standard: TableTheme = .linen

    var id: Self { self }

    var title: String {
        switch self {
        case .linen: return "Linen"
        case .sage: return "Sage"
        case .blush: return "Blush"
        case .sky: return "Sky"
        case .slate: return "Slate"
        case .oak: return "Oak"
        }
    }

    /// Colours as "#RRGGBB", so this file needs neither SwiftUI nor AppKit.
    struct Palette: Equatable {
        /// The table.
        var floor: String
        /// The raised platforms the clusters stand on (and the item picker's tiles).
        var platform: String
        var label: String
        var subtitle: String
        /// "Take out" and "Move to" zones.
        var dropZone: String
        /// Under the selected object.
        var selection: String
        /// Under the bag or cluster something is being dragged onto.
        var drop: String
    }

    func palette(dark: Bool) -> Palette {
        let selection = dark ? "#8A4A5E" : "#F7B6C8"
        let drop = dark ? "#2F6B4A" : "#BFE8CF"
        func p(_ floor: String, _ platform: String, _ label: String, _ subtitle: String, _ zone: String) -> Palette {
            Palette(floor: floor, platform: platform, label: label, subtitle: subtitle, dropZone: zone,
                    selection: selection, drop: drop)
        }
        switch (self, dark) {
        case (.linen, false): return p("#DCD3C8", "#EDE7E0", "#4A4440", "#857B73", "#D3DEEC")
        case (.linen, true): return p("#2C2926", "#3D3935", "#E2DBD3", "#A59D95", "#2F3A48")
        case (.sage, false): return p("#C9D4C5", "#E3EADF", "#3E4A3E", "#6F7D6E", "#CFDCEA")
        case (.sage, true): return p("#222A24", "#323C34", "#D5DED2", "#95A393", "#283442")
        case (.blush, false): return p("#E8D2D6", "#F4E6E8", "#5A4148", "#8E737A", "#D6E0EE")
        case (.blush, true): return p("#2D2427", "#3F3237", "#EBD8DD", "#AE969D", "#2E3644")
        case (.sky, false): return p("#C9D8E6", "#E4EDF5", "#3B4A5A", "#6D7E90", "#DDE8D9")
        case (.sky, true): return p("#1D2530", "#2C3744", "#D3E0EC", "#8FA2B5", "#253A33")
        case (.slate, false): return p("#C3C8CF", "#DEE2E7", "#3B4048", "#6C727B", "#D2DDEA")
        case (.slate, true): return p("#222529", "#33373D", "#D6DADF", "#959BA3", "#283443")
        case (.oak, false): return p("#C8A47A", "#E2CBAE", "#4A3524", "#7F6450", "#D9DFE6")
        case (.oak, true): return p("#2F241B", "#45362A", "#EAD8C2", "#AA9580", "#2F3843")
        }
    }
}

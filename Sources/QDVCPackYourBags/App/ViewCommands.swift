import SwiftUI

/// The active window's view state, for menu commands.
struct FocusedTripUIKey: FocusedValueKey {
    typealias Value = TripUIState
}

extension FocusedValues {
    var tripUI: TripUIState? {
        get { self[FocusedTripUIKey.self] }
        set { self[FocusedTripUIKey.self] = newValue }
    }
}

/// View menu: Flatlay ⌘1, Packed ⌘2, Weigh-in ⌘3, Checklist ⌘4, the 3D view's controls,
/// the table colour, and Add Items… (⇧⌘A).
struct ViewCommands: Commands {
    @FocusedValue(\.tripUI) private var ui
    @AppStorage(TableTheme.storageKey) private var theme: TableTheme = TableTheme.standard

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            ForEach(Array(TripUIState.Mode.allCases.enumerated()), id: \.element) { index, mode in
                Toggle(mode.title, isOn: Binding(get: { ui?.mode == mode }, set: { on in
                    if on { ui?.mode = mode }
                }))
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                .disabled(ui == nil)
            }
            Divider()
            Button("Show Everything") {
                ui?.zoom = 1
                ui?.fitRequest += 1
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(ui == nil || !(ui?.mode == .flatlay || ui?.mode == .packed))
            Button("Zoom In") { if let ui { ui.zoom = min(6, ui.zoom * 1.25) } }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(ui == nil || !(ui?.mode == .flatlay || ui?.mode == .packed))
            Button("Zoom Out") { if let ui { ui.zoom = max(0.3, ui.zoom / 1.25) } }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(ui == nil || !(ui?.mode == .flatlay || ui?.mode == .packed))
            Toggle("Look Straight Down", isOn: Binding(get: { ui.map { !$0.angled } ?? false }, set: { down in
                ui?.angled = !down
            }))
            .disabled(ui == nil || !(ui?.mode == .flatlay || ui?.mode == .packed))
            Picker("Table Colour", selection: $theme) {
                ForEach(TableTheme.allCases) { t in Text(t.title).tag(t) }
            }
            Divider()
            Button("Add Items…") { ui?.sheet = .addItem }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(ui == nil)
            Divider()
        }
    }
}

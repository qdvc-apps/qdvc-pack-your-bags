import AppKit
import PackYourBagsCore
import RealityKit
import SwiftUI

/// The RealityKit view. Clicks and drags are delivered through entity-targeted SwiftUI gestures;
/// every object, the table and the mats can receive them (InputTargetComponent + collision).
/// A two-finger scroll (or a mouse wheel) pans, ⌘-scroll and pinching zoom, and right-clicking a
/// thing (found under the pointer as it moves) shows its menu.
struct TripSceneView: View {
    let trip: Trip
    let layout: SceneLayout
    let selection: UUID?
    let angled: Bool
    let zoom: Double
    let fitRequest: Int
    let flyRequest: Int
    let flyTarget: UUID?
    let flyRegion: String?
    let packedColours: Bool
    let viewKey: String
    /// The layout most likely to be shown next, worked out only when needed, so its labels can be
    /// built ahead of the switch.
    let upcoming: () -> SceneLayout
    var onTap: (UUID?) -> Void
    var onDrop: (UUID, DropDestination?) -> Void
    var onZoom: (Double) -> Void
    /// The right-click menu for the object or cluster under the pointer.
    var itemMenu: (UUID) -> AnyView

    @State private var controller = SceneController()
    /// The object or cluster under the pointer, for the right-click menu.
    @State private var hovered: UUID?
    @State private var zoomAtGestureStart: Double?
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(TableTheme.storageKey) private var theme: TableTheme = TableTheme.standard

    private var palette: TableTheme.Palette { theme.palette(dark: colorScheme == .dark) }

    /// The table: the plane y = 0 (a transform whose y-axis is the plane's normal).
    private static let table = matrix_identity_float4x4

    var body: some View {
        GeometryReader { geo in
            let input = SceneInput(trip: trip, layout: layout, selection: selection, angled: angled, zoom: zoom,
                                   fitRequest: fitRequest, flyRequest: flyRequest, flyTarget: flyTarget,
                                   flyRegion: flyRegion, packedColours: packedColours,
                                   viewKey: viewKey, viewSize: geo.size, palette: palette)
            RealityView { content in
                controller.setUpIfNeeded()
                content.add(controller.root)
                // Steps the fly-in, fly-out and suitcase animations, and the selection pin.
                let scene = controller
                scene.frameSubscription = content.subscribe(to: SceneEvents.Update.self, on: nil,
                                                            componentType: nil) { event in
                    MainActor.assumeIsolated { scene.tick(event.deltaTime) }
                }
            } update: { _ in
                controller.update(input)
                controller.prepare(trip: trip, viewKey: viewKey, upcoming: upcoming)
            }
            .gesture(dragGesture)
            .simultaneousGesture(tapGesture)
            .simultaneousGesture(magnifyGesture)
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point):
                    let id = controller.selectableID(at: point, viewSize: geo.size)
                    if id != hovered { hovered = id }
                case .ended:
                    if hovered != nil { hovered = nil }
                }
            }
            .contextMenu {
                if let hovered { itemMenu(hovered) }
            }
            .background(ScrollCatcher { event in scrolled(event) })
        }
        .background(Hex.color(palette.floor))
    }

    /// A two-finger scroll or mouse wheel pans; with ⌘ it zooms.
    private func scrolled(_ event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            let rate = event.hasPreciseScrollingDeltas ? 0.01 : 0.1
            let factor = exp(Double(event.scrollingDeltaY) * rate)
            onZoom(min(6, max(0.3, zoom * factor)))
        } else {
            // A mouse wheel reports lines rather than points.
            let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
            controller.scrollPan(dx: event.scrollingDeltaX * scale, dy: event.scrollingDeltaY * scale)
        }
    }

    private var tapGesture: some Gesture {
        SpatialTapGesture()
            .targetedToAnyEntity()
            .onEnded { value in
                onTap(controller.selectableID(for: value.entity))
            }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .targetedToAnyEntity()
            .onChanged { value in
                let start = value.unproject(value.startLocation, from: .local, to: .scene, ontoPlane: Self.table)
                let now = value.unproject(value.location, from: .local, to: .scene, ontoPlane: Self.table)
                controller.dragChanged(entity: value.entity, start: start, now: now)
            }
            .onEnded { value in
                let now = value.unproject(value.location, from: .local, to: .scene, ontoPlane: Self.table)
                if let result = controller.endDrag(at: now) {
                    onDrop(result.id, result.target)
                }
            }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let base = zoomAtGestureStart ?? zoom
                if zoomAtGestureStart == nil { zoomAtGestureStart = zoom }
                let scaled: Double = base * Double(value.magnification)
                onZoom(min(6, max(0.3, scaled)))
            }
            .onEnded { _ in zoomAtGestureStart = nil }
    }
}

/// Hands on the scroll-wheel events (two-finger scrolls included) that happen over the area of
/// the view it backs. A local event monitor, so the views on top don't have to pass them on.
struct ScrollCatcher: NSViewRepresentable {
    var onScroll: (NSEvent) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.onScroll = onScroll
    }

    static func dismantleNSView(_ view: CatcherView, coordinator: Void) {
        view.stop()
    }

    final class CatcherView: NSView {
        var onScroll: ((NSEvent) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                let handled = MainActor.assumeIsolated { self?.handle(event) ?? false }
                return handled ? nil : event
            }
        }

        /// Takes a scroll that happens over this view, in its window.
        private func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, !isHiddenOrHasHiddenAncestor,
                  bounds.contains(convert(event.locationInWindow, from: nil)), let onScroll else { return false }
            onScroll(event)
            return true
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Clicks go to the views above.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// The Flatlay and Packed pages: the 3D view with its overlays.
struct SceneScreen: View {
    @Binding var trip: Trip
    @Bindable var ui: TripUIState

    var body: some View {
        let layout = currentLayout
        ZStack {
            TripSceneView(
                trip: trip, layout: layout, selection: ui.selection, angled: ui.angled, zoom: ui.zoom,
                fitRequest: ui.fitRequest, flyRequest: ui.flyRequest, flyTarget: ui.flyTarget,
                flyRegion: ui.flyRegion, packedColours: ui.packedColours,
                viewKey: "\(ui.mode.rawValue)-\(ui.focus?.uuidString ?? "all")-\(ui.grouping.rawValue)",
                upcoming: { upcomingLayout },
                onTap: handleTap, onDrop: handleDrop, onZoom: { ui.zoom = $0 },
                itemMenu: { id in AnyView(SceneItemMenu(id: id, trip: $trip, ui: ui)) })
            if trip.objects.isEmpty {
                EmptyTripView(trip: $trip, ui: ui)
            }
        }
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 6) {
                if ui.mode == .packed { Breadcrumb(trip: trip, ui: ui) }
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(12)
        }
        .overlay(alignment: .bottomLeading) {
            SceneControls(ui: ui).padding(12)
        }
        .overlay(alignment: .bottom) {
            if let notice = ui.notice {
                Text(notice)
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: ui.notice)
        .onChange(of: trip) { _, new in ui.validate(against: new) }
    }

    private var currentLayout: SceneLayout {
        ui.mode == .flatlay ? LayoutEngine.flatlay(trip, grouping: ui.grouping) : LayoutEngine.packed(trip, focus: ui.focus)
    }

    /// The other of Flatlay and Packed (all bags), the view most likely to come next.
    private var upcomingLayout: SceneLayout {
        ui.mode == .flatlay ? LayoutEngine.packed(trip, focus: nil) : LayoutEngine.flatlay(trip, grouping: ui.grouping)
    }

    private var hint: String {
        if ui.mode == .flatlay {
            return "Drag things onto a bag or a cluster to pack them · scroll with two fingers to look around · pinch to zoom"
        }
        if ui.focus == nil {
            return "Click a bag to open it · drag things onto a bag to pack them · scroll with two fingers to look around"
        }
        return "Click a pouch or folder to open it · drag things out to “Take out” to unpack them"
    }

    private func handleTap(_ id: UUID?) {
        guard let id else {
            ui.selection = nil
            return
        }
        guard let o = trip.object(id) else {
            ui.selection = trip.isCluster(id) ? id : nil
            return
        }
        if ui.mode == .packed && o.isBag && id != ui.focus {
            ui.open(id, in: trip)
        } else {
            ui.selection = id
        }
    }

    private func handleDrop(_ id: UUID, _ target: DropDestination?) {
        guard let target, let o = trip.object(id),
              o.location != target.location || trip.clusterID(of: o) != target.clusterID else { return }
        do {
            try trip.move(id, to: target.location, cluster: target.clusterID)
            ui.selection = id
        } catch {
            ui.show(error.localizedDescription)
        }
    }
}

struct Breadcrumb: View {
    let trip: Trip
    @Bindable var ui: TripUIState

    var body: some View {
        HStack(spacing: 4) {
            Button("All bags") { ui.focusPath = [] }
                .buttonStyle(.plain)
                .fontWeight(ui.focusPath.isEmpty ? .semibold : .regular)
            ForEach(Array(ui.focusPath.enumerated()), id: \.element) { index, id in
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                Button(trip.object(id)?.displayName ?? "Bag") {
                    ui.focusPath = Array(ui.focusPath.prefix(index + 1))
                }
                .buttonStyle(.plain)
                .fontWeight(index == ui.focusPath.count - 1 ? .semibold : .regular)
            }
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
    }
}

struct SceneControls: View {
    @Bindable var ui: TripUIState
    @AppStorage(TableTheme.storageKey) private var theme: TableTheme = TableTheme.standard

    var body: some View {
        HStack(spacing: 10) {
            Button { ui.zoom = max(0.3, ui.zoom / 1.25) } label: { Image(systemName: "minus.magnifyingglass") }
                .help("Zoom out")
            Button { ui.zoom = min(6, ui.zoom * 1.25) } label: { Image(systemName: "plus.magnifyingglass") }
                .help("Zoom in")
            Button {
                ui.zoom = 1
                ui.fitRequest += 1
            } label: { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass") }
                .help("Show everything")
            Divider().frame(height: 16)
            Button { ui.angled.toggle() } label: {
                Image(systemName: ui.angled ? "view.3d" : "square.grid.2x2")
            }
            .help(ui.angled ? "Look straight down" : "Look at an angle")
            Menu {
                Picker("Table Colour", selection: $theme) {
                    ForEach(TableTheme.allCases) { t in Text(t.title).tag(t) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "paintpalette")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Table colour (dark automatically in Dark Mode)")
            Button { ui.packedColours.toggle() } label: {
                Image(systemName: ui.packedColours ? "checkmark.circle.fill" : "checkmark.circle")
                    .foregroundStyle(ui.packedColours ? Theme.ok : Color.primary)
            }
            .help(ui.packedColours ? "Show things in their own colours"
                  : "Show what's ticked off: packed things in green, everything else in grey")
            if ui.mode == .flatlay {
                Divider().frame(height: 16)
                Picker("Group", selection: $ui.grouping) {
                    ForEach(FlatlayGrouping.allCases, id: \.self) { g in Text(g.displayName).tag(g) }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .labelsHidden()
                .help("How to group the flatlay")
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// The right-click menu for something in the 3D view: an object's, or a named cluster's.
struct SceneItemMenu: View {
    let id: UUID
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        if trip.isCluster(id) {
            ClusterContextMenu(id: id, trip: $trip, ui: ui, origin: .scene)
        } else {
            ObjectContextMenu(id: id, trip: $trip, ui: ui, origin: .scene)
        }
    }
}

struct EmptyTripView: View {
    @Binding var trip: Trip
    let ui: TripUIState

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "suitcase.rolling.fill")
                .font(.system(size: 44))
                .foregroundStyle(Hex.color("#7FB8F0"))
            Text("Let's pack!").font(.title2.weight(.semibold))
            Text("Add bags and things with the + button in the toolbar, or start with a few essentials.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 320)
            HStack {
                Button("Add Items…") { ui.sheet = .addItem }
                Button("Add a Starter Set") { trip.addStarterSet() }
                    .buttonStyle(.borderedProminent)
            }
            Button("Trip Details…") { ui.sheet = .tripDetails }
                .buttonStyle(.link)
        }
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

extension Trip {
    /// A suitcase and a backpack with a few organisers and essentials, to get going.
    mutating func addStarterSet() {
        let suitcase = add(.suitcase)
        let backpack = add(.backpack)
        let toiletries = add(.pouch, name: "Toiletries", at: .inside(suitcase))
        add(.toothbrush, at: .inside(toiletries))
        add(.toothpaste, at: .inside(toiletries))
        add(.comb, at: .inside(toiletries))
        add(.shirt, at: .inside(suitcase))
        add(.trousers, at: .inside(suitcase))
        add(.socks, at: .inside(suitcase))
        add(.underwear, at: .inside(suitcase))
        let folder = add(.documentFolder, at: .inside(backpack))
        add(.passport, at: .inside(folder))
        add(.hotelBooking, at: .inside(folder))
        add(.resealableBag, name: "Liquids bag", at: .inside(backpack))
        add(.compactUSBPlug, at: .inside(backpack))
        add(.usbCCable, at: .inside(backpack))
        add(.plugAdapter)
    }
}

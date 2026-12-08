import AppKit
import PackYourBagsCore
import RealityKit

// No SwiftUI import here, so RealityKit's `Material` is unambiguous.

/// Everything the 3D view shows. When nothing in here changes, the scene isn't touched.
struct SceneInput: Equatable {
    var trip: Trip
    var layout: SceneLayout
    var selection: UUID?
    var angled: Bool
    var zoom: Double
    var fitRequest: Int
    var flyRequest: Int
    var flyTarget: UUID?
    /// Mode, focus and grouping: a change means a different view, so the camera starts afresh.
    var viewKey: String
    var viewSize: CGSize
    /// Table, platform and label colours, for the theme and appearance (light or dark).
    var palette: TableTheme.Palette
}

/// Owns the RealityKit entities. Entities are kept per object and moved (animated) when the
/// layout changes, and rebuilt only when the object's look changes.
@MainActor
final class SceneController {
    // Lazy: SwiftUI evaluates `@State` initial values on every view update, so creating a
    // controller must be cheap. The entities are made once, when the view first appears.
    private(set) lazy var root = Entity()
    private lazy var world = Entity()
    private lazy var regionLayer = Entity()
    private lazy var markerLayer = Entity()
    private lazy var camera = PerspectiveCamera()
    private var objectEntities: [UUID: Entity] = [:]
    private var objectKeys: [UUID: String] = [:]
    private var last: SceneInput?
    private var pan = SIMD2<Float>(0, 0)
    private var flyZoom: Float = 1
    private var isSetUp = false
    private var floor: ModelEntity?
    private var palette = TableTheme.standard.palette(dark: false)

    private enum DragState {
        case object(id: UUID, entity: Entity, offset: SIMD3<Float>, baseY: Float)
        case pan(grab: SIMD3<Float>)
    }

    private var drag: DragState?


    func setUpIfNeeded() {
        guard !isSetUp else { return }
        isSetUp = true

        let floor = ModelEntity(mesh: .generatePlane(width: 40, depth: 40),
                                materials: [Builder.material(palette.floor, roughness: 0.95)])
        self.floor = floor
        floor.name = "floor"
        floor.position = [0, -0.0005, 0]
        floor.components.set(CollisionComponent(shapes: [.generateBox(width: 40, height: 0.001, depth: 40)]))
        floor.components.set(InputTargetComponent())
        root.addChild(floor)

        let sun = DirectionalLight()
        sun.light.intensity = 2600
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 10, depthBias: 1.5)
        sun.look(at: [0, 0, 0], from: [-1.2, 3.2, 1.9], relativeTo: nil)
        root.addChild(sun)
        let fill = DirectionalLight()
        fill.light.intensity = 900
        fill.look(at: [0, 0, 0], from: [1.6, 2.0, -1.2], relativeTo: nil)
        root.addChild(fill)

        camera.camera.fieldOfViewInDegrees = 30
        camera.camera.near = 0.02
        camera.camera.far = 80
        camera.look(at: [0, 0, 0], from: [0, 1.6, 1.4], relativeTo: nil)
        root.addChild(camera)

        root.addChild(regionLayer)
        root.addChild(markerLayer)
        root.addChild(world)
    }

    // MARK: Updating

    func update(_ input: SceneInput) {
        guard input != last else { return }
        let previous = last
        last = input

        let sameView = previous?.viewKey == input.viewKey
        let paletteChanged = previous?.palette != input.palette
        if paletteChanged {
            palette = input.palette
            floor?.model?.materials = [Builder.material(palette.floor, roughness: 0.95)]
        }
        if previous == nil || previous?.layout != input.layout || previous?.trip != input.trip {
            syncObjects(input, animated: previous != nil && sameView)
        }
        if previous?.layout.regions != input.layout.regions || paletteChanged {
            syncRegions(input.layout)
        }
        updateSelection(input)

        if !sameView || previous?.fitRequest != input.fitRequest {
            pan = .zero
            flyZoom = 1
        }
        if previous?.zoom != input.zoom { flyZoom = 1 }
        if let id = input.flyTarget, previous?.flyRequest != input.flyRequest, let p = input.layout.placement(for: id) {
            let c = centre(of: input.layout)
            pan = [Float(p.x) - c.x, Float(p.z) - c.y]
            let span = Float(max(input.layout.maxX - input.layout.minX, input.layout.maxZ - input.layout.minZ))
            flyZoom = max(1, min(3, span / 0.9))
        }

        let reframe = previous == nil || !sameView || boundsKey(previous!.layout) != boundsKey(input.layout)
            || previous?.angled != input.angled || previous?.zoom != input.zoom
            || previous?.viewSize != input.viewSize || previous?.fitRequest != input.fitRequest
            || previous?.flyRequest != input.flyRequest
        if reframe {
            let zoomOnly = previous != nil && sameView && previous?.zoom != input.zoom
                && previous?.angled == input.angled && previous?.viewSize == input.viewSize
            let duration: Double = previous == nil || previous?.viewSize != input.viewSize ? 0 : (zoomOnly ? 0.12 : 0.45)
            frameCamera(input, duration: duration)
        }
    }

    private func boundsKey(_ l: SceneLayout) -> [Int] {
        [l.minX, l.minZ, l.maxX, l.maxZ, l.maxHeight].map { Int(($0 * 20).rounded()) }
    }

    private func centre(of l: SceneLayout) -> SIMD2<Float> {
        [Float(l.minX + l.maxX) / 2, Float(l.minZ + l.maxZ) / 2]
    }

    private func modelKey(_ o: PackObject, pose: RestPose, airTag: Bool) -> String {
        "\(o.kind.rawValue)|\(o.options)|\(o.level == .item ? min(max(o.quantity, 1), 5) : 1)|\(pose.rawValue)|\(airTag)"
    }

    private func syncObjects(_ input: SceneInput, animated: Bool) {
        var seen = Set<UUID>()
        for p in input.layout.placements {
            guard let o = input.trip.object(p.objectID) else { continue }
            seen.insert(o.id)
            let airTag = o.level == .bag1 && input.trip.bagContainsAirTag(o.id)
            let key = modelKey(o, pose: p.pose, airTag: airTag)
            let target = transform(for: p)
            if let e = objectEntities[o.id], objectKeys[o.id] == key {
                if e.position != target.translation || e.orientation != target.rotation {
                    if animated {
                        e.move(to: target, relativeTo: world, duration: 0.35, timingFunction: .easeInOut)
                    } else {
                        e.transform = target
                    }
                }
            } else {
                objectEntities[o.id]?.removeFromParent()
                let e = makeEntity(o, pose: p.pose, airTag: airTag)
                e.transform = target
                world.addChild(e)
                objectEntities[o.id] = e
                objectKeys[o.id] = key
            }
        }
        for (id, e) in Array(objectEntities) where !seen.contains(id) {
            e.removeFromParent()
            objectEntities[id] = nil
            objectKeys[id] = nil
        }
    }

    private func makeEntity(_ o: PackObject, pose: RestPose, airTag: Bool) -> Entity {
        let e = Entity()
        e.name = "obj:" + o.id.uuidString
        let unit = ModelFactory.model(for: o, pose: pose)
        let count = o.level == .item ? min(max(o.quantity, 1), 5) : 1
        let step = Float(max(o.dimensions.height, 0.2)) / 100
        for i in 0..<count {
            let copy = i == 0 ? unit : unit.clone(recursive: true)
            let side: Float = i % 2 == 0 ? 1 : -1
            copy.position = [Float(i % 2) * 0.004, Float(i) * step, -Float(i % 2) * 0.003]
            copy.orientation = simd_quatf(angle: Float(i) * 0.05 * side, axis: [0, 1, 0])
            e.addChild(copy)
        }
        if airTag {
            let top = Float(LayoutEngine.posedSize(o, pose).height)
            let badge = ModelEntity(mesh: .generateCylinder(height: 0.008, radius: 0.022),
                                    materials: [Builder.material("#FFFFFF", roughness: 0.3)])
            badge.position = [0, top + 0.07, 0]
            let dot = ModelEntity(mesh: .generateCylinder(height: 0.009, radius: 0.016),
                                  materials: [Builder.material(ModelFactory.metal, roughness: 0.2, metallic: true)])
            badge.addChild(dot)
            e.addChild(badge)
        }
        e.generateCollisionShapes(recursive: true)
        e.components.set(InputTargetComponent())
        return e
    }

    /// Every model is built in its resting pose (the open suitcase is its own model), so a
    /// placement only moves it: onto (x, z), raised to the platform it stands on.
    private func transform(for p: Placement) -> Transform {
        Transform(scale: [1, 1, 1], rotation: simd_quatf(angle: 0, axis: [0, 1, 0]),
                  translation: [Float(p.x), Float(p.y), Float(p.z)])
    }

    // MARK: Regions and labels

    private func syncRegions(_ layout: SceneLayout) {
        for child in Array(regionLayer.children) { child.removeFromParent() }
        let platform = Float(LayoutEngine.platformHeight)
        for r in layout.regions {
            // Clusters stand on a grey platform; drop zones are flat blue mats.
            let surface: Float
            if r.isDropZone {
                let mat = ModelEntity(mesh: .generatePlane(width: Float(r.width), depth: Float(r.depth), cornerRadius: 0.03),
                                      materials: [Builder.material(palette.dropZone, roughness: 0.9)])
                mat.position = [Float(r.centreX), 0.0006, Float(r.centreZ)]
                regionLayer.addChild(mat)
                surface = 0.0006
            } else {
                let slab = ModelEntity(mesh: .generateBox(width: Float(r.width), height: platform, depth: Float(r.depth),
                                                          cornerRadius: platform * 0.45),
                                       materials: [Builder.material(palette.platform, roughness: 0.85)])
                slab.position = [Float(r.centreX), platform / 2, Float(r.centreZ)]
                regionLayer.addChild(slab)
                surface = platform
            }

            let x = Float(r.minX) + 0.025
            let baselineZ = r.labelEdge == .back ? Float(r.minZ) + 0.048 : Float(r.maxZ) - 0.024
            let maxWidth = Float(r.width) - 0.05
            let title = label(r.title, size: 0.03, colour: palette.label, weight: .semibold, maxWidth: maxWidth)
            title.position = [x, surface + 0.0006, baselineZ]
            regionLayer.addChild(title)
            let used = title.model?.mesh.bounds.extents.x ?? 0
            if !r.subtitle.isEmpty && used + 0.08 < maxWidth {
                let sub = label(r.subtitle, size: 0.022, colour: palette.subtitle, weight: .regular,
                                maxWidth: maxWidth - used - 0.02)
                sub.position = [x + used + 0.02, surface + 0.0006, baselineZ]
                regionLayer.addChild(sub)
            }
        }
    }

    private func label(_ text: String, size: Float, colour: String, weight: NSFont.Weight, maxWidth: Float) -> ModelEntity {
        // Roughly 0.55 em per character; trim long names rather than spill off the mat.
        let fits = max(3, Int(maxWidth / (size * 0.56)))
        let shown = text.count > fits ? String(text.prefix(fits - 1)) + "…" : text
        let mesh = MeshResource.generateText(shown, extrusionDepth: 0.0004,
                                             font: .systemFont(ofSize: CGFloat(size), weight: weight),
                                             containerFrame: .zero, alignment: .left, lineBreakMode: .byTruncatingTail)
        let e = ModelEntity(mesh: mesh, materials: [Builder.material(colour, roughness: 1)])
        // Text is laid out in the x–y plane; lay it flat on the table, reading towards the viewer.
        e.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        return e
    }

    // MARK: Selection and drop highlights

    private func plate(for width: Double, _ depth: Double, colour: String) -> ModelEntity {
        ModelEntity(mesh: .generatePlane(width: Float(width), depth: Float(depth), cornerRadius: 0.012),
                    materials: [Builder.material(colour, roughness: 0.8)])
    }

    private func updateSelection(_ input: SceneInput) {
        markerLayer.children.filter { $0.name == "selection" }.forEach { $0.removeFromParent() }
        guard let id = input.selection, let p = input.layout.placement(for: id) else { return }
        let m = plate(for: p.footprintWidth + 0.025, p.footprintDepth + 0.025, colour: palette.selection)
        m.name = "selection"
        m.position = [Float(p.x), Float(p.y) + 0.001, Float(p.z)]
        markerLayer.addChild(m)
    }

    private func showDropTarget(_ target: Location?, layout: SceneLayout) {
        markerLayer.children.filter { $0.name == "drop" }.forEach { $0.removeFromParent() }
        guard let target else { return }
        var rect: (x: Double, z: Double, w: Double, d: Double, y: Double)?
        if case .inside(let bag) = target, let p = layout.placement(for: bag) {
            rect = (p.x, p.z, p.footprintWidth + 0.04, p.footprintDepth + 0.04, p.y)
        } else if let r = layout.regions.first(where: { $0.dropTarget == target }) {
            rect = (r.centreX, r.centreZ, r.width, r.depth, r.isDropZone ? 0 : LayoutEngine.platformHeight)
        }
        guard let rect else { return }
        let m = plate(for: rect.w, rect.d, colour: palette.drop)
        m.name = "drop"
        m.position = [Float(rect.x), Float(rect.y) + 0.0009, Float(rect.z)]
        markerLayer.addChild(m)
    }

    // MARK: Camera

    private func frameCamera(_ input: SceneInput, duration: Double) {
        let l = input.layout
        let c = centre(of: l)
        let halfW = Float(l.maxX - l.minX) / 2 + 0.06
        let halfD = Float(l.maxZ - l.minZ) / 2 + 0.06
        let pitch: Float = input.angled ? 0.93 : 1.43
        let vfov: Float = 30 * .pi / 180
        let width = Float(max(input.viewSize.width, 100))
        let height = Float(max(input.viewSize.height, 100))
        let tanV: Float = tan(vfov / 2)
        let tanH: Float = tanV * width / height
        let tallest = Float(l.maxHeight)
        let distW: Float = halfW / tanH
        let distD: Float = (halfD * sin(pitch) + tallest * cos(pitch)) / tanV
        let fit: Float = max(distW, distD, 0.35) * 1.05
        let zoom: Float = max(0.2, Float(input.zoom) * flyZoom)
        let dist: Float = fit / zoom
        let target = SIMD3<Float>(c.x + pan.x, tallest * 0.25, c.y + pan.y)
        let eye: SIMD3<Float> = target + SIMD3<Float>(0, sin(pitch), cos(pitch)) * dist
        let probe = Entity()
        probe.look(at: target, from: eye, relativeTo: nil)
        if duration > 0 {
            camera.move(to: probe.transform, relativeTo: nil, duration: duration, timingFunction: .easeInOut)
        } else {
            camera.transform = probe.transform
        }
    }

    // MARK: Picking and dragging

    func objectID(for entity: Entity) -> UUID? {
        var current: Entity? = entity
        while let e = current {
            if e.name.hasPrefix("obj:") { return UUID(uuidString: String(e.name.dropFirst(4))) }
            current = e.parent
        }
        return nil
    }

    /// `start` and `now` are the pointer's positions on the table.
    func dragChanged(entity: Entity, start: SIMD3<Float>?, now: SIMD3<Float>?) {
        guard let now else { return }
        if drag == nil {
            guard let start else { return }
            if let id = objectID(for: entity), let e = objectEntities[id] {
                drag = .object(id: id, entity: e, offset: [e.position.x - start.x, 0, e.position.z - start.z],
                               baseY: e.position.y)
            } else {
                drag = .pan(grab: start)
            }
        }
        switch drag {
        case .object(let id, let e, let offset, let baseY):
            e.position = [now.x + offset.x, baseY + 0.03, now.z + offset.z]
            if let last {
                showDropTarget(LayoutEngine.dropTarget(in: last.layout, trip: last.trip, x: Double(now.x),
                                                       z: Double(now.z), dragging: id), layout: last.layout)
            }
        case .pan(let grab):
            let delta = grab - now
            pan += [delta.x, delta.z]
            if let last { frameCamera(last, duration: 0) }
        case nil:
            break
        }
    }

    /// Ends a drag. Returns the dragged object and where it was dropped (nil: nowhere useful).
    /// The object glides back to its place; if the trip changes, the next update moves it on.
    func endDrag(at now: SIMD3<Float>?) -> (id: UUID, target: Location?)? {
        defer {
            drag = nil
            showDropTarget(nil, layout: last?.layout ?? .empty)
        }
        guard case .object(let id, let e, _, _) = drag, let last else { return nil }
        var target: Location?
        if let now {
            target = LayoutEngine.dropTarget(in: last.layout, trip: last.trip, x: Double(now.x), z: Double(now.z),
                                             dragging: id)
        }
        if let p = last.layout.placement(for: id) {
            e.move(to: transform(for: p), relativeTo: world, duration: 0.25, timingFunction: .easeInOut)
        }
        return (id, target)
    }
}

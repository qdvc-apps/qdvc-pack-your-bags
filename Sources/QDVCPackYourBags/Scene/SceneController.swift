import AppKit
import os
import PackYourBagsCore
import RealityKit

// No SwiftUI import here, so RealityKit's `Material` is unambiguous.

/// Everything the 3D view shows. When nothing in here changes, the scene isn't touched.
struct SceneInput: Equatable {
    var trip: Trip
    var layout: SceneLayout
    /// An object or a named cluster.
    var selection: UUID?
    var angled: Bool
    var zoom: Double
    var fitRequest: Int
    var flyRequest: Int
    var flyTarget: UUID?
    /// A region (a bag's mat) to frame rather than `flyTarget`, when the layout has it.
    var flyRegion: String?
    /// Everything in grey, except what's ticked off as packed, in green.
    var packedColours: Bool
    /// Mode, focus and grouping: a change means a different view, so the camera starts afresh.
    var viewKey: String
    var viewSize: CGSize
    /// Table, platform and label colours, for the theme and appearance (light or dark).
    var palette: TableTheme.Palette
}

extension TableTheme.Palette {
    var isDark: Bool {
        let c = Hex.rgb(floor)
        return c.r * 0.3 + c.g * 0.59 + c.b * 0.11 < 0.4
    }

    /// The checked and cabin luggage mats: a shade off the table.
    var mat: String { Hex.shade(floor, isDark ? 1.3 : 0.92) }
    /// Sub-clusters: a shade off their cluster's platform.
    var subPlatform: String { Hex.shade(platform, isDark ? 1.2 : 0.95) }
    /// The pin over the selection.
    var pin: String { isDark ? "#F06C9B" : "#E8508A" }
}

/// How an object is coloured: as it is, or (with the packed colours on) grey, or green when
/// it's ticked off as packed.
enum ObjectTint: Equatable {
    case natural, grey, green
}

/// The tint an object's entity is shown in.
struct TintComponent: Component {
    var tint: ObjectTint
}

/// A model part's own materials, kept while it's shown grey or green.
struct OriginalMaterialsComponent: Component {
    var materials: [any RealityKit.Material]
}

/// Owns the RealityKit entities. Entities are kept per object and animated when the layout
/// changes: between views, things fly into and out of their bags, and suitcases close and
/// stand up (or lie down and open). Entities are rebuilt only when an object's look changes.
///
/// Building models and label meshes is slow, and it happens on the main thread, so a view change
/// that builds many of them stalls the first frames of its animation. So models that leave the
/// table are parked and reused, the models and labels the next view needs are built ahead in idle
/// frames, and in the first frames after a change the animations' clock advances at most `maxStep`
/// per frame, so what's left of the set-up stall doesn't skip the start of the animation.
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
    private var objectPoses: [UUID: RestPose] = [:]
    /// Where things go into and come out of a container, in its own coordinates (for the model shown).
    private var mouths: [UUID: SIMD3<Float>] = [:]
    /// The model key each entity was built for, by entity, so it can be parked and found again.
    private var builtKeys: [ObjectIdentifier: String] = [:]
    /// Models not on the table, kept for reuse: by object, then model key.
    private var parked: [UUID: [String: Entity]] = [:]
    /// Models to build ahead, a few per idle frame.
    private var warmQueue: [(id: UUID, pose: RestPose)] = []
    /// Label meshes, by text, size and weight: `generateText` is slow.
    private var labelMeshCache: [String: MeshResource] = [:]
    /// Regions of the view most likely to be shown next, whose labels are built ahead.
    private var labelQueue: [LayoutRegion] = []
    private var preparedKey: String?
    private var preparedTrip: Trip?
    private var cameraTween: Tween?
    private var stats: TransitionStats?
    private var last: SceneInput?
    private var pan = SIMD2<Float>(0, 0)
    private var flyZoom: Float = 1
    /// The camera's distance from what it looks at, as last framed (for scroll panning).
    private var cameraDistance: Float = 2
    /// The camera's vertical field of view.
    private static let verticalFOV: Float = 30 * .pi / 180
    private var isSetUp = false
    private var floor: ModelEntity?
    private var palette = TableTheme.standard.palette(dark: false)
    private var tweens: [Tween] = []
    private var clock: Double = 0
    private var pin: ModelEntity?
    private var pinColour = ""
    private var pinRest: SIMD3<Float>?
    /// Keeps the per-frame update subscription alive.
    var frameSubscription: Any?

    private enum DragState {
        case object(id: UUID, entity: Entity, offset: SIMD3<Float>, baseY: Float)
    }

    private var drag: DragState?

    /// The most the animations' clock advances in each of the first `absorbingFrames` frames after
    /// a change (a 20 fps frame), so the set-up doesn't eat the start of the animation. Later frames
    /// follow the real time (up to `longestStep`), so a slow frame mid-way doesn't leave things
    /// hanging behind schedule.
    private static let maxStep = 1.0 / 20
    private static let absorbingFrames = 3
    private static let longestStep = 0.25
    private var absorbing = 0
    /// Time spent building ahead in an idle frame.
    private static let warmBudget = 0.004

    private static let signposter = OSSignposter(subsystem: "qdvc.packyourbags.mac", category: "Scene")
    private static let log = Logger(subsystem: "qdvc.packyourbags.mac", category: "Scene")
    /// `defaults write qdvc.packyourbags.mac LogSceneTransitions -bool YES` logs each view change's
    /// frame times, to see whether it was smooth.
    private static let logsTransitions = UserDefaults.standard.bool(forKey: "LogSceneTransitions")

    private struct TransitionStats {
        var setUp: Double
        var frames = 0
        var total = 0.0
        var longest = 0.0
        var slow = 0
        /// Frames longer than 25 ms: when they ended (seconds into the change) and how long they took.
        var long: [(at: Double, length: Double)] = []
        /// Time spent in this class's own code (`tick` and `update`), in all and in the longest frame.
        var ours = 0.0
        var oursLongest = 0.0
    }

    func setUpIfNeeded() {
        if !isSetUp {
            TintComponent.registerComponent()
            OriginalMaterialsComponent.registerComponent()
        }
        guard !isSetUp else { return }
        isSetUp = true

        let floor = ModelEntity(mesh: .generatePlane(width: 60, depth: 60),
                                materials: [Builder.material(palette.floor, roughness: 0.95)])
        self.floor = floor
        floor.name = "floor"
        floor.position = [0, -0.0005, 0]
        floor.components.set(CollisionComponent(shapes: [.generateBox(width: 60, height: 0.001, depth: 60)]))
        floor.components.set(InputTargetComponent())
        root.addChild(floor)

        let sun = DirectionalLight()
        sun.light.intensity = 2600
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 14, depthBias: 1.5)
        sun.look(at: [0, 0, 0], from: [-1.2, 3.2, 1.9], relativeTo: nil)
        root.addChild(sun)
        let fill = DirectionalLight()
        fill.light.intensity = 900
        fill.look(at: [0, 0, 0], from: [1.6, 2.0, -1.2], relativeTo: nil)
        root.addChild(fill)

        camera.camera.fieldOfViewInDegrees = Self.verticalFOV * 180 / .pi
        camera.camera.near = 0.02
        camera.camera.far = 120
        camera.look(at: [0, 0, 0], from: [0, 1.6, 1.4], relativeTo: nil)
        root.addChild(camera)

        root.addChild(regionLayer)
        root.addChild(markerLayer)
        root.addChild(world)
    }

    // MARK: Updating

    func update(_ input: SceneInput) {
        guard input != last else { return }
        let started = ProcessInfo.processInfo.systemUptime
        let signpost = Self.signposter.beginInterval("Scene update")
        defer { Self.signposter.endInterval("Scene update", signpost) }
        let previous = last
        last = input

        let sameView = previous?.viewKey == input.viewKey
        let paletteChanged = previous?.palette != input.palette
        if paletteChanged {
            palette = input.palette
            floor?.model?.materials = [Builder.material(palette.floor, roughness: 0.95)]
        }
        if previous == nil || previous?.layout != input.layout || previous?.trip != input.trip {
            syncObjects(input, previous: previous)
        }
        if previous?.trip != input.trip || previous?.packedColours != input.packedColours {
            for (id, e) in objectEntities {
                if let o = input.trip.object(id) { applyTint(tint(for: o), to: e) }
            }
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
        if previous?.flyRequest != input.flyRequest {
            let l = input.layout
            let c = centre(of: l)
            if let regionID = input.flyRegion, let r = l.regions.first(where: { $0.id == regionID }) {
                // Fill the view with the region (a bag's mat).
                pan = [Float(r.minX + r.width / 2) - c.x, Float(r.minZ + r.depth / 2) - c.y]
                let across = Float((l.maxX - l.minX) / max(r.width, 0.05))
                let deep = Float((l.maxZ - l.minZ) / max(r.depth, 0.05))
                flyZoom = max(1, min(6, min(across, deep) * 0.9))
            } else if let id = input.flyTarget, let p = l.placement(for: id) {
                pan = [Float(p.x) - c.x, Float(p.z) - c.y]
                let span = Float(max(l.maxX - l.minX, l.maxZ - l.minZ))
                flyZoom = max(1, min(3, span / 0.9))
            }
        }

        let reframe = previous == nil || !sameView || boundsKey(previous!.layout) != boundsKey(input.layout)
            || previous?.angled != input.angled || previous?.zoom != input.zoom
            || previous?.viewSize != input.viewSize || previous?.fitRequest != input.fitRequest
            || previous?.flyRequest != input.flyRequest
        if reframe {
            let zoomOnly = previous != nil && sameView && previous?.zoom != input.zoom
                && previous?.angled == input.angled && previous?.viewSize == input.viewSize
            let duration: Double
            if previous == nil || previous?.viewSize != input.viewSize {
                duration = 0
            } else if zoomOnly {
                duration = 0.12
            } else {
                duration = sameView ? 0.45 : 0.9
            }
            frameCamera(input, duration: duration)
        }
        absorbing = Self.absorbingFrames
        if Self.logsTransitions, previous != nil, !sameView {
            stats = TransitionStats(setUp: ProcessInfo.processInfo.systemUptime - started)
        } else if var s = stats {
            let spent = ProcessInfo.processInfo.systemUptime - started
            s.ours += spent
            s.oursLongest = max(s.oursLongest, spent)
            stats = s
        }
    }

    /// Builds ahead the labels of the view most likely to come next (`upcoming`, worked out only
    /// when the trip or the view has changed).
    func prepare(trip: Trip, viewKey: String, upcoming: () -> SceneLayout) {
        guard viewKey != preparedKey || trip != preparedTrip else { return }
        preparedKey = viewKey
        preparedTrip = trip
        labelQueue = upcoming().regions
    }

    private func boundsKey(_ l: SceneLayout) -> [Int] {
        [l.minX, l.minZ, l.maxX, l.maxZ, l.maxHeight].map { Int(($0 * 20).rounded()) }
    }

    private func centre(of l: SceneLayout) -> SIMD2<Float> {
        [Float(l.minX + l.maxX) / 2, Float(l.minZ + l.maxZ) / 2]
    }

    /// Identifies a model's look: when it changes, the model is rebuilt.
    private func modelKey(_ o: PackObject, pose: RestPose, airTag: Bool) -> String {
        modelKeyBase(o, airTag: airTag) + pose.rawValue
    }

    /// The part of `modelKey` that doesn't depend on the pose (describing the options is the slow part).
    private func modelKeyBase(_ o: PackObject, airTag: Bool) -> String {
        "\(o.kind.rawValue)|\(o.options)|\(o.level == .item ? min(max(o.quantity, 1), 5) : 1)|\(airTag)|"
    }

    private func sameTransform(_ e: Entity, _ t: Transform) -> Bool {
        e.position == t.translation && e.orientation == t.rotation && e.scale == t.scale
    }

    // MARK: Objects and their transitions

    private func syncObjects(_ input: SceneInput, previous: SceneInput?) {
        finishAllTweens()
        let animate = previous != nil
        let viewChange = previous != nil && previous?.viewKey != input.viewKey
        let oldTrip = previous?.trip ?? input.trip
        let oldLayout = previous?.layout ?? .empty
        var seen = Set<UUID>()
        var arriving: [(id: UUID, entity: Entity, target: Transform)] = []
        var closing = Set<UUID>(), opening = Set<UUID>()
        /// A view change's arcs are as high as the thing moves across the screen; other moves are nudges.
        func arcHeight(_ e: Entity, to target: Transform) -> Float {
            guard viewChange else { return 0.02 }
            return Self.viewChangeHop(Self.screenTravel(from: e.position, in: oldLayout, to: target.translation,
                                                        in: input.layout))
        }

        for p in input.layout.placements {
            guard let o = input.trip.object(p.objectID) else { continue }
            seen.insert(o.id)
            let airTag = Self.hasAirTag(o, in: input.trip)
            let key = modelKey(o, pose: p.pose, airTag: airTag)
            let target = transform(for: p)
            let oldPose = objectPoses[o.id]
            objectPoses[o.id] = p.pose
            if let e = objectEntities[o.id] {
                if objectKeys[o.id] == key {
                    if !sameTransform(e, target) {
                        if animate {
                            glide(e, to: target, travel: viewChange, hop: arcHeight(e, to: target))
                        } else {
                            e.transform = target
                        }
                    }
                } else if animate, o.kind == .suitcase, oldPose == .open, p.pose == .standing {
                    closing.insert(o.id)
                    objectKeys[o.id] = key
                } else if animate, o.kind == .suitcase, oldPose == .standing, p.pose == .open {
                    opening.insert(o.id)
                    objectKeys[o.id] = key
                } else {
                    let n = takeEntity(o, pose: p.pose, airTag: airTag)
                    n.transform = animate ? e.transform : target
                    world.addChild(n)
                    park(e, for: o.id)
                    show(n, for: o, pose: p.pose)
                    objectKeys[o.id] = key
                    if animate && !sameTransform(n, target) {
                        glide(n, to: target, travel: viewChange, hop: arcHeight(n, to: target))
                    }
                }
            } else {
                let n = takeEntity(o, pose: p.pose, airTag: airTag)
                n.transform = target
                world.addChild(n)
                show(n, for: o, pose: p.pose)
                objectKeys[o.id] = key
                if animate { arriving.append((o.id, n, target)) }
            }
        }

        var leaving: [(id: UUID, entity: Entity)] = []
        for (id, e) in Array(objectEntities) where !seen.contains(id) {
            leaving.append((id, e))
            objectEntities[id] = nil
            objectKeys[id] = nil
            objectPoses[id] = nil
            mouths[id] = nil
        }
        defer {
            pruneParked(input.trip)
            queueWarmUp(input.trip)
        }
        guard animate else {
            for (id, e) in leaving { park(e, for: id) }
            return
        }

        // Things going into a bag, before it closes.
        var intoCount: [UUID: Int] = [:]
        for (id, e) in leaving {
            if let into = nearestShown(id, trips: [input.trip, oldTrip], in: input.layout),
               let container = objectEntities[into] {
                let n = intoCount[into, default: 0]
                intoCount[into] = n + 1
                flyIn(e, into: container, mouth: mouths[into] ?? .zero, delay: min(0.3, Double(n) * 0.03)) { [weak self] in
                    self?.park(e, for: id)
                }
            } else {
                shrinkAway(e) { [weak self] in self?.park(e, for: id) }
            }
        }
        for id in closing {
            guard let o = input.trip.object(id), let p = input.layout.placement(for: id) else { continue }
            let target = transform(for: p)
            let hop = objectEntities[id].map { arcHeight($0, to: target) } ?? 0.02
            closeSuitcase(o, to: target, waitForContents: intoCount[id] != nil,
                          airTag: Self.hasAirTag(o, in: input.trip), hop: hop)
        }
        for id in opening {
            guard let o = input.trip.object(id), let p = input.layout.placement(for: id) else { continue }
            let target = transform(for: p)
            let hop = objectEntities[id].map { arcHeight($0, to: target) } ?? 0.02
            openSuitcase(o, to: target, airTag: Self.hasAirTag(o, in: input.trip), hop: hop)
        }

        // Things coming out of a bag that was on the table, once it's open.
        var outCount: [UUID: Int] = [:]
        for (id, e, target) in arriving {
            if let from = nearestShown(id, trips: [oldTrip, input.trip], in: oldLayout), let container = objectEntities[from] {
                let n = outCount[from, default: 0]
                outCount[from] = n + 1
                let start = opening.contains(from) ? 0.9 : 0.12
                flyOut(e, from: container, mouth: mouths[from] ?? .zero, to: target,
                       delay: start + min(0.4, Double(n) * 0.035))
            } else {
                popIn(e, to: target, delay: 0.15)
            }
        }
    }

    /// The nearest container around an object (in either trip's nesting) that is on the table
    /// in `layout` and still has an entity.
    private func nearestShown(_ id: UUID, trips: [Trip], in layout: SceneLayout) -> UUID? {
        for trip in trips {
            for c in trip.ancestors(of: id) where layout.placement(for: c.id) != nil && objectEntities[c.id] != nil {
                return c.id
            }
        }
        return nil
    }

    // MARK: Models: built, parked and reused

    /// Level 1 bags with an AirTag inside carry a badge.
    private static func hasAirTag(_ o: PackObject, in trip: Trip) -> Bool {
        o.level == .bag1 && trip.bagContainsAirTag(o.id)
    }

    /// The poses an object can be shown in, in any view.
    private static func poses(of o: PackObject) -> [RestPose] {
        guard o.level == .bag1 else { return [.flat] }
        return o.kind == .suitcase ? [.standing, .open] : [.standing]
    }

    /// Where things go into and come out of an object's model in a pose, in its own coordinates.
    private static func mouth(of o: PackObject, pose: RestPose) -> SIMD3<Float> {
        let size = LayoutEngine.posedSize(o, pose)
        if pose == .open {
            // The middle of the base half.
            return [-(Float(o.dimensions.width) / 200 + 0.0075), Float(size.height), 0]
        }
        return [0, Float(size.height) * (o.level == .bag1 ? 0.85 : 1), 0]
    }

    /// Makes `e` the model shown for an object.
    private func show(_ e: Entity, for o: PackObject, pose: RestPose) {
        objectEntities[o.id] = e
        mouths[o.id] = Self.mouth(of: o, pose: pose)
        applyTint(tint(for: o), to: e)
    }

    /// A parked model for an object in a pose, or a new one.
    private func takeEntity(_ o: PackObject, pose: RestPose, airTag: Bool) -> Entity {
        let key = modelKey(o, pose: pose, airTag: airTag)
        if let e = parked[o.id]?.removeValue(forKey: key) {
            e.transform = Transform()
            if pose == .open { Self.setLid(e, angle: 0) }
            return e
        }
        return makeEntity(o, pose: pose, airTag: airTag)
    }

    /// Takes a model off the table and keeps it for later.
    private func park(_ e: Entity, for id: UUID) {
        e.removeFromParent()
        guard let key = builtKeys[ObjectIdentifier(e)] else { return }
        if let old = parked[id]?[key], old !== e { builtKeys[ObjectIdentifier(old)] = nil }
        parked[id, default: [:]][key] = e
    }

    /// Lets go of parked models for objects that are gone or now look different.
    private func pruneParked(_ trip: Trip) {
        for (id, models) in parked {
            guard let o = trip.object(id) else {
                for e in models.values { builtKeys[ObjectIdentifier(e)] = nil }
                parked[id] = nil
                continue
            }
            let base = modelKeyBase(o, airTag: Self.hasAirTag(o, in: trip))
            let current = Set(Self.poses(of: o).map { base + $0.rawValue })
            for (key, e) in models where !current.contains(key) {
                builtKeys[ObjectIdentifier(e)] = nil
                parked[id]?[key] = nil
            }
        }
    }

    /// Lists the models that aren't built yet in every pose they could be shown in.
    private func queueWarmUp(_ trip: Trip) {
        warmQueue = []
        for o in trip.objects {
            let base = modelKeyBase(o, airTag: Self.hasAirTag(o, in: trip))
            for pose in Self.poses(of: o) {
                let key = base + pose.rawValue
                if let e = objectEntities[o.id], builtKeys[ObjectIdentifier(e)] == key { continue }
                if parked[o.id]?[key] != nil { continue }
                warmQueue.append((o.id, pose))
            }
        }
    }

    /// Builds models and labels ahead, for a few milliseconds.
    private func warmUp() {
        guard !warmQueue.isEmpty || !labelQueue.isEmpty, let trip = last?.trip else { return }
        let start = ProcessInfo.processInfo.systemUptime
        while ProcessInfo.processInfo.systemUptime - start < Self.warmBudget {
            if let next = warmQueue.popLast() {
                guard let o = trip.object(next.id) else { continue }
                let airTag = Self.hasAirTag(o, in: trip)
                let key = modelKey(o, pose: next.pose, airTag: airTag)
                if parked[o.id]?[key] != nil { continue }
                if let e = objectEntities[o.id], builtKeys[ObjectIdentifier(e)] == key { continue }
                park(makeEntity(o, pose: next.pose, airTag: airTag), for: o.id)
            } else if let r = labelQueue.popLast() {
                _ = labelMeshes(for: r)
            } else {
                break
            }
        }
    }

    private func makeEntity(_ o: PackObject, pose: RestPose, airTag: Bool) -> Entity {
        let e = Entity()
        e.name = "obj:" + o.id.uuidString
        builtKeys[ObjectIdentifier(e)] = modelKey(o, pose: pose, airTag: airTag)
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
        let size = LayoutEngine.posedSize(o, pose)
        if airTag {
            let top = Float(size.height)
            let badge = ModelEntity(mesh: .generateCylinder(height: 0.008, radius: 0.022),
                                    materials: [Builder.material("#FFFFFF", roughness: 0.3)])
            badge.name = "airtag-badge"
            badge.position = [0, top + 0.07, 0]
            let dot = ModelEntity(mesh: .generateCylinder(height: 0.009, radius: 0.016),
                                  materials: [Builder.material(ModelFactory.metal, roughness: 0.2, metallic: true)])
            badge.addChild(dot)
            e.addChild(badge)
        }
        // One box around the whole model, on the object's own entity: clicks and drags only need
        // the object. A shape per part (`generateCollisionShapes(recursive: true)`) meant every
        // moving object moved a dozen collision shapes every frame.
        let bounds = e.visualBounds(relativeTo: e)
        let box = ShapeResource.generateBox(size: bounds.extents).offsetBy(translation: bounds.center)
        e.components.set(CollisionComponent(shapes: [box]))
        e.components.set(InputTargetComponent())
        return e
    }

    /// Every model is built in its resting pose (the open suitcase is its own model), so a
    /// placement only moves it: onto (x, z), raised to the platform it stands on.
    private func transform(for p: Placement) -> Transform {
        Transform(scale: [1, 1, 1], rotation: simd_quatf(angle: 0, axis: [0, 1, 0]),
                  translation: [Float(p.x), Float(p.y), Float(p.z)])
    }

    // MARK: Tweens

    /// A hand-run animation, stepped every frame by `tick`. RealityKit's own `move(to:)`
    /// animations can't follow an arc or a moving target, so objects use these instead.
    private final class Tween {
        var delay: Double
        let duration: Double
        var elapsed: Double = 0
        var began = false
        /// Interrupted, it just stops where it is (the next change carries on from there) rather
        /// than jumping to its end.
        let stopsWhereItIs: Bool
        var onBegin: (() -> Void)?
        let step: (Double) -> Void
        var onEnd: (() -> Void)?

        init(delay: Double, duration: Double, stopsWhereItIs: Bool = false, onBegin: (() -> Void)? = nil,
             step: @escaping (Double) -> Void, onEnd: (() -> Void)? = nil) {
            self.delay = delay
            self.duration = max(duration, 0.001)
            self.stopsWhereItIs = stopsWhereItIs
            self.onBegin = onBegin
            self.step = step
            self.onEnd = onEnd
        }
    }

    /// Called every frame with the time since the last one.
    func tick(_ frameTime: Double) {
        let tickStarted = ProcessInfo.processInfo.systemUptime
        let dt: Double
        if absorbing > 0 {
            absorbing -= 1
            dt = min(frameTime, Self.maxStep)
        } else {
            dt = min(frameTime, Self.longestStep)
        }
        clock += dt
        if let c = cameraTween {
            c.elapsed += dt
            let u = min(1, c.elapsed / c.duration)
            c.step(u)
            if u >= 1 { cameraTween = nil }
        }
        if !tweens.isEmpty {
            var done: [Tween] = []
            for t in tweens {
                var spare = dt
                if t.delay > 0 {
                    t.delay -= dt
                    if t.delay > 0 { continue }
                    spare = -t.delay
                }
                if !t.began {
                    t.began = true
                    t.onBegin?()
                }
                t.elapsed += spare
                let u = min(1, t.elapsed / t.duration)
                t.step(u)
                if u >= 1 { done.append(t) }
            }
            if !done.isEmpty {
                tweens.removeAll { t in done.contains { $0 === t } }
                done.forEach { $0.onEnd?() }
            }
        }
        bobPin()
        if var s = stats {
            let spent = ProcessInfo.processInfo.systemUptime - tickStarted
            s.ours += spent
            s.oursLongest = max(s.oursLongest, spent)
            if frameTime > 0.1 { Self.signposter.emitEvent("Long frame") }
            s.frames += 1
            s.total += frameTime
            s.longest = max(s.longest, frameTime)
            if frameTime > 1.0 / 45 { s.slow += 1 }
            if frameTime > 0.025 { s.long.append((s.total, frameTime)) }
            stats = s
            if tweens.isEmpty && cameraTween == nil {
                stats = nil
                let setUp: Double = s.setUp * 1000, mean: Double = s.total / Double(max(s.frames, 1)) * 1000
                let longest: Double = s.longest * 1000, frames = s.frames, slow = s.slow
                let long = s.long.isEmpty ? "none" : s.long.map { frame in
                    String(format: "%.2f s (%.0f ms)", frame.at, frame.length * 1000)
                }.joined(separator: ", ")
                let ours: Double = s.ours * 1000, oursLongest: Double = s.oursLongest * 1000
                let onTable = objectEntities.count
                Self.log.notice("""
                    View change: \(setUp, format: .fixed(precision: 1)) ms to set up, \(frames) frames, \
                    mean \(mean, format: .fixed(precision: 1)) ms, longest \(longest, format: .fixed(precision: 1)) ms, \
                    \(slow) slower than 45 fps; frames over 25 ms: \(long, privacy: .public); \
                    in this app's scene code: \(ours, format: .fixed(precision: 1)) ms in all, \
                    longest \(oursLongest, format: .fixed(precision: 1)) ms; \(onTable) things on the table
                    """)
            }
        }
        if tweens.isEmpty && cameraTween == nil && drag == nil { warmUp() }
    }

    /// Jumps every running animation to its end (or stops a glide where it is), before a new
    /// change is shown.
    private func finishAllTweens() {
        let running = tweens
        tweens = []
        for t in running where !t.stopsWhereItIs {
            if !t.began {
                t.began = true
                t.onBegin?()
            }
            t.step(1)
            t.onEnd?()
        }
    }

    private func run(_ t: Tween) { tweens.append(t) }

    private static func ease(_ u: Double) -> Float {
        let v = min(max(u, 0), 1)
        let e = v < 0.5 ? 4 * v * v * v : 1 - pow(-2 * v + 2, 3) / 2
        return Float(e)
    }

    /// Progress through the part of a timeline from `a` to `b` seconds.
    private static func phase(_ time: Double, _ a: Double, _ b: Double) -> Double {
        min(max((time - a) / (b - a), 0), 1)
    }

    private static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ k: Float) -> SIMD3<Float> { a + (b - a) * k }

    /// How high something jumps to get from a to b on the same table (into or out of a bag).
    private static func hopHeight(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let d = length(SIMD2<Float>(b.x - a.x, b.z - a.z))
        return 0.05 + min(0.35, d * 0.22)
    }

    /// How far something moves across the screen in a change of view, as a share of the view's
    /// size. The camera frames each layout in turn, so this compares positions relative to each
    /// layout's own centre and size, not on the table.
    private static func screenTravel(from a: SIMD3<Float>, in old: SceneLayout, to b: SIMD3<Float>,
                                     in new: SceneLayout) -> Float {
        func relative(_ p: SIMD3<Float>, _ l: SceneLayout) -> SIMD2<Float> {
            let span = Float(max(l.maxX - l.minX, l.maxZ - l.minZ, 0.1))
            let cx = Float(l.minX + l.maxX) / 2, cz = Float(l.minZ + l.maxZ) / 2
            return SIMD2<Float>(p.x - cx, p.z - cz) / span
        }
        return length(relative(b, new) - relative(a, old))
    }

    /// How high something jumps in a change of view: barely, if it keeps its place on screen (it
    /// would seem to float while the camera follows it), higher the further it goes across.
    private static func viewChangeHop(_ screenTravel: Float) -> Float {
        0.025 + min(0.3, screenTravel * 0.5)
    }

    /// Moves along an arc: `hop` high at the middle (a low one for a nudge). The height follows
    /// the eased progress, so the path is the same arc whatever the timing, rather than a jump
    /// straight up, a dash across and a drop straight down.
    private func glide(_ e: Entity, to target: Transform, travel: Bool, hop: Float = 0.02) {
        let a = e.transform
        run(Tween(delay: 0, duration: travel ? 0.8 : 0.35, stopsWhereItIs: true, step: { u in
            let k = Self.ease(u)
            let up: Float = hop * sin(Float.pi * k)
            e.transform = Transform(scale: Self.mix(a.scale, target.scale, k),
                                    rotation: simd_slerp(a.rotation, target.rotation, k),
                                    translation: Self.mix(a.translation, target.translation, k) + [0, up, 0])
        }))
    }

    /// Flies into a container, shrinking as it goes in, aiming for the container as it moves.
    private func flyIn(_ e: Entity, into container: Entity, mouth: SIMD3<Float>, delay: Double,
                       then done: @escaping () -> Void) {
        var a = e.transform
        let world = self.world
        run(Tween(delay: delay, duration: 0.5, onBegin: { a = e.transform }, step: { u in
            let k = Self.ease(u)
            let end = container.convert(position: mouth, to: world)
            let hop = Self.hopHeight(a.translation, end)
            let up: Float = hop * sin(Float.pi * k)
            let s: Float = 1 - 0.88 * k
            e.transform = Transform(scale: a.scale * s, rotation: a.rotation,
                                    translation: Self.mix(a.translation, end, k) + [0, up, 0])
        }, onEnd: done))
    }

    /// Hidden at the container's opening until it starts, then grows as it flies to its place.
    private func flyOut(_ e: Entity, from container: Entity, mouth: SIMD3<Float>, to target: Transform, delay: Double) {
        let world = self.world
        var start = container.convert(position: mouth, to: world)
        e.transform = Transform(scale: [0.001, 0.001, 0.001], rotation: target.rotation, translation: start)
        run(Tween(delay: delay, duration: 0.6, onBegin: { start = container.convert(position: mouth, to: world) },
                  step: { u in
            let k = Self.ease(u)
            let hop = Self.hopHeight(start, target.translation)
            let up: Float = hop * sin(Float.pi * k)
            let s: Float = 0.12 + 0.88 * k
            e.transform = Transform(scale: target.scale * s, rotation: target.rotation,
                                    translation: Self.mix(start, target.translation, k) + [0, up, 0])
        }))
    }

    private func popIn(_ e: Entity, to target: Transform, delay: Double) {
        e.transform = Transform(scale: [0.001, 0.001, 0.001], rotation: target.rotation, translation: target.translation)
        run(Tween(delay: delay, duration: 0.35, stopsWhereItIs: true, step: { u in
            let k = Self.ease(u)
            e.transform = Transform(scale: target.scale * max(0.001, k), rotation: target.rotation,
                                    translation: target.translation)
        }))
    }

    private func shrinkAway(_ e: Entity, then done: @escaping () -> Void) {
        let a = e.transform
        run(Tween(delay: 0, duration: 0.3, step: { u in
            let k = Self.ease(u)
            e.transform = Transform(scale: a.scale * max(0.001, 1 - k), rotation: a.rotation, translation: a.translation)
        }, onEnd: done))
    }

    // MARK: Suitcases closing and opening

    /// An open suitcase's model has its lid on a hinge (a child entity named "lid") along the
    /// spine. Closed, the suitcase lies on its back; turning it a quarter turn about x stands it
    /// up with the handle at the top. These give the open model's transform for a suitcase
    /// standing at `standing`.
    private func closedRigTransform(_ o: PackObject, standing: Transform) -> Transform {
        let d = o.dimensions
        let w = Float(d.width) / 100, thick = Float(d.depth) / 100, h = Float(d.height) / 100
        let cx: Float = -(w / 2 + 0.0075)
        let up = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        return Transform(scale: [1, 1, 1], rotation: up,
                         translation: standing.translation + SIMD3<Float>(-cx, h / 2, -thick / 2))
    }

    private static func setLid(_ rig: Entity, angle: Float) {
        rig.findEntity(named: "lid")?.orientation = simd_quatf(angle: angle, axis: [0, 0, 1])
    }

    /// Lid over, then up onto its wheels; the standing model replaces the open one at the end.
    private func closeSuitcase(_ o: PackObject, to target: Transform, waitForContents: Bool, airTag: Bool,
                               hop: Float) {
        guard let rig = objectEntities[o.id] else { return }
        // Ready now (usually parked), so nothing is built while it moves.
        let standing = takeEntity(o, pose: .standing, airTag: airTag)
        let a = rig.transform
        let b = closedRigTransform(o, standing: target)
        let lidStart = waitForContents ? 0.5 : 0.05
        let lidEnd = lidStart + 0.4, riseEnd = lidEnd + 0.55
        run(Tween(delay: 0, duration: riseEnd, step: { u in
            let time = u * riseEnd
            Self.setLid(rig, angle: .pi * Self.ease(Self.phase(time, lidStart, lidEnd)))
            let r = Self.phase(time, lidEnd, riseEnd)
            let k = Self.ease(r)
            let up: Float = hop * sin(Float.pi * k)
            rig.transform = Transform(scale: [1, 1, 1], rotation: simd_slerp(a.rotation, b.rotation, k),
                                      translation: Self.mix(a.translation, b.translation, k) + [0, up, 0])
        }, onEnd: { [weak self] in
            guard let self else { return }
            guard self.objectEntities[o.id] === rig else {
                self.park(standing, for: o.id)
                return
            }
            standing.transform = target
            self.world.addChild(standing)
            self.park(rig, for: o.id)
            self.show(standing, for: o, pose: .standing)
        }))
    }

    /// Swaps the standing model for the open one (closed, standing), lays it down and opens the lid.
    private func openSuitcase(_ o: PackObject, to target: Transform, airTag: Bool, hop: Float) {
        guard let standing = objectEntities[o.id] else { return }
        let rig = takeEntity(o, pose: .open, airTag: airTag)
        let a = closedRigTransform(o, standing: standing.transform)
        rig.transform = a
        Self.setLid(rig, angle: .pi)
        world.addChild(rig)
        park(standing, for: o.id)
        show(rig, for: o, pose: .open)
        run(Tween(delay: 0, duration: 0.95, step: { u in
            let time = u * 0.95
            let r = Self.phase(time, 0, 0.55)
            let k = Self.ease(r)
            let up: Float = hop * sin(Float.pi * k)
            rig.transform = Transform(scale: [1, 1, 1], rotation: simd_slerp(a.rotation, target.rotation, k),
                                      translation: Self.mix(a.translation, target.translation, k) + [0, up, 0])
            Self.setLid(rig, angle: .pi * (1 - Self.ease(Self.phase(time, 0.55, 0.95))))
        }))
    }

    // MARK: Regions and labels

    private func syncRegions(_ layout: SceneLayout) {
        for child in Array(regionLayer.children) { child.removeFromParent() }
        for r in layout.regions {
            // Mats under each kind of luggage, platforms under clusters, smaller ones under
            // sub-clusters, and flat blue zones to drop things on.
            if r.isDropZone {
                let mat = ModelEntity(mesh: .generatePlane(width: Float(r.width), depth: Float(r.depth), cornerRadius: 0.03),
                                      materials: [Builder.material(palette.dropZone, roughness: 0.9)])
                mat.position = [Float(r.centreX), 0.0006, Float(r.centreZ)]
                regionLayer.addChild(mat)
            } else {
                let t = Float(r.thickness)
                let colour = r.level <= 0 ? palette.mat : (r.level == 1 ? palette.platform : palette.subPlatform)
                let corner: Float = r.level <= 0 ? 0.04 : (r.level == 1 ? 0.025 : 0.015)
                let slab = ModelEntity(mesh: .generateBox(width: Float(r.width), height: t, depth: Float(r.depth),
                                                          cornerRadius: min(corner, t * 0.45)),
                                       materials: [Builder.material(colour, roughness: 0.85)])
                slab.position = [Float(r.centreX), Float(r.baseY) + t / 2, Float(r.centreZ)]
                // Clicking a bag's or a named cluster's platform selects it.
                if let id = Self.selectableRegionID(r.id) {
                    slab.name = "region:" + id.uuidString
                    slab.components.set(CollisionComponent(shapes: [.generateBox(width: Float(r.width), height: t,
                                                                                 depth: Float(r.depth))]))
                    slab.components.set(InputTargetComponent())
                }
                regionLayer.addChild(slab)
            }

            let size = Float(LayoutEngine.titleSize(level: r.level))
            let x = Float(r.minX) + size * 0.7
            let baselineZ: Float
            if r.labelEdge == .back || r.isDropZone {
                baselineZ = Float(r.minZ) + size * 1.6
            } else {
                baselineZ = Float(r.maxZ) - Float(LayoutEngine.footer(level: r.level)) * 0.36
            }
            let y = Float(r.surfaceY) + 0.0006
            let meshes = labelMeshes(for: r)
            let title = label(meshes.title, colour: palette.label)
            title.position = [x, y, baselineZ]
            regionLayer.addChild(title)
            if let subtitle = meshes.subtitle {
                let sub = label(subtitle, colour: palette.subtitle)
                sub.position = [x + meshes.title.bounds.extents.x + size * 0.6, y, baselineZ]
                regionLayer.addChild(sub)
            }
        }
    }

    /// A region's title, and its subtitle if there's room for it beside the title.
    private func labelMeshes(for r: LayoutRegion) -> (title: MeshResource, subtitle: MeshResource?) {
        let size = Float(LayoutEngine.titleSize(level: r.level))
        let subSize = Float(LayoutEngine.subtitleSize(level: r.level))
        let maxWidth = Float(r.width) - size * 1.4
        let title = labelMesh(r.title, size: size, weight: r.level <= 0 ? .bold : .semibold, maxWidth: maxWidth)
        let used = title.bounds.extents.x
        guard !r.subtitle.isEmpty && used + subSize * 4 < maxWidth else { return (title, nil) }
        return (title, labelMesh(r.subtitle, size: subSize, weight: .regular, maxWidth: maxWidth - used - size * 0.6))
    }

    /// Bags' and named clusters' platforms are selectable: "bag-<id>" and "cluster-<id>".
    private static func selectableRegionID(_ regionID: String) -> UUID? {
        for prefix in ["bag-", "cluster-"] where regionID.hasPrefix(prefix) {
            return UUID(uuidString: String(regionID.dropFirst(prefix.count)))
        }
        return nil
    }

    private func labelMesh(_ text: String, size: Float, weight: NSFont.Weight, maxWidth: Float) -> MeshResource {
        // Roughly 0.55 em per character; trim long names rather than spill off the mat.
        let fits = max(3, Int(maxWidth / (size * 0.56)))
        let shown = text.count > fits ? String(text.prefix(fits - 1)) + "…" : text
        let key = "\(shown)|\(size)|\(weight.rawValue)"
        if let mesh = labelMeshCache[key] { return mesh }
        if labelMeshCache.count > 500 { labelMeshCache.removeAll() }
        let mesh = MeshResource.generateText(shown, extrusionDepth: 0.0004,
                                             font: .systemFont(ofSize: CGFloat(size), weight: weight),
                                             containerFrame: .zero, alignment: .left, lineBreakMode: .byTruncatingTail)
        labelMeshCache[key] = mesh
        return mesh
    }

    private func label(_ mesh: MeshResource, colour: String) -> ModelEntity {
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

    /// A pink plate under the selection and a pin bobbing above it, so it's easy to spot after
    /// choosing it in the sidebar.
    private func updateSelection(_ input: SceneInput) {
        markerLayer.children.filter { $0.name == "selection" }.forEach { $0.removeFromParent() }
        pinRest = nil
        pin?.isEnabled = false
        guard let id = input.selection else { return }
        let l = input.layout
        if let p = l.placement(for: id) {
            let m = plate(for: p.footprintWidth + 0.03, p.footprintDepth + 0.03, colour: palette.selection)
            m.name = "selection"
            m.position = [Float(p.x), Float(p.y) + 0.001, Float(p.z)]
            markerLayer.addChild(m)
            pinRest = [Float(p.x), Float(p.y + p.height) + 0.05, Float(p.z)]
        } else if let r = l.regions.first(where: { $0.id == "cluster-\(id)" }) {
            let m = plate(for: r.width + 0.02, r.depth + 0.02, colour: palette.selection)
            m.name = "selection"
            m.position = [Float(r.centreX), Float(r.baseY) + 0.0008, Float(r.centreZ)]
            markerLayer.addChild(m)
            let tallest = l.placements.filter { r.contains(x: $0.x, z: $0.z) }.map { $0.y + $0.height }.max() ?? r.surfaceY
            pinRest = [Float(r.centreX), Float(tallest) + 0.05, Float(r.centreZ)]
        }
        guard let rest = pinRest else { return }
        let span = Float(max(l.maxX - l.minX, l.maxZ - l.minZ))
        let size = min(0.09, max(0.025, span * 0.022))
        pinRest = rest + [0, size * 0.3, 0]
        if pin == nil || pinColour != palette.pin {
            pin?.removeFromParent()
            pin = makePin()
            pinColour = palette.pin
            if let pin { markerLayer.addChild(pin) }
        }
        pin?.scale = [size, size, size]
        pin?.isEnabled = true
        bobPin()
    }

    /// A teardrop pointing down, one unit tall.
    private func makePin() -> ModelEntity? {
        let profile: [SIMD2<Float>] = [[0, 0], [0.12, 0.18], [0.26, 0.42], [0.38, 0.62], [0.44, 0.78], [0.42, 0.9],
                                       [0.32, 0.98], [0.16, 1.02], [0, 1.03]]
        guard let mesh = MeshKit.lathe(profile) else { return nil }
        return ModelEntity(mesh: mesh, materials: [Builder.soft(palette.pin, roughness: 0.35)])
    }

    private func bobPin() {
        guard let pin, let rest = pinRest else { return }
        let bob = Float(sin(clock * 2 * .pi / 1.4)) * pin.scale.y * 0.18
        pin.position = rest + [0, bob, 0]
        pin.orientation = simd_quatf(angle: Float(clock) * 1.2, axis: [0, 1, 0])
    }

    private func showDropTarget(_ target: DropDestination?, layout: SceneLayout) {
        markerLayer.children.filter { $0.name == "drop" }.forEach { $0.removeFromParent() }
        guard let target else { return }
        var rect: (x: Double, z: Double, w: Double, d: Double, y: Double)?
        if target.clusterID == nil, case .inside(let bag) = target.location, let p = layout.placement(for: bag) {
            rect = (p.x, p.z, p.footprintWidth + 0.04, p.footprintDepth + 0.04, p.y)
        } else if let r = layout.regions.filter({ $0.destination == target })
                    .min(by: { $0.width * $0.depth < $1.width * $1.depth }) {
            rect = (r.centreX, r.centreZ, r.width, r.depth, r.surfaceY)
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
        let pitch = Self.pitch(angled: input.angled)
        let vfov = Self.verticalFOV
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
        cameraDistance = dist
        let target = SIMD3<Float>(c.x + pan.x, tallest * 0.25, c.y + pan.y)
        let eye: SIMD3<Float> = target + SIMD3<Float>(0, sin(pitch), cos(pitch)) * dist
        let probe = Entity()
        probe.look(at: target, from: eye, relativeTo: nil)
        // On the same clock as the objects' animations (not RealityKit's `move(to:)`), so they
        // stay in step, and pause together after a stall.
        let to = probe.transform
        if duration > 0 {
            let from = camera.transform
            let cam = camera
            cameraTween = Tween(delay: 0, duration: duration, step: { u in
                let k = Self.ease(u)
                cam.transform = Transform(scale: [1, 1, 1], rotation: simd_slerp(from.rotation, to.rotation, k),
                                          translation: Self.mix(from.translation, to.translation, k))
            })
        } else {
            cameraTween = nil
            camera.transform = to
        }
    }

    /// The camera's angle above the table: three-quarter view, or (almost) straight down.
    private static func pitch(angled: Bool) -> Float { angled ? 0.93 : 1.43 }

    /// Pans for a two-finger scroll or a mouse wheel, in points as AppKit reports them (positive:
    /// the content moves right or down), so the table follows the fingers.
    func scrollPan(dx: CGFloat, dy: CGFloat) {
        guard let last, drag == nil else { return }
        let height = Float(max(last.viewSize.height, 100))
        let perPoint = 2 * cameraDistance * tan(Self.verticalFOV / 2) / height
        let along = Float(dx) * perPoint
        let deep = Float(dy) * perPoint / sin(Self.pitch(angled: last.angled))
        pan -= SIMD2<Float>(along, deep)
        frameCamera(last, duration: 0)
    }

    // MARK: Packed colours

    private func tint(for o: PackObject) -> ObjectTint {
        guard last?.packedColours == true else { return .natural }
        return o.isPacked ? .green : .grey
    }

    /// Shows an object's entity (and everything in it) in a tint, keeping each part's own
    /// materials so they can come back.
    private func applyTint(_ tint: ObjectTint, to e: Entity) {
        guard (e.components[TintComponent.self]?.tint ?? .natural) != tint else { return }
        e.components.set(TintComponent(tint: tint))
        Self.visit(e) { node in
            guard let part = node as? ModelEntity, var model = part.model else { return }
            let original = part.components[OriginalMaterialsComponent.self]?.materials ?? model.materials
            if part.components[OriginalMaterialsComponent.self] == nil {
                part.components.set(OriginalMaterialsComponent(materials: original))
            }
            model.materials = tint == .natural ? original : original.map { Self.recolour($0, tint) }
            part.model = model
        }
    }

    private static func visit(_ e: Entity, _ body: (Entity) -> Void) {
        body(e)
        for child in e.children { visit(child, body) }
    }

    /// A material in grey (by its lightness), or in a green of the same lightness.
    private static func recolour(_ m: any RealityKit.Material, _ tint: ObjectTint) -> any RealityKit.Material {
        func shift(_ colour: NSColor) -> NSColor {
            let c = colour.usingColorSpace(.sRGB) ?? colour
            let light = 0.3 * c.redComponent + 0.59 * c.greenComponent + 0.11 * c.blueComponent
            switch tint {
            case .natural:
                return colour
            case .grey:
                let v = 0.3 + 0.6 * light
                return NSColor(srgbRed: v, green: v, blue: v, alpha: c.alphaComponent)
            case .green:
                return NSColor(hue: 0.37, saturation: 0.6, brightness: 0.4 + 0.5 * light, alpha: c.alphaComponent)
            }
        }
        if var simple = m as? SimpleMaterial {
            simple.color = SimpleMaterial.BaseColor(tint: shift(simple.color.tint))
            return simple
        }
        if var pbr = m as? PhysicallyBasedMaterial {
            pbr.baseColor = PhysicallyBasedMaterial.BaseColor(tint: shift(pbr.baseColor.tint))
            return pbr
        }
        return m
    }

    // MARK: Picking and dragging

    /// What's under a point of the view (in points, from the top left): an object, or the bag or
    /// named cluster whose platform it is. Casts a ray from the camera through the point.
    func selectableID(at point: CGPoint, viewSize: CGSize) -> UUID? {
        guard let scene = root.scene, viewSize.width > 0, viewSize.height > 0 else { return nil }
        let tanV = tan(Self.verticalFOV / 2)
        let aspect = Float(viewSize.width / viewSize.height)
        let nx = Float(point.x / viewSize.width) * 2 - 1
        let ny = 1 - Float(point.y / viewSize.height) * 2
        let ahead = simd_normalize(SIMD3<Float>(nx * tanV * aspect, ny * tanV, -1))
        let origin = camera.position(relativeTo: nil)
        let direction = camera.orientation(relativeTo: nil).act(ahead)
        let hits = scene.raycast(origin: origin, direction: direction, length: 100, query: .all, mask: .all,
                                 relativeTo: nil)
        for hit in hits.sorted(by: { $0.distance < $1.distance }) {
            if let id = selectableID(for: hit.entity) { return id }
        }
        return nil
    }

    func objectID(for entity: Entity) -> UUID? {
        var current: Entity? = entity
        while let e = current {
            if e.name.hasPrefix("obj:") { return UUID(uuidString: String(e.name.dropFirst(4))) }
            current = e.parent
        }
        return nil
    }

    /// An object, or the bag or named cluster whose platform was clicked.
    func selectableID(for entity: Entity) -> UUID? {
        if let id = objectID(for: entity) { return id }
        if entity.name.hasPrefix("region:") { return UUID(uuidString: String(entity.name.dropFirst(7))) }
        return nil
    }

    /// `start` and `now` are the pointer's positions on the table.
    func dragChanged(entity: Entity, start: SIMD3<Float>?, now: SIMD3<Float>?) {
        guard let now else { return }
        if drag == nil {
            // Only things can be dragged; the view pans with a two-finger scroll.
            guard let start, let id = objectID(for: entity), objectEntities[id] != nil else { return }
            finishAllTweens()
            guard let e = objectEntities[id] else { return }
            drag = .object(id: id, entity: e, offset: [e.position.x - start.x, 0, e.position.z - start.z],
                           baseY: e.position.y)
        }
        switch drag {
        case .object(let id, let e, let offset, let baseY):
            e.position = [now.x + offset.x, baseY + 0.03, now.z + offset.z]
            if let last {
                showDropTarget(LayoutEngine.dropDestination(in: last.layout, trip: last.trip, x: Double(now.x),
                                                            z: Double(now.z), dragging: id), layout: last.layout)
            }
        case nil:
            break
        }
    }

    /// Ends a drag. Returns the dragged object and where it was dropped (nil: nowhere useful).
    /// The object glides back to its place; if the trip changes, the next update moves it on.
    func endDrag(at now: SIMD3<Float>?) -> (id: UUID, target: DropDestination?)? {
        defer {
            drag = nil
            showDropTarget(nil, layout: last?.layout ?? .empty)
        }
        guard case .object(let id, let e, _, _) = drag, let last else { return nil }
        var target: DropDestination?
        if let now {
            target = LayoutEngine.dropDestination(in: last.layout, trip: last.trip, x: Double(now.x), z: Double(now.z),
                                                  dragging: id)
        }
        // Back to its place, unless the drop changes the trip first: then it carries on from here.
        if let p = last.layout.placement(for: id) {
            glide(e, to: transform(for: p), travel: false)
        }
        return (id, target)
    }
}

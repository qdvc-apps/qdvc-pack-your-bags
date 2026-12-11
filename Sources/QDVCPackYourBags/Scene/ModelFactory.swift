import AppKit
import PackYourBagsCore
import RealityKit

// This file deliberately doesn't import SwiftUI: SwiftUI's `Material` would clash with RealityKit's.

/// Builds a model from primitives, in centimetres, on a table at y = 0.
///
/// RealityKit draws every part of every mesh separately, so a model of a dozen boxes and tubes
/// costs a dozen draw calls (and as many again for shadows) every frame. `finish()` merges the
/// parts that share a material into one mesh, which leaves one draw call per colour.
@MainActor
final class Builder {
    let root = Entity()
    /// The parts added so far, with a key naming their material, for `finish()`.
    private var parts: [(entity: ModelEntity, key: String)] = []
    private static var materials: [String: SimpleMaterial] = [:]

    static func material(_ hex: String, roughness: Float = 0.6, metallic: Bool = false) -> SimpleMaterial {
        let key = "\(hex)-\(roughness)-\(metallic)"
        if let m = materials[key] { return m }
        let m = SimpleMaterial(color: Hex.nsColor(hex), roughness: .float(roughness), isMetallic: metallic)
        materials[key] = m
        return m
    }

    static func clear(_ hex: String, opacity: Float) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = PhysicallyBasedMaterial.BaseColor(tint: Hex.nsColor(hex))
        m.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.15)
        m.blending = .transparent(opacity: PhysicallyBasedMaterial.Opacity(floatLiteral: opacity))
        return m
    }

    private func add(_ mesh: MeshResource, _ material: any RealityKit.Material, key: String, at p: SIMD3<Float>,
                     rotation: simd_quatf? = nil) {
        let e = ModelEntity(mesh: mesh, materials: [material])
        e.position = p / 100
        if let rotation { e.orientation = rotation }
        root.addChild(e)
        parts.append((e, key))
    }

    /// Material keys: the same key means the same material, so the parts can share a mesh.
    private static func simpleKey(_ hex: String, _ roughness: Float = 0.6, _ metallic: Bool = false) -> String {
        "s|\(hex)|\(roughness)|\(metallic)"
    }

    private static func softKey(_ hex: String, _ roughness: Float = 0.85, _ metallic: Bool = false) -> String {
        "p|\(hex)|\(roughness)|\(metallic)"
    }

    /// Merges the parts that share a material into one mesh, with one mesh part per material, in a
    /// single entity that replaces them. A part whose mesh can't be read is left as it is, and so
    /// is everything under a pivot (`attach`): the lid is merged on its own and turns on its own.
    @discardableResult
    func finish() -> Entity {
        var groups: [String: [ModelEntity]] = [:]
        var order: [String] = []
        var materials: [String: any RealityKit.Material] = [:]
        for (e, key) in parts {
            if groups[key] == nil {
                order.append(key)
                if let m = e.model?.materials.first { materials[key] = m }
            }
            groups[key, default: []].append(e)
        }
        var descriptors: [MeshDescriptor] = []
        var merged: [ModelEntity] = []
        var used: [any RealityKit.Material] = []
        for key in order {
            guard let members = groups[key], let material = materials[key],
                  var d = Self.descriptor(merging: members) else { continue }
            d.materials = .allFaces(UInt32(used.count))
            descriptors.append(d)
            used.append(material)
            merged += members
        }
        guard !descriptors.isEmpty, let mesh = try? MeshResource.generate(from: descriptors) else { return root }
        for e in merged { e.removeFromParent() }
        let model = ModelEntity(mesh: mesh, materials: used)
        model.name = "merged"
        root.addChild(model)
        parts = []
        return root
    }

    /// One mesh of several parts, each moved by its entity's transform (relative to `root`, whose
    /// direct children they are). Nil if any of them can't be read as triangles with normals.
    private static func descriptor(merging members: [ModelEntity]) -> MeshDescriptor? {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for e in members {
            guard let mesh = e.model?.mesh else { return nil }
            let local: simd_float4x4 = e.transform.matrix
            for instance in mesh.contents.instances {
                guard let model = mesh.contents.models[instance.model] else { return nil }
                let m: simd_float4x4 = local * instance.transform
                let turn = simd_float3x3(SIMD3<Float>(m.columns.0.x, m.columns.0.y, m.columns.0.z),
                                         SIMD3<Float>(m.columns.1.x, m.columns.1.y, m.columns.1.z),
                                         SIMD3<Float>(m.columns.2.x, m.columns.2.y, m.columns.2.z))
                for part in model.parts {
                    guard let triangles = part.triangleIndices?.elements, let partNormals = part.normals?.elements
                    else { return nil }
                    let partPositions = part.positions.elements
                    guard partNormals.count == partPositions.count else { return nil }
                    let base = UInt32(positions.count)
                    for p in partPositions {
                        let v: SIMD4<Float> = m * SIMD4<Float>(p.x, p.y, p.z, 1)
                        positions.append(SIMD3<Float>(v.x, v.y, v.z))
                    }
                    for n in partNormals { normals.append(simd_normalize(turn * n)) }
                    indices.append(contentsOf: triangles.map { $0 + base })
                }
            }
        }
        guard !indices.isEmpty else { return nil }
        var d = MeshDescriptor(name: "merged")
        d.positions = MeshBuffers.Positions(positions)
        d.normals = MeshBuffers.Normals(normals)
        d.primitives = .triangles(indices)
        return d
    }

    static func rotation(yaw: Float = 0, pitch: Float = 0, roll: Float = 0) -> simd_quatf {
        simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: pitch, axis: [1, 0, 0])
            * simd_quatf(angle: roll, axis: [0, 0, 1])
    }

    /// A box of w × h × d (x × y × z) centred at (x, y, z), with rounded edges.
    func box(_ w: Float, _ h: Float, _ d: Float, at x: Float, _ y: Float, _ z: Float, _ colour: String,
             r: Float = 0, yaw: Float = 0, pitch: Float = 0, roll: Float = 0, rough: Float = 0.6, metal: Bool = false) {
        let radius = min(r, min(w, h, d) / 2 * 0.98)
        let mesh = MeshResource.generateBox(width: w / 100, height: h / 100, depth: d / 100, cornerRadius: radius / 100)
        let rot: simd_quatf? = (yaw == 0 && pitch == 0 && roll == 0) ? nil : Builder.rotation(yaw: yaw, pitch: pitch, roll: roll)
        add(mesh, Builder.material(colour, roughness: rough, metallic: metal), key: Builder.simpleKey(colour, rough, metal),
            at: [x, y, z], rotation: rot)
    }

    func clearBox(_ w: Float, _ h: Float, _ d: Float, at x: Float, _ y: Float, _ z: Float, _ colour: String,
                  opacity: Float, r: Float = 0) {
        let radius = min(r, min(w, h, d) / 2 * 0.98)
        let mesh = MeshResource.generateBox(width: w / 100, height: h / 100, depth: d / 100, cornerRadius: radius / 100)
        add(mesh, Builder.clear(colour, opacity: opacity), key: "c|\(colour)|\(opacity)", at: [x, y, z])
    }

    enum Axis { case x, y, z }

    /// A cylinder of `length` along `axis`, centred at (x, y, z).
    func cylinder(_ length: Float, radius: Float, at x: Float, _ y: Float, _ z: Float, _ colour: String,
                  axis: Axis = .y, rough: Float = 0.6, metal: Bool = false) {
        let mesh = MeshResource.generateCylinder(height: length / 100, radius: radius / 100)
        let rot: simd_quatf?
        switch axis {
        case .y: rot = nil
        case .x: rot = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        case .z: rot = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        }
        add(mesh, Builder.material(colour, roughness: rough, metallic: metal), key: Builder.simpleKey(colour, rough, metal),
            at: [x, y, z], rotation: rot)
    }

    func sphere(_ radius: Float, at x: Float, _ y: Float, _ z: Float, _ colour: String) {
        add(MeshResource.generateSphere(radius: radius / 100), Builder.material(colour), key: Builder.simpleKey(colour),
            at: [x, y, z])
    }

    // MARK: Custom meshes (MeshKit), in centimetres

    private static var softMaterials: [String: PhysicallyBasedMaterial] = [:]

    /// A material for custom meshes: drawn from both sides, so a face can never vanish.
    static func soft(_ hex: String, roughness: Float = 0.85, metallic: Bool = false) -> PhysicallyBasedMaterial {
        let key = "\(hex)-\(roughness)-\(metallic)"
        if let m = softMaterials[key] { return m }
        var m = PhysicallyBasedMaterial()
        m.baseColor = PhysicallyBasedMaterial.BaseColor(tint: Hex.nsColor(hex))
        m.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: roughness)
        m.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: metallic ? 1 : 0)
        m.faceCulling = .none
        softMaterials[key] = m
        return m
    }

    /// A soft slab in the shape of `outline` (points in cm, rounded `smooth` times). See `MeshKit.Plane`.
    func extrude(_ outline: [SIMD2<Float>], thickness: Float, bevel: Float, plane: MeshKit.Plane,
                 at p: SIMD3<Float> = [0, 0, 0], _ colour: String, smooth: Int = 2, rough: Float = 0.85) {
        let pts = MeshKit.rounded(outline.map { $0 / 100 }, iterations: smooth)
        guard let mesh = MeshKit.extrude(pts, thickness: thickness / 100, bevel: bevel / 100, plane: plane) else { return }
        add(mesh, Builder.soft(colour, roughness: rough), key: Builder.softKey(colour, rough), at: p)
    }

    /// A round tube along a path of points (cm), smoothed into curves unless `smooth` is false.
    func tube(_ path: [SIMD3<Float>], radius: Float, _ colour: String, closed: Bool = false, smooth: Bool = true,
              rough: Float = 0.6, metal: Bool = false) {
        let pts = path.map { $0 / 100 }
        let curve = smooth ? MeshKit.smooth(pts, closed: closed) : pts
        guard let mesh = MeshKit.tube(curve, halfN: radius / 100, halfB: radius / 100, closed: closed) else { return }
        add(mesh, Builder.soft(colour, roughness: rough, metallic: metal), key: Builder.softKey(colour, rough, metal),
            at: [0, 0, 0])
    }

    /// A flat strap along a path (cm): `halfN` across the path in the direction
    /// cross(tangent, facing), `halfB` in the remaining direction.
    func strap(_ path: [SIMD3<Float>], halfN: Float, halfB: Float, facing: SIMD3<Float>, _ colour: String,
               smooth: Bool = true, closed: Bool = false, rough: Float = 0.8) {
        let pts = path.map { $0 / 100 }
        let curve = smooth ? MeshKit.smooth(pts, closed: closed) : pts
        guard let mesh = MeshKit.tube(curve, halfN: halfN / 100, halfB: halfB / 100, reference: facing,
                                      closed: closed, sides: 14)
        else { return }
        add(mesh, Builder.soft(colour, roughness: rough), key: Builder.softKey(colour, rough), at: [0, 0, 0])
    }

    /// A shape turned from a (radius, height) profile in cm, its axis along `axis` through `p`.
    func lathe(_ profile: [SIMD2<Float>], at p: SIMD3<Float>, axis: Axis = .y, _ colour: String, caps: Bool = true,
               rough: Float = 0.5, metal: Bool = false) {
        guard let mesh = MeshKit.lathe(profile.map { $0 / 100 }, caps: caps) else { return }
        add(mesh, Builder.soft(colour, roughness: rough, metallic: metal), key: Builder.softKey(colour, rough, metal),
            at: p, rotation: Builder.axisRotation(axis))
    }

    /// A ring (torus) of `radius` around `axis`, with a tube of radius `tube` (cm).
    func ring(radius: Float, tube r: Float, at c: SIMD3<Float>, axis: Axis, _ colour: String, rough: Float = 0.6,
              metal: Bool = false) {
        let pts: [SIMD3<Float>] = (0..<28).map { i in
            let a = Float(i) / 28 * 2 * .pi
            switch axis {
            case .z: return c + SIMD3<Float>(cos(a) * radius, sin(a) * radius, 0)
            case .y: return c + SIMD3<Float>(cos(a) * radius, 0, sin(a) * radius)
            case .x: return c + SIMD3<Float>(0, sin(a) * radius, cos(a) * radius)
            }
        }
        tube(pts, radius: r, colour, closed: true, smooth: false, rough: rough, metal: metal)
    }

    /// A tube whose cross-section changes along the path (cm): `across` each side, `up` each side.
    func loft(_ path: [SIMD3<Float>], across: [Float], up: [Float], _ colour: String, rough: Float = 0.7) {
        guard let mesh = MeshKit.loft(path.map { $0 / 100 }, across: across.map { $0 / 100 },
                                      up: up.map { $0 / 100 }) else { return }
        add(mesh, Builder.soft(colour, roughness: rough), key: Builder.softKey(colour, rough), at: [0, 0, 0])
    }

    /// A patch from a centre to a ring of points (cm).
    func fan(centre: SIMD3<Float>, ring: [SIMD3<Float>], _ colour: String, rough: Float = 0.8) {
        guard let mesh = MeshKit.fan(centre: centre / 100, ring: ring.map { $0 / 100 }) else { return }
        add(mesh, Builder.soft(colour, roughness: rough), key: Builder.softKey(colour, rough), at: [0, 0, 0])
    }

    /// Gingham on the top of a garment lying flat: the same outline as its `extrude` (cm, rounded
    /// `smooth` times), squares of `cell` cm, `margin` cm in from the edge, at height `y` cm.
    func check(_ outline: [SIMD2<Float>], smooth: Int = 2, cell: Float, margin: Float, y: Float, mid: String,
               dark: String) {
        let pts = MeshKit.rounded(outline.map { $0 / 100 }, iterations: smooth)
        let cells = MeshKit.checkCells(pts, cell: cell / 100, margin: margin / 100)
        if let m = MeshKit.tiles(cells.mid, y: y / 100) {
            add(m, Builder.soft(mid, roughness: 0.9), key: Builder.softKey(mid, 0.9), at: [0, 0, 0])
        }
        if let d = MeshKit.tiles(cells.dark, y: (y + 0.025) / 100) {
            add(d, Builder.soft(dark, roughness: 0.9), key: Builder.softKey(dark, 0.9), at: [0, 0, 0])
        }
    }

    /// Adds another builder's parts under a pivot entity (named, positioned in cm), so they can
    /// be turned together: a suitcase's lid on its hinge.
    func attach(_ other: Builder, pivotNamed name: String, at p: SIMD3<Float>) {
        let pivot = Entity()
        pivot.name = name
        pivot.position = p / 100
        pivot.addChild(other.finish())
        root.addChild(pivot)
    }

    /// Turns the y-axis onto `axis`.
    static func axisRotation(_ axis: Axis) -> simd_quatf? {
        switch axis {
        case .y: return nil
        case .z: return simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        case .x: return simd_quatf(angle: -.pi / 2, axis: [0, 0, 1])
        }
    }

    /// Lines of "text" on paper, in a slightly darker ink.
    func lines(count: Int, width: Float, top y: Float, fromZ z0: Float, spacing: Float, _ colour: String) {
        for i in 0..<count {
            box(width * (i % 3 == 2 ? 0.6 : 1), 0.06, 0.25, at: 0, y, z0 + Float(i) * spacing, colour)
        }
    }
}

@MainActor
enum ModelFactory {
    static let metal = "#C7CBD1"
    static let ink = "#2B2230"

    /// A model for one unit of an object, in its resting pose.
    static func model(for o: PackObject, pose: RestPose = .flat) -> Entity {
        let b = Builder()
        let d = o.dimensions
        let w = Float(d.width), dp = Float(d.depth), h = Float(d.height)
        let c = o.options.colourHex ?? o.kind.colourHex

        switch o.kind {
        // MARK: Level 1 bags (standing: width × depth × height, front towards +z)
        case .suitcase:
            if pose == .open {
                openSuitcase(b, width: w, depth: dp, height: h, colour: c)
                break
            }
            let wheel: Float = 4
            b.box(w, h - wheel, dp, at: 0, wheel + (h - wheel) / 2, 0, c, r: min(5, dp / 3))
            for x in [-w / 4, 0, w / 4] {
                b.box(1.4, (h - wheel) * 0.78, 0.8, at: x, wheel + (h - wheel) / 2, dp / 2 + 0.1, Hex.shade(c, 0.88), r: 0.4)
            }
            b.box(w * 0.36, 1.6, 2.6, at: 0, h + 2.8, 0, "#3B3F4A", r: 0.7)
            b.box(1.6, 3.2, 2.2, at: -w * 0.16, h + 1.2, 0, "#3B3F4A", r: 0.5)
            b.box(1.6, 3.2, 2.2, at: w * 0.16, h + 1.2, 0, "#3B3F4A", r: 0.5)
            for x in [-w / 2 + 3.5, w / 2 - 3.5] {
                for z in [-dp / 2 + 3, dp / 2 - 3] {
                    b.cylinder(1.8, radius: 2, at: x, 2, z, "#2F3542", axis: .x)
                }
            }
        case .weekender:
            weekender(b, width: w, depth: dp, height: h, colour: c)
        case .backpack:
            let body: [SIMD2<Float>] = [[-15, 0], [15, 0], [15, 32], [13, 40], [7, 44.5], [0, 45], [-7, 44.5],
                                        [-13, 40], [-15, 32]]
            b.extrude(body, thickness: 14, bevel: 4, plane: .xy, at: [0, 0, -2], c)
            let pocket: [SIMD2<Float>] = [[-11, 3], [11, 3], [11, 17], [8, 21], [0, 22], [-8, 21], [-11, 17]]
            b.extrude(pocket, thickness: 5, bevel: 2, plane: .xy, at: [0, 0, 6.5], Hex.shade(c, 0.9))
            b.tube([[-14, 33, 3.6], [-12, 40, 3.6], [-6, 44, 3.6], [0, 44.8, 3.6], [6, 44, 3.6], [12, 40, 3.6],
                    [14, 33, 3.6]], radius: 0.35, "#3B3F4A")
            b.tube([[-10, 18, 9.1], [-6, 21, 9.1], [0, 21.9, 9.1], [6, 21, 9.1], [10, 18, 9.1]], radius: 0.3, "#3B3F4A")
            b.box(3, 1.4, 0.4, at: 0, 12, 9.2, "#FFFFFF", r: 0.2)
            for side in [-1, 1] as [Float] {
                b.box(2, 12, 10, at: side * 15.6, 7, -2, Hex.shade(c, 0.8), r: 0.8)
                let shoulder: [SIMD3<Float>] = [[side * 5, 42, -9], [side * 7, 34, -11.5], [side * 9, 22, -12],
                                                [side * 10, 10, -11], [side * 11, 4, -9.5]]
                b.strap(shoulder, halfN: 2.75, halfB: 0.7, facing: [0, 0, 1], Hex.shade(c, 0.75))
            }
            b.strap([[-3, 44.6, -2], [-2.5, 48, -2], [0, 49, -2], [2.5, 48, -2], [3, 44.6, -2]], halfN: 1.1,
                    halfB: 0.2, facing: [0, 0, 1], Hex.shade(c, 0.7))
        case .pramBag:
            pramBag(b, width: w, depth: dp, height: h, colour: c)
        case .slingBag:
            // A half-moon body with a zipped front pocket, D-rings at the tips and a webbing strap.
            let body: [SIMD2<Float>] = [[-15, 10.5], [-8, 13], [0, 13.5], [8, 13], [15, 10.5], [16.5, 9.5], [16.5, 9.5],
                                        [13, 5.5], [7, 1.7], [0, 0.5], [-7, 1.7], [-13, 5.5], [-16.5, 9.5], [-16.5, 9.5]]
            b.extrude(body, thickness: dp, bevel: 3.6, plane: .xy, c)
            let pocket: [SIMD2<Float>] = [[-11, 6.5], [0, 7.7], [11, 6.5], [8, 3], [0, 2], [-8, 3]]
            b.extrude(pocket, thickness: 1.4, bevel: 0.6, plane: .xy, at: [0, 0, dp / 2 - 0.4], Hex.shade(c, 0.9))
            b.tube([[-12, 11.6, 0], [-6, 13.1, 0], [0, 13.6, 0], [6, 13.1, 0], [12, 11.6, 0]], radius: 0.4, "#3B3F4A")
            b.tube([[-10, 6.9, dp / 2 + 0.4], [0, 8.0, dp / 2 + 0.4], [10, 6.9, dp / 2 + 0.4]], radius: 0.3, "#3B3F4A")
            b.box(1.2, 2.2, 0.5, at: 6, 7.2, dp / 2 + 0.7, metal, r: 0.2, metal: true)
            let strapPath: [SIMD3<Float>] = [[-16.5, 9.8, 0], [-18, 15, 0], [-16, 24, 0], [-9, 30, 0], [0, 32, 0],
                                             [9, 30, 0], [16, 24, 0], [18, 15, 0], [16.5, 9.8, 0]]
            b.strap(strapPath, halfN: 1.6, halfB: 0.2, facing: [0, 0, 1], Hex.shade(c, 0.55))
            b.box(2.4, 4.4, 1.0, at: 12.6, 27.4, 0, "#2F3542", r: 0.3, roll: 0.8)
            for x in [-16.5, 16.5] as [Float] {
                b.ring(radius: 1.2, tube: 0.25, at: [x, 9.8, 0], axis: .z, metal, rough: 0.3, metal: true)
            }
            b.box(3, 1.6, 0.4, at: -6, 4.6, dp / 2 + 0.5, "#FFFFFF", r: 0.15)
        case .handbag:
            // In the style of a folding nylon tote: a trapezoid body, a leather flap with a press
            // stud, leather handles, trim along the top and leather base corners.
            let leather = "#9A6442"
            let body: [SIMD2<Float>] = [[-14, 0], [0, 0], [14, 0], [16.5, 14], [19, 27.5], [0, 27.5], [-19, 27.5],
                                        [-16.5, 14]]
            b.extrude(body, thickness: dp, bevel: 2.5, plane: .xy, c, rough: 0.6)
            let flap: [SIMD2<Float>] = [[-3.6, 28.6], [3.6, 28.6], [3.6, 22], [0, 19.6], [-3.6, 22]]
            b.extrude(flap, thickness: 0.8, bevel: 0.3, plane: .xy, at: [0, 0, dp / 2 + 0.1], leather, smooth: 1,
                      rough: 0.5)
            b.cylinder(0.4, radius: 0.8, at: 0, 21.8, dp / 2 + 0.7, "#C9A227", axis: .z, rough: 0.3, metal: true)
            for side in [-1, 1] as [Float] {
                b.box(6, 3, dp + 0.4, at: side * 12.5, 1.5, 0, leather, r: 0.6)
            }
            b.tube([[-18.5, 27.8, 0], [18.5, 27.8, 0]], radius: 0.5, leather, smooth: false, rough: 0.5)
            for side in [-1, 1] as [Float] {
                let handle: [SIMD3<Float>] = [[-9, 27.6, side * 4], [-10, 36, side * 3.2], [-6, 45, side * 2.2],
                                              [0, 47, side * 2], [6, 45, side * 2.2], [10, 36, side * 3.2],
                                              [9, 27.6, side * 4]]
                b.strap(handle, halfN: 1.1, halfB: 0.25, facing: [0, 0, 1], leather, rough: 0.5)
            }

        // MARK: Level 2 bags (flat)
        case .pouch:
            let corner = min(h / 2, 3)
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: corner)
            if let stripe = o.options.stripeColourHex {
                // Bands of the second colour round the body (over the top, front, bottom and
                // back), between the rounded ends, which stay in the main colour.
                let band = w / 9
                let ring = roundedRectOutline(width: dp + 0.08, height: h + 0.08, radius: corner + 0.04)
                    .map { $0 + SIMD2<Float>(0, h / 2) }
                for k in [1, 3, 5, 7] as [Float] {
                    b.extrude(ring, thickness: band, bevel: 0.02, plane: .zy, at: [-w / 2 + band * (k + 0.5), 0, 0],
                              stripe, smooth: 0, rough: 0.6)
                }
            }
            b.box(w * 0.85, 0.4, 0.6, at: 0, h, -dp * 0.28, "#8A8F98")
            b.box(1.2, 0.6, 2.4, at: w * 0.36, h + 0.1, -dp * 0.2, "#8A8F98", r: 0.3)
        case .resealableBag:
            b.clearBox(w, h, dp, at: 0, h / 2, 0, c, opacity: 0.45, r: 0.6)
            b.box(w, 0.5, 1.2, at: 0, h, -dp / 2 + 1.5, "#6FB7E9", r: 0.2)
        case .documentFolder:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.8)
            b.box(w + 0.2, h + 0.3, 1, at: 0, h / 2, dp * 0.3, Hex.shade(c, 0.6), r: 0.3)
            b.box(w * 0.4, 0.1, dp * 0.15, at: -w * 0.15, h + 0.05, -dp * 0.15, "#FFFFFF")

        case .garbageBag:
            // Folded flat, glossy, with its drawstring ties.
            b.extrude([[-w / 2, -dp / 2], [w / 2, -dp / 2], [w / 2, dp / 2], [-w / 2, dp / 2]], thickness: h, bevel: 1.1,
                      plane: .xz, c, rough: 0.25)
            for z in [-dp * 0.15, dp * 0.18] { b.box(w - 1, 0.05, 0.25, at: 0, h + 0.02, z, Hex.shade(c, 1.35)) }
            for sx in [-1, 1] as [Float] {
                let tie: [SIMD3<Float>] = [[sx * 1.0, h - 0.4, -dp / 2 + 0.2], [sx * 2.6, h - 0.3, -dp / 2 - 2.4],
                                           [sx * 1.2, h - 0.2, -dp / 2 - 4.0], [sx * 0.2, h - 0.3, -dp / 2 - 2.0],
                                           [sx * 0.6, h - 0.4, -dp / 2]]
                b.tube(tie, radius: 0.22, "#E85D5D", closed: true)
            }

        case .laptopSleeve:
            // A padded felt sleeve: its zip along the opening (the far edge) with a leather pull,
            // and a zipped pocket on the front.
            b.extrude(roundedRectOutline(width: w, height: dp, radius: 1.6), thickness: h, bevel: 1.0, plane: .xz, c,
                      smooth: 0, rough: 0.95)
            b.box(w - 3, 0.3, 0.35, at: 0, h * 0.6, -dp / 2 + 0.1, "#3B3F4A", r: 0.1)
            b.box(2.6, 0.3, 1.4, at: w * 0.38, h * 0.6, -dp / 2 - 0.5, "#8A5A3C", r: 0.3, rough: 0.6)
            b.box(w * 0.6, 0.3, dp * 0.36, at: 0, h + 0.1, dp * 0.16, Hex.shade(c, 0.9), r: 0.14, rough: 0.95)
            b.box(w * 0.55, 0.06, 0.18, at: 0, h + 0.26, dp * 0.16 - dp * 0.18 + 0.7, "#3B3F4A")
        case .shoppingBag:
            // Folded and rolled into its own little pouch, with a loop to clip it on.
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: min(h / 2, 1.5), rough: 0.8)
            b.box(w * 0.42, 0.06, dp * 0.5, at: w * 0.08, h + 0.01, 0, "#FFFFFF", r: 0.3, rough: 0.8)
            b.extrude(star(centre: [w * 0.08, 0], outer: 1.2, inner: 0.55), thickness: 0.08, bevel: 0.02, plane: .xz,
                      at: [0, h + 0.03, 0], c, smooth: 0)
            b.tube([[-w / 2 + 0.4, h * 0.6, -1.0], [-w / 2 - 1.6, h * 0.6, -1.4], [-w / 2 - 2.4, h * 0.6, 0],
                    [-w / 2 - 1.6, h * 0.6, 1.4], [-w / 2 + 0.4, h * 0.6, 1.0]], radius: 0.25, Hex.shade(c, 0.75))
            b.box(w * 0.9, 0.05, 0.12, at: 0, h + 0.01, dp / 2 - 0.9, Hex.shade(c, 0.8))

        // MARK: Clothing
        case .trousers:
            let shape: [SIMD2<Float>] = [[-15, -26], [15, -26], [16, -12], [13.5, 26], [2.4, 26], [0, -5], [-2.4, 26],
                                         [-13.5, 26], [-16, -12]]
            b.extrude(shape, thickness: 2.2, bevel: 1, plane: .xz, c)
            b.extrude([[-15.2, -26], [15.2, -26], [15.4, -23.2], [-15.4, -23.2]], thickness: 2.6, bevel: 0.6,
                      plane: .xz, Hex.shade(c, 0.85), smooth: 1)
            for x in [-11, -4, 4, 11] as [Float] { b.box(0.8, 2.8, 2.4, at: x, 1.4, -24.6, Hex.shade(c, 0.75), r: 0.2) }
            let seam = Hex.shade(c, 0.7)
            b.tube([[0, 2.25, -23], [0, 2.25, -13], [0.6, 2.25, -10.5], [1.8, 2.25, -10]], radius: 0.18, seam)
            for side in [-1, 1] as [Float] {
                b.tube([[side * 9, 2.25, -23], [side * 12, 2.25, -20], [side * 14.6, 2.25, -16.5]], radius: 0.18, seam)
                b.tube([[side * 7.6, 2.25, -12], [side * 7.9, 2.25, 25]], radius: 0.12, Hex.shade(c, 0.85), smooth: false)
            }
            b.cylinder(0.4, radius: 0.7, at: 0, 2.7, -24.6, metal, rough: 0.3, metal: true)
        case .shirt:
            // Folded, as in a shop: the front panel with collar, placket, buttons and a chest pocket.
            // Checkered shirts are gingham: white, the colour, and a mix where the stripes cross.
            let checked = o.options.pattern == .checkered
            let body = checked ? Hex.mix("#FFFFFF", c, 0.16) : c
            let trim = checked ? c : Hex.shade(c, 0.92)
            let panel: [SIMD2<Float>] = [[-13, -16], [0, -16], [13, -16], [13, 0], [13, 16], [0, 16], [-13, 16], [-13, 0]]
            b.extrude(panel, thickness: 2.6, bevel: 1.1, plane: .xz, body)
            if checked {
                b.check(panel, cell: 2, margin: 1.3, y: 2.64, mid: Hex.mix("#FFFFFF", c, 0.55), dark: c)
            }
            b.extrude([[-5.5, -16], [5.5, -16], [5, -14.4], [-5, -14.4]], thickness: 3, bevel: 0.5, plane: .xz,
                      trim, smooth: 1)
            for side in [-1, 1] as [Float] {
                let wing: [SIMD2<Float>] = [[0, -13.6], [side * -5.6, -16.2], [side * -6.8, -13], [side * -2.8, -9.4]]
                b.extrude(wing, thickness: 3.3, bevel: 0.5, plane: .xz, "#FFFFFF", smooth: 1)
            }
            b.box(1.8, 0.2, 23, at: 0, 2.65, 2.5, checked ? body : trim)
            for z in [-6, 0, 6, 12] as [Float] { b.cylinder(0.3, radius: 0.55, at: 0, 2.8, z, "#FFFFFF") }
            b.extrude([[4, -8], [9, -8], [9, -3], [6.5, -2], [4, -3]], thickness: 2.8, bevel: 0.3, plane: .xz,
                      checked ? Hex.mix("#FFFFFF", c, 0.55) : Hex.shade(c, 0.95), smooth: 0)
        case .underwear:
            // Briefs: waistband, scooped leg openings with binding, and a little bow.
            let shape: [SIMD2<Float>] = [[-9, -7.5], [9, -7.5], [9, -4.2], [7.6, -2.2], [5.6, 0.2], [3.8, 3.0],
                                         [2.9, 5.6], [2.7, 7.5], [-2.7, 7.5], [-2.9, 5.6], [-3.8, 3.0], [-5.6, 0.2],
                                         [-7.6, -2.2], [-9, -4.2]]
            b.extrude(shape, thickness: 1.0, bevel: 0.45, plane: .xz, c)
            b.extrude([[-9, -7.5], [9, -7.5], [9, -5.4], [-9, -5.4]], thickness: 1.45, bevel: 0.5, plane: .xz,
                      Hex.shade(c, 0.8), smooth: 1)
            for side in [-1, 1] as [Float] {
                let leg: [SIMD3<Float>] = [[side * 8.5, 1, -3.9], [side * 7.1, 1, -2], [side * 5.2, 1, 0.3],
                                           [side * 3.5, 1, 3], [side * 2.6, 1, 5.6], [side * 2.4, 1, 7]]
                b.tube(leg, radius: 0.28, Hex.shade(c, 0.85))
            }
            b.box(1.6, 0.5, 0.9, at: -0.9, 1.6, -6.4, "#FFFFFF", r: 0.2, yaw: 0.5)
            b.box(1.6, 0.5, 0.9, at: 0.9, 1.6, -6.4, "#FFFFFF", r: 0.2, yaw: -0.5)
            b.sphere(0.45, at: 0, 1.6, -6.4, "#FFFFFF")
        case .socks:
            // A pair lying flat, one on the other: cuffs, heels and toes in a contrasting colour.
            let sock: [SIMD2<Float>] = [[-2.4, -7], [2.4, -7], [2.4, 1.4], [7.4, 1.4], [9.0, 2.2], [9.4, 3.6], [8.4, 5.2],
                                        [0.6, 5.4], [-1.6, 5.0], [-2.6, 3.4]]
            let cuff: [SIMD2<Float>] = [[-2.4, -7], [2.4, -7], [2.4, -5.0], [-2.4, -5.0]]
            let heel: [SIMD2<Float>] = [[-2.6, 3.4], [-1.6, 5.0], [0.6, 5.4], [1.4, 3.6], [-0.4, 2.3]]
            let toe: [SIMD2<Float>] = [[7.0, 1.4], [9.0, 2.2], [9.4, 3.6], [8.4, 5.2], [7.0, 5.3], [6.6, 3.2]]
            let trim = "#FFFFFF"
            let placements: [SIMD3<Float>] = [[-4.7, 0, 0.3], [-2.1, 1.05, 1.3]]
            for p in placements {
                let shift = SIMD2<Float>(p.x, p.z)
                let at = SIMD3<Float>(0, p.y, 0)
                b.extrude(sock.map { $0 + shift }, thickness: 1.1, bevel: 0.45, plane: .xz, at: at, c)
                b.extrude(cuff.map { $0 + shift }, thickness: 1.3, bevel: 0.4, plane: .xz, at: at, trim, smooth: 1)
                b.extrude(heel.map { $0 + shift }, thickness: 1.25, bevel: 0.4, plane: .xz, at: at, trim)
                b.extrude(toe.map { $0 + shift }, thickness: 1.25, bevel: 0.4, plane: .xz, at: at, trim)
                for z in [-3.2, -1.6] as [Float] {
                    b.box(4.6, 0.15, 0.5, at: p.x, p.y + 1.12, z + p.z, Hex.shade(c, 0.75))
                }
            }
        case .belt:
            // Coiled up, standing on its edge, with the buckle at the end of the tail.
            var path: [SIMD3<Float>] = []
            let turns: Float = 2.6
            let count = 62
            for i in 0..<count {
                let f = Float(i) / Float(count - 1)
                let a = f * turns * 2 * .pi
                let r: Float = 1.8 + 2.8 * f
                path.append([r * cos(a), 1.8, r * sin(a) + 0.9])
            }
            let end = path[count - 1]
            let dir = MeshKit.unit(end - path[count - 2])
            path.append(end + dir * 1.2)
            b.strap(path, halfN: 0.22, halfB: 1.6, facing: [0, 1, 0], c, smooth: false, rough: 0.5)
            let centre = end + dir * 2.6
            let yaw = atan2(-dir.z, dir.x)
            let gold = "#D4AF37"
            func part(_ lx: Float, _ ly: Float, _ sx: Float, _ sy: Float) {
                let p = centre + SIMD3<Float>(cos(yaw) * lx, ly, -sin(yaw) * lx)
                b.box(sx, sy, 0.5, at: p.x, p.y, p.z, gold, r: 0.15, yaw: yaw, rough: 0.3, metal: true)
            }
            part(-1.6, 0, 0.5, 3.4)
            part(1.6, 0, 0.5, 3.4)
            part(0, 1.6, 3.7, 0.5)
            part(0, -1.6, 3.7, 0.5)
        case .outerwear:
            outerwear(b, coat: (o.options.outerwear ?? .jacket) == .coat, colour: c)
        case .flipFlops:
            // A pair: two-tone soles and Y straps from the toe post.
            let sole: [SIMD2<Float>] = [[0.6, -13], [2.6, -12.4], [4.0, -10.4], [4.6, -7], [4.2, -3], [3.6, 1], [3.8, 5],
                                        [3.9, 9], [3.2, 12], [1.2, 13.3], [-1.2, 13.3], [-3.2, 12], [-3.7, 9], [-3.6, 5],
                                        [-3.6, 1], [-4.0, -3], [-4.4, -7], [-4.2, -10.4], [-3.2, -12.4], [-1.4, -13.2]]
            for (m, dx) in [(Float(1), Float(5.4)), (Float(-1), Float(-5.4))] {
                let outline = sole.map { SIMD2<Float>($0.x * m + dx, $0.y) }
                b.extrude(outline, thickness: 0.8, bevel: 0.35, plane: .xz, Hex.shade(c, 0.8), rough: 0.7)
                b.extrude(outline, thickness: 0.9, bevel: 0.4, plane: .xz, at: [0, 0.7, 0], Hex.mix(c, "#FFFFFF", 0.55),
                          rough: 0.8)
                let post = SIMD3<Float>(-1.2 * m + dx, 1.6, -8.4)
                for side in [-1, 1] as [Float] {
                    let strap: [SIMD3<Float>] = [post, [dx - 1.2 * m + side * 1.4, 3.2, -6.8], [dx + side * 3.0, 3.6, -3.4],
                                                 [dx + side * 3.9, 2.6, -0.4], [dx + side * 4.1, 1.6, 0.8]]
                    b.strap(strap, halfN: 0.55, halfB: 0.3, facing: [0, 1, 0], c, rough: 0.5)
                }
                b.cylinder(0.6, radius: 0.55, at: post.x, 2.0, post.z, c)
            }
        case .sneakers:
            shoe(b, colour: c, mirror: 1, dx: 5.6, scale: 1, baby: false)
            shoe(b, colour: c, mirror: -1, dx: -5.6, scale: 1, baby: false)
        // MARK: Electronics
        case .laptop:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.6, rough: 0.35, metal: true)
            b.cylinder(0.05, radius: 1.5, at: 0, h, 0, Hex.shade(c, 1.1), rough: 0.2, metal: true)
            b.box(w * 0.9, 0.3, 0.5, at: 0, h * 0.5, -dp / 2, Hex.shade(c, 0.75))
        case .iecCable:
            // Coiled, with a slim moulded plug at the wall end and a figure-8 (C7) connector at the other.
            let wire: Float = 0.35
            let coilPath = coil(centre: [-1, 0, 0], radius: 4.0, wire: wire)
            b.tube(coilPath, radius: wire, c, smooth: false)
            let start = coilPath[0], end = coilPath[coilPath.count - 1]
            b.tube([end, [end.x + 1.6, wire, end.z + 1.2], [3.6, wire, 2.6]], radius: wire, c)
            mouldedPlug(b, o.options.plugType, at: [3.4, 0.9, 2.6], colour: c)
            b.tube([start, [start.x - 1.4, wire, start.z - 1.2], [-6.4, wire, -2.4]], radius: wire, c)
            figureEight(b, at: [-6.2, 0, -2.4], colour: c)
        case .usbCCable:
            let wire: Float = 0.22
            let coilPath = coil(centre: [0, 0, 0], radius: 3.2, wire: wire)
            b.tube(coilPath, radius: wire, c, smooth: false)
            let start = coilPath[0], end = coilPath[coilPath.count - 1]
            b.tube([end, [3.6, wire, 1.5]], radius: wire, c)
            b.tube([start, [-3.6, wire, -1.5]], radius: wire, c)
            b.box(1.6, 0.6, 1.0, at: 4.3, 0.3, 1.5, Hex.shade(c, 0.9), r: 0.25)
            b.box(1.6, 0.6, 1.0, at: -4.3, 0.3, -1.5, Hex.shade(c, 0.9), r: 0.25)
            b.box(0.9, 0.3, 0.75, at: 5.4, 0.3, 1.5, metal, r: 0.12, metal: true)
            b.box(0.9, 0.3, 0.75, at: -5.4, 0.3, -1.5, metal, r: 0.12, metal: true)
        case .smallTray:
            b.box(w, 0.4, dp, at: 0, 0.2, 0, c, r: 0.3)
            b.box(w, h, 0.5, at: 0, h / 2, dp / 2 - 0.25, c, r: 0.2)
            b.box(w, h, 0.5, at: 0, h / 2, -dp / 2 + 0.25, c, r: 0.2)
            b.box(0.5, h, dp, at: w / 2 - 0.25, h / 2, 0, c, r: 0.2)
            b.box(0.5, h, dp, at: -w / 2 + 0.25, h / 2, 0, c, r: 0.2)
        case .plugAdapter:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.8)
            socketFace(b, o.options.adapterFrom, y: h, colour: "#3B3F4A")
            plugPins(b, plugForSocket(o.options.adapterTo), at: w / 2, y: h / 2, z: 0)
        case .multiPortCharger:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.8)
            for i in 0..<4 {
                b.box(1.1, 0.15, 0.45, at: -w * 0.3 + Float(i) * w * 0.2, h, dp / 2 - 1, "#3B3F4A")
            }
            b.box(2, 0.15, 1.1, at: 0, h, -dp / 2 + 1.2, "#3B3F4A", r: 0.3)
        case .compactUSBPlug:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.6)
            b.box(1.2, 0.12, 0.45, at: -w * 0.1, h, 0, "#3B3F4A")
            plugPins(b, o.options.plugType, at: w / 2, y: h / 2, z: 0)
        case .usbFan:
            b.cylinder(h, radius: w / 2, at: 0, h / 2, 0, Hex.shade(c, 0.85))
            b.cylinder(h + 0.05, radius: w / 2 - 0.8, at: 0, h / 2, 0, "#FFFFFF")
            for i in 0..<3 {
                let a = Float(i) * 2 * .pi / 3
                b.box(w * 0.34, 0.3, 2.4, at: cos(a) * w * 0.17, h + 0.1, -sin(a) * w * 0.17, c, r: 0.1, yaw: a)
            }
            b.sphere(1.1, at: 0, h + 0.2, 0, Hex.shade(c, 0.7))
        case .powerbank:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.6)
            for i in 0..<4 {
                b.box(0.4, 0.1, 0.4, at: w * 0.2 + Float(i) * 0.8, h, dp * 0.3, "#7CFC9A")
            }
            b.box(0.4, h * 0.4, 1.2, at: w / 2, h / 2, 0, "#1E2430")

        case .wirelessPowerbank:
            // Lying with its magnetic back up: the ring that holds it to a phone, the charge lights
            // and a USB-C port on one end.
            b.extrude(roundedRectOutline(width: w, height: dp, radius: 1.3), thickness: h, bevel: 0.5, plane: .xz, c,
                      smooth: 0, rough: 0.35)
            b.cylinder(0.03, radius: 2.15, at: 0, h + 0.005, -0.6, Hex.shade(c, 0.96), rough: 0.5)
            let ring = (0..<40).map { i -> SIMD3<Float> in
                let a = Float(i) / 40 * 2 * .pi
                return [2.3 * cos(a), h + 0.03, -0.6 + 2.3 * sin(a)]
            }
            b.tube(ring, radius: 0.06, Hex.shade(c, 0.82), closed: true)
            for i in 0..<4 {
                b.cylinder(0.04, radius: 0.12, at: -0.9 + Float(i) * 0.6, h + 0.01, dp / 2 - 1.1, "#7CFC9A", rough: 0.2)
            }
            b.box(0.9, 0.3, 0.1, at: 0, h / 2, dp / 2 + 0.01, "#1E2430", r: 0.1)
        case .ethernetCable:
            // Coiled, with a clear RJ45 plug (gold contacts and its clip) at each end.
            let wire: Float = 0.28
            let coilPath = coil(centre: [0, 0, 0], radius: 3.3, wire: wire)
            b.tube(coilPath, radius: wire, c, smooth: false)
            let start = coilPath[0], end = coilPath[coilPath.count - 1]
            for (from, x, z, dir) in [(end, Float(4.0), Float(1.6), Float(1)), (start, Float(-4.0), Float(-1.6), Float(-1))] {
                b.tube([from, [x, wire, z]], radius: wire, c)
                b.box(1.3, 0.75, 0.95, at: x + dir * 0.6, 0.38, z, Hex.shade(c, 0.8), r: 0.2)
                b.clearBox(1.6, 0.85, 1.15, at: x + dir * 1.9, 0.43, z, "#E8F1F8", opacity: 0.55, r: 0.08)
                for k in 0..<4 {
                    b.box(0.5, 0.05, 0.08, at: x + dir * 2.35, 0.82, z - 0.36 + Float(k) * 0.24, "#D4AF37", metal: true)
                }
                b.box(1.0, 0.2, 0.45, at: x + dir * 1.6, 0.95, z, "#E8F1F8", r: 0.05)
            }
        case .usbCHub:
            // A slim aluminium hub on a short cable: HDMI, two USB-A, USB-C and a card slot
            // along its front edge.
            let bodyW = w - 4.5
            let x0 = w / 2 - bodyW / 2
            b.extrude(roundedRectOutline(width: bodyW, height: dp, radius: 0.9).map { $0 + SIMD2<Float>(x0, 0) },
                      thickness: h, bevel: 0.45, plane: .xz, c, smooth: 0, rough: 0.35)
            b.box(bodyW - 1.2, 0.03, dp - 1.2, at: x0, h + 0.005, 0, Hex.shade(c, 1.12), r: 0.5, rough: 0.3)
            let ports: [(Float, Float, Float)] = [(1.5, 0.5, 0.15), (1.25, 0.45, 0.06), (1.25, 0.45, 0.06),
                                                  (0.9, 0.3, 0.14), (2.2, 0.18, 0.05)]
            var px = x0 - bodyW / 2 + 0.9
            for (pw, ph, pr) in ports {
                b.box(pw, ph, 0.1, at: px + pw / 2, h / 2, dp / 2 + 0.01, "#1E2228", r: pr)
                px += pw + 0.35
            }
            let tail: [SIMD3<Float>] = [[x0 - bodyW / 2 + 0.2, h / 2, 0], [x0 - bodyW / 2 - 1.2, 0.35, 0.2],
                                        [-w / 2 + 2.6, 0.3, 0.9], [-w / 2 + 2.0, 0.3, 1.0]]
            b.tube(tail, radius: 0.22, Hex.shade(c, 0.6))
            b.box(1.4, 0.55, 0.95, at: -w / 2 + 1.3, 0.3, 1.0, c, r: 0.25)
            b.box(0.8, 0.28, 0.7, at: -w / 2 + 0.2, 0.3, 1.0, metal, r: 0.12, metal: true)

        case .travelRouter:
            // A slim white travel router with a small status display and its ports along one end.
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.55, rough: 0.35)
            b.box(2.6, 0.06, 1.5, at: 0, h + 0.01, -2.6, "#1B1F27", r: 0.2, rough: 0.2)
            b.box(2.2, 0.06, 1.1, at: 0, h + 0.03, -2.6, "#3D8BFD", r: 0.15, rough: 0.2)
            b.box(1.6, 0.06, 0.25, at: 0, h + 0.01, 2.9, "#B8C2CC", r: 0.1)
            for x in [-1.4, 1.4] as [Float] {
                b.box(1.6, 0.8, 0.12, at: x, h / 2, dp / 2 + 0.02, "#2B2F36", r: 0.1)
            }
            b.box(0.9, 0.3, 0.12, at: 2.6, h / 2, dp / 2 + 0.02, "#2B2F36", r: 0.1)
        case .portableDrive:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.7, rough: 0.4)
            b.box(w - 1, 0.06, dp - 1, at: 0, h + 0.01, 0, Hex.shade(c, 1.2), r: 0.5, rough: 0.3)
            b.cylinder(0.06, radius: 0.3, at: 2.8, h + 0.04, 4.6, "#4FC3F7", rough: 0.2)
            b.box(1.0, 0.35, 0.12, at: 0, h / 2, dp / 2 + 0.02, "#22262C", r: 0.1)

        case .wiredEarphones:
            // Two buds on a Y cable, loosely looped, ending in a 3.5 mm jack or a USB-C plug.
            let ox: Float = -1.5
            for sx in [-1, 1] as [Float] {
                b.sphere(0.95, at: sx * 2.3 + ox, 0.95, -3.8, c)
                b.tube([[sx * 2.3 + ox, 0.45, -3.2], [sx * 2.15 + ox, 0.45, -1.8], [sx * 2.0 + ox, 0.45, -0.8]],
                       radius: 0.42, c, smooth: false, rough: 0.35)
                b.tube([[sx * 2.0 + ox, 0.15, -0.6], [sx * 1.6 + ox, 0.12, 0.4], [sx * 0.5 + ox, 0.12, 1.2], [ox, 0.12, 1.5]],
                       radius: 0.1, c)
            }
            b.cylinder(0.9, radius: 0.3, at: ox, 0.3, 1.7, c, axis: .z)
            let cable: [SIMD3<Float>] = [[0, 0.12, 2.2], [0.2, 0.12, 3.6], [-1.6, 0.12, 4.6], [-3.2, 0.12, 3.6],
                                         [-2.6, 0.12, 1.8], [-0.6, 0.12, 2.6], [1.2, 0.12, 4.2], [2.4, 0.12, 4.6],
                                         [3.2, 0.12, 4.5]]
            b.tube(cable.map { $0 + SIMD3<Float>(ox, 0, 0) }, radius: 0.1, c)
            if (o.options.earphoneConnector ?? .jack35) == .usbC {
                b.box(1.7, 0.55, 0.95, at: 4.1 + ox, 0.3, 4.5, c, r: 0.25)
                b.box(0.75, 0.28, 0.62, at: 5.3 + ox, 0.3, 4.5, metal, r: 0.12, rough: 0.3, metal: true)
            } else {
                b.lathe([[0.38, 0], [0.42, 0.3], [0.42, 1.6], [0.3, 1.9], [0, 1.9]], at: [3.2 + ox, 0.42, 4.5], axis: .x, c)
                b.lathe([[0.18, 0], [0.18, 1.3], [0.12, 1.45], [0, 1.5]], at: [5.1 + ox, 0.42, 4.5], axis: .x, metal,
                        rough: 0.25, metal: true)
                for x in [5.7, 6.1] as [Float] { b.cylinder(0.06, radius: 0.19, at: x + ox, 0.42, 4.5, "#2B2F36", axis: .x) }
            }
        case .wirelessEarphones:
            // The charging case lying on its back: the lid's seam and the status light.
            b.extrude([[-3.05, -2.3], [3.05, -2.3], [3.05, 2.3], [-3.05, 2.3]], thickness: 2.2, bevel: 1.05, plane: .xz, c,
                      smooth: 3, rough: 0.25)
            b.tube([[-3.0, 0.5, -0.9], [-3.0, 1.5, -0.9], [-2.4, 2.22, -0.9], [2.4, 2.22, -0.9], [3.0, 1.5, -0.9],
                    [3.0, 0.5, -0.9]], radius: 0.035, "#B9BEC6", smooth: false)
            b.cylinder(0.05, radius: 0.14, at: 0, 2.22, 0.9, "#4CD964", rough: 0.2)

        // MARK: Baby
        case .travelPram:
            travelPram(b, canopy: c)
        case .babySleepSuit:
            let dz: Float = -1.75
            let half: [SIMD2<Float>] = [[0, -21.5], [3.8, -23.5], [8.5, -22], [18, -10], [18.5, -6], [14.5, -5],
                                        [9, -13.5], [9.5, 6], [9.2, 22], [8.6, 26], [6, 27], [3, 26.2], [1.6, 10]]
            let shift = SIMD2<Float>(0, dz)
            b.extrude(mirrored(half).map { $0 + shift }, thickness: 1.6, bevel: 0.7, plane: .xz, c)
            let trim = Hex.shade(c, 0.82)
            for side in [-1, 1] as [Float] {
                let foot: [SIMD2<Float>] = [[side * 3, 23], [side * 9.3, 23], [side * 8.6, 26], [side * 6, 27], [side * 3, 26.2]]
                b.extrude(foot.map { $0 + shift }, thickness: 1.8, bevel: 0.5, plane: .xz, trim)
                let cuff: [SIMD2<Float>] = [[side * 18, -10], [side * 18.5, -6], [side * 14.5, -5], [side * 15.2, -8.8]]
                b.extrude(cuff.map { $0 + shift }, thickness: 1.8, bevel: 0.4, plane: .xz, trim, smooth: 1)
            }
            let neck: [SIMD2<Float>] = [[-3.8, -23.5], [0, -21.5], [3.8, -23.5], [4.3, -22.3], [0, -20.2], [-4.3, -22.3]]
            b.extrude(neck.map { $0 + shift }, thickness: 1.9, bevel: 0.4, plane: .xz, trim, smooth: 1)
            for z in [-18, -13, -8, -3, 2, 7] as [Float] {
                b.cylinder(0.3, radius: 0.5, at: 0, 1.7, z + dz, "#FFFFFF")
            }
            b.extrude(star(centre: [4.5, -12 + dz], outer: 2.6, inner: 1.1), thickness: 1.8, bevel: 0.3, plane: .xz,
                      "#F6C35B", smooth: 0)
        case .babyTrousers:
            let half: [SIMD2<Float>] = [[0, -15], [8.5, -15], [9.5, -6], [8.5, 12.5], [8.6, 15], [3.2, 15], [3, 12.5],
                                        [0, -1.5]]
            b.extrude(mirrored(half), thickness: 1.4, bevel: 0.6, plane: .xz, c)
            let trim = Hex.shade(c, 0.82)
            b.extrude([[-8.6, -15], [8.6, -15], [8.8, -12.6], [-8.8, -12.6]], thickness: 1.7, bevel: 0.5, plane: .xz,
                      trim, smooth: 1)
            for side in [-1, 1] as [Float] {
                let cuff: [SIMD2<Float>] = [[side * 3.2, 12.6], [side * 8.6, 12.6], [side * 8.6, 15], [side * 3.2, 15]]
                b.extrude(cuff, thickness: 1.65, bevel: 0.45, plane: .xz, trim, smooth: 1)
                b.tube([[0, 1.8, -13.6], [side * 1.2, 1.8, -12.2], [side * 1.6, 1.8, -9.8]], radius: 0.18, "#FFFFFF")
            }
        case .babyShirt:
            let checked = o.options.pattern == .checkered
            let half: [SIMD2<Float>] = [[0, -10.5], [3.5, -13], [6.5, -12.5], [13.5, -7.5], [11, -2.5], [8.2, -4.5],
                                        [8.5, 12.5]]
            let outline = mirrored(half)
            b.extrude(outline, thickness: 1.3, bevel: 0.55, plane: .xz, checked ? Hex.mix("#FFFFFF", c, 0.16) : c)
            if checked {
                b.check(outline, cell: 1.4, margin: 0.75, y: 1.34, mid: Hex.mix("#FFFFFF", c, 0.55), dark: c)
            }
            let neck: [SIMD2<Float>] = [[-3.5, -13], [0, -10.5], [3.5, -13], [4.1, -11.9], [0, -9.2], [-4.1, -11.9]]
            b.extrude(neck, thickness: 1.55, bevel: 0.4, plane: .xz, Hex.shade(c, 0.85), smooth: 1)
            let heart: [SIMD2<Float>] = [[0, 4.2], [-2.6, 1.6], [-2.8, 0.2], [-1.6, -0.8], [0, 0.2], [1.6, -0.8],
                                         [2.8, 0.2], [2.6, 1.6]]
            b.extrude(heart, thickness: 1.5, bevel: 0.3, plane: .xz, "#FFFFFF", smooth: 1)
        case .babyHat:
            // A beanie with a ribbed band and two little bear ears.
            let dome: [SIMD2<Float>] = [[7.4, 0], [7.4, 3.2], [7.1, 5.4], [6.2, 7.6], [4.6, 9.2], [2.5, 10.0], [0, 10.2]]
            b.lathe(dome, at: [0, 0, 0], axis: .y, c, rough: 0.9)
            b.lathe([[7.8, 0], [7.9, 0.2], [7.9, 3.0], [7.6, 3.3], [7.4, 3.3]], at: [0, 0, 0], axis: .y,
                    Hex.shade(c, 0.85), caps: false, rough: 0.95)
            for side in [-1, 1] as [Float] {
                b.sphere(2.2, at: side * 4.6, 9.4, 0, c)
                b.sphere(1.2, at: side * 4.9, 9.7, 1.3, "#F7C9D9")
            }
        case .nappies:
            // A pack standing up, with a coloured band, a round badge with a star, and a carry handle.
            let pack = "#FAFAFA"
            b.box(w, 20, dp, at: 0, 10, 0, pack, r: 1.6, rough: 0.5)
            b.box(w + 0.1, 6, dp + 0.1, at: 0, 15, 0, c, r: 1.6, rough: 0.5)
            b.cylinder(0.2, radius: 4.5, at: 0, 7.5, dp / 2 + 0.05, Hex.shade(c, 1.12), axis: .z)
            b.extrude(star(centre: [0, 7.5], outer: 2.6, inner: 1.15), thickness: 0.4, bevel: 0.1, plane: .xy,
                      at: [0, 0, dp / 2 + 0.3], "#FFFFFF", smooth: 0)
            for x in [-8.5, 8.5] as [Float] {
                b.tube([[x, 1.5, dp / 2 + 0.06], [x, 7, dp / 2 + 0.06]], radius: 0.4, c, smooth: false)
            }
            b.strap([[-4, 20, 0], [-3.5, 23.5, 0], [0, 24.5, 0], [3.5, 23.5, 0], [4, 20, 0]], halfN: 1.2, halfB: 0.12,
                    facing: [0, 0, 1], pack, rough: 0.5)

        case .babySweater:
            // Knitted: ribbed cuffs, hem and neck, and two cables down the front.
            let half: [SIMD2<Float>] = [[0, -11.2], [3.6, -13], [7.2, -12.6], [17.8, -1.6], [15.8, 1.2], [9.6, -5.0],
                                        [9.8, 11], [9.6, 13]]
            b.extrude(mirrored(half), thickness: 2.0, bevel: 0.9, plane: .xz, c, rough: 0.95)
            let rib = Hex.shade(c, 0.85)
            b.extrude([[-9.8, 10.8], [9.8, 10.8], [9.6, 13], [-9.6, 13]], thickness: 2.3, bevel: 0.5, plane: .xz, rib,
                      smooth: 1, rough: 0.95)
            for sx in [-1, 1] as [Float] {
                let cuff: [SIMD2<Float>] = [[sx * 17.8, -1.6], [sx * 15.8, 1.2], [sx * 14.6, 0.0], [sx * 16.6, -2.8]]
                b.extrude(cuff, thickness: 2.3, bevel: 0.4, plane: .xz, rib, smooth: 1, rough: 0.95)
                let cablePath: [SIMD3<Float>] = (0..<18).map { k -> SIMD3<Float> in
                    SIMD3<Float>(sx * 3.6 + 0.6 * sin(Float(k) * .pi / 2), 2.05, -8 + Float(k))
                }
                b.tube(cablePath, radius: 0.28, rib, rough: 0.95)
            }
            let neck: [SIMD2<Float>] = [[-3.6, -13], [0, -11.2], [3.6, -13], [4.3, -11.8], [0, -9.8], [-4.3, -11.8]]
            b.extrude(neck, thickness: 2.3, bevel: 0.4, plane: .xz, rib, smooth: 1, rough: 0.95)
            for i in 0..<12 {
                b.box(0.12, 0.05, 2.0, at: -8.5 + 17 * Float(i) / 11, 2.32, 11.9, Hex.shade(c, 0.72))
            }
        case .vest:
            // A sleeveless knitted V-neck, lying flat: ribbed neckline, armholes and hem, and a
            // cable down each side of the front.
            let half: [SIMD2<Float>] = [[0, -10], [7, -27], [14, -27.5], [15, -24.5], [15.6, -19.5], [17.4, -14.2],
                                        [21, -11], [21, 24.5], [20.5, 28]]
            b.extrude(mirrored(half), thickness: 1.8, bevel: 0.8, plane: .xz, c, rough: 0.95)
            let rib = Hex.shade(c, 0.85)
            let vNeck: [SIMD2<Float>] = [[-7, -27.3], [0, -10], [7, -27.3], [5.4, -27.3], [0, -13.2], [-5.4, -27.3]]
            b.extrude(vNeck, thickness: 2.05, bevel: 0.35, plane: .xz, rib, smooth: 0, rough: 0.95)
            b.extrude([[-20.9, 24.6], [20.9, 24.6], [20.5, 28], [-20.5, 28]], thickness: 2.05, bevel: 0.4, plane: .xz,
                      rib, smooth: 1, rough: 0.95)
            for i in 0..<20 {
                b.box(0.12, 0.05, 3.0, at: -19.5 + 39 * Float(i) / 19, 2.07, 26.3, Hex.shade(c, 0.72))
            }
            for sx in [-1, 1] as [Float] {
                let armhole: [SIMD3<Float>] = [[sx * 14.3, 1.75, -27.2], [sx * 14.9, 1.75, -24.3], [sx * 15.4, 1.75, -19.4],
                                               [sx * 17.2, 1.75, -14.0], [sx * 20.6, 1.75, -11.2]]
                b.tube(armhole, radius: 0.55, rib, rough: 0.95)
                let cablePath: [SIMD3<Float>] = (0..<38).map { k -> SIMD3<Float> in
                    SIMD3<Float>(sx * 9 + 0.9 * sin(Float(k) * .pi / 2), 1.85, -9 + Float(k) * 0.9)
                }
                b.tube(cablePath, radius: 0.4, rib, rough: 0.95)
            }
        case .babyJacket:
            // A little puffer with a hood (fleece-lined), quilting seams and a zip.
            let dz: Float = 2.8
            func shifted(_ pts: [SIMD2<Float>]) -> [SIMD2<Float>] { pts.map { SIMD2<Float>($0.x, $0.y + dz) } }
            let half: [SIMD2<Float>] = [[0, -11], [4.5, -12.6], [8, -12], [19, -2.6], [17, 0.9], [10.2, -5], [10.4, 13.2],
                                        [10, 14.6]]
            b.extrude(shifted(mirrored(half)), thickness: 3.2, bevel: 1.4, plane: .xz, c, rough: 0.5)
            let hood: [SIMD2<Float>] = [[-6.6, -11.4], [-7.4, -15], [-5.4, -18.6], [0, -20.2], [5.4, -18.6], [7.4, -15],
                                        [6.6, -11.4]]
            b.extrude(shifted(hood), thickness: 2.8, bevel: 1.2, plane: .xz, Hex.shade(c, 0.92), rough: 0.5)
            let lining = hood.map { SIMD2<Float>($0.x * 0.62, ($0.y + 12.6) * 0.62 - 12.6) }
            b.extrude(shifted(lining), thickness: 2.95, bevel: 0.6, plane: .xz, "#F4E6D8", rough: 0.95)
            let seam = Hex.shade(c, 0.78)
            for z in [-6, -1, 4, 9] as [Float] {
                b.tube([[-9.9, 3.22, z + dz], [9.9, 3.22, z + dz]], radius: 0.13, seam, smooth: false)
            }
            for sx in [-1, 1] as [Float] {
                for k in [0.45, 0.75] as [Float] {
                    let a = SIMD2<Float>(10.2, -5) + (SIMD2<Float>(19, -2.6) - SIMD2<Float>(10.2, -5)) * k
                    let e = SIMD2<Float>(8, -12) + (SIMD2<Float>(17, 0.9) - SIMD2<Float>(8, -12)) * k
                    b.tube([[sx * a.x, 3.0, a.y + dz], [sx * (a.x + e.x) / 2, 3.2, (a.y + e.y) / 2 + dz]], radius: 0.12,
                           seam, smooth: false)
                }
            }
            b.tube([[0, 3.4, -11 + dz], [0, 3.4, 14.4 + dz]], radius: 0.2, "#3B3F4A", smooth: false)
            b.box(0.9, 0.5, 2.2, at: 0.8, 3.6, -9.4 + dz, metal, r: 0.2, rough: 0.3, metal: true)
        case .babySneakers:
            shoe(b, colour: c, mirror: 1, dx: 3.1, scale: 0.44, baby: true)
            shoe(b, colour: c, mirror: -1, dx: -3.1, scale: 0.44, baby: true)
        case .babyWipes:
            // A soft pack with a flip lid.
            b.extrude([[-w / 2, -dp / 2], [w / 2, -dp / 2], [w / 2, dp / 2], [-w / 2, dp / 2]], thickness: h, bevel: 2.2,
                      plane: .xz, "#F7F8FA", smooth: 3, rough: 0.55)
            b.extrude([[-4.6, -2.9], [4.6, -2.9], [4.6, 2.9], [-4.6, 2.9]], thickness: 0.6, bevel: 0.25, plane: .xz,
                      at: [0, h - 0.15, 0], c, smooth: 3, rough: 0.4)
            b.box(1.8, 0.4, 0.6, at: 0, h + 0.5, 3.0, Hex.shade(c, 0.8), r: 0.15)
            let drop: [SIMD2<Float>] = [[0, -1.4], [0.9, 0.1], [0.8, 0.9], [0, 1.3], [-0.8, 0.9], [-0.9, 0.1]]
            for x in [-6.6, 6.6] as [Float] {
                b.extrude(drop.map { $0 + SIMD2<Float>(x, 0) }, thickness: 0.2, bevel: 0.05, plane: .xz,
                          at: [0, h - 0.08, 0], c)
            }

        // MARK: Gifts
        case .giftBoxed:
            let ribbon = "#F28DA8"
            let size: Float = 16, tall: Float = 10
            b.box(size, tall - 2, size, at: 0, (tall - 2) / 2, 0, c, r: 0.3)
            b.box(size + 0.6, 2.2, size + 0.6, at: 0, tall - 1.1, 0, Hex.shade(c, 1.08), r: 0.3)
            b.box(2.2, tall + 0.15, size + 0.7, at: 0, tall / 2, 0, ribbon)
            b.box(size + 0.7, tall + 0.15, 2.2, at: 0, tall / 2, 0, ribbon)
            for side in [-1, 1] as [Float] {
                let loop: [SIMD3<Float>] = [[0, tall + 0.4, 0], [side * 1.8, tall + 2.6, -0.4], [side * 4.2, tall + 2.8, 0],
                                            [side * 3.6, tall + 1.0, 0.5]]
                b.strap(loop, halfN: 0.12, halfB: 1.1, facing: [0, 0, 1], ribbon, closed: true, rough: 0.4)
                b.strap([[0, tall + 0.3, 0], [side * 1.5, tall + 0.25, 1.5], [side * 2.6, tall + 0.2, 4.2]], halfN: 0.9,
                        halfB: 0.12, facing: [0, 1, 0], ribbon, rough: 0.4)
            }
            b.sphere(1.2, at: 0, tall + 0.6, 0, ribbon)
        case .giftSachet:
            // A little drawstring pouch, tied with a bow.
            let ribbon = "#E9C46A"
            let shape: [SIMD2<Float>] = [[-5, 6.5], [5, 6.5], [5.2, 0], [4.6, -2.2], [2.6, -3.2], [4.2, -4.8], [4.2, -6.2],
                                         [2, -6.6], [0, -6.0], [-2, -6.6], [-4.2, -6.2], [-4.2, -4.8], [-2.6, -3.2],
                                         [-4.6, -2.2], [-5.2, 0]]
            b.extrude(shape, thickness: 2.2, bevel: 1.0, plane: .xz, c)
            b.strap([[-3, 1.9, -3.2], [0, 2.3, -3.3], [3, 1.9, -3.2]], halfN: 0.6, halfB: 0.1, facing: [0, 1, 0], ribbon,
                    rough: 0.4)
            for side in [-1, 1] as [Float] {
                let loop: [SIMD3<Float>] = [[0, 2.4, -3.3], [side * 1.6, 2.4, -4.6], [side * 3.0, 2.4, -4.0],
                                            [side * 2.2, 2.4, -2.6]]
                b.strap(loop, halfN: 0.6, halfB: 0.1, facing: [0, 1, 0], ribbon, closed: true, rough: 0.4)
                b.strap([[0, 2.35, -3.3], [side * 1.2, 2.3, -1.8], [side * 1.8, 2.25, 0.6]], halfN: 0.5, halfB: 0.08,
                        facing: [0, 1, 0], ribbon, rough: 0.4)
            }
            b.sphere(0.5, at: 0, 2.5, -3.3, ribbon)

        // MARK: Toiletries
        case .shampoo:
            let body: [SIMD2<Float>] = [[0, 0], [1.9, 0], [2.15, 0.4], [2.2, 1], [2.2, 11], [2.0, 12.2], [1.3, 13],
                                        [1.0, 13.4], [0, 13.4]]
            b.lathe(body, at: [0, 2.2, -8.1], axis: .z, c)
            b.lathe([[0, 13.2], [1.35, 13.2], [1.4, 15.8], [1.1, 16.2], [0, 16.2]], at: [0, 2.2, -8.1], axis: .z, "#FFFFFF")
            b.cylinder(6, radius: 2.24, at: 0, 2.2, -2.5, "#FFFFFF", axis: .z)
        case .toothpaste:
            b.box(w, h, dp * 0.88, at: 0, h / 2, dp * 0.06, c, r: 1.2)
            b.cylinder(dp * 0.12, radius: 1.1, at: 0, h / 2, -dp / 2 + dp * 0.06, "#7EC8E3", axis: .z)
            b.box(w * 1.01, h * 0.5, dp * 0.15, at: 0, h / 2, dp * 0.3, "#7EC8E3", r: 0.3)
        case .toothbrush:
            b.box(w, h * 0.8, dp * 0.78, at: 0, h * 0.4, dp * 0.11, c, r: 0.7)
            b.box(w * 0.9, h * 0.6, dp * 0.2, at: 0, h * 0.3, -dp / 2 + dp * 0.1, c, r: 0.4)
            b.box(w * 0.8, h * 0.5, dp * 0.16, at: 0, h * 0.85, -dp / 2 + dp * 0.1, "#FFFFFF", r: 0.2)
        case .comb:
            b.box(w * 0.35, h, dp, at: -w * 0.32, h / 2, 0, c, r: 0.2)
            for i in 0..<10 {
                b.box(w * 0.6, h * 0.8, 0.5, at: w * 0.15, h * 0.4, -dp / 2 + 1 + Float(i) * (dp - 2) / 9, c)
            }
        case .pocketTissues:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 1)
            b.box(w * 0.3, 0.8, 1.6, at: 0, h + 0.2, 0, "#FFFFFF", r: 0.35)
        case .toiletPaper:
            // Standing on end, so it doesn't look as if it's about to roll away.
            let roll: [SIMD2<Float>] = [[2.1, 10], [2.1, 0.05], [2.4, 0], [5.3, 0], [5.5, 0.2], [5.5, 9.8], [5.3, 10],
                                        [2.4, 10], [2.1, 9.95]]
            b.lathe(roll, at: [0, 0, 0], axis: .y, c, caps: false, rough: 0.95)
            b.lathe([[2.0, 10], [2.0, 0]], at: [0, 0, 0], axis: .y, "#C9A27E", caps: false)
        case .faceMask:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.25)
            for z in [-dp * 0.2, 0, dp * 0.2] {
                b.box(w * 0.9, 0.1, 0.3, at: 0, h, z, Hex.shade(c, 0.88))
            }
            b.box(0.3, 0.1, dp * 0.7, at: -w / 2 - 1.4, 0.05, 0, "#FFFFFF")
            b.box(0.3, 0.1, dp * 0.7, at: w / 2 + 1.4, 0.05, 0, "#FFFFFF")

        // MARK: Accessories, health
        case .airTag:
            b.cylinder(h, radius: w / 2, at: 0, h / 2, 0, c, rough: 0.3)
            b.cylinder(0.05, radius: w / 2 * 0.8, at: 0, h, 0, metal, rough: 0.2, metal: true)
        case .healthMaterials:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.8)
            b.box(w * 0.42, 0.2, dp * 0.13, at: 0, h, 0, "#E55B5B")
            b.box(w * 0.13, 0.2, dp * 0.5, at: 0, h, 0, "#E55B5B")
        case .penAndPaper:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.3)
            b.box(w, h + 0.2, 1.2, at: 0, h / 2, -dp / 2 + 0.6, "#E07A5F", r: 0.2)
            b.lines(count: 6, width: w * 0.8, top: h + 0.02, fromZ: -dp / 2 + 3, spacing: 2.4, "#9DB4D8")
            b.cylinder(dp * 0.8, radius: 0.5, at: w / 2 + 1.2, 0.5, 0, "#3D5A99", axis: .z)
        case .glasses:
            for x in [-3.2, 3.2] as [Float] {
                b.ring(radius: 2.3, tube: 0.28, at: [x, 0.3, -0.6], axis: .y, ink, rough: 0.4)
                b.cylinder(0.15, radius: 2.1, at: x, 0.3, -0.6, "#BFE3F7", rough: 0.1)
            }
            b.tube([[-0.9, 0.45, -1.5], [0, 0.9, -1.9], [0.9, 0.45, -1.5]], radius: 0.22, ink)
            for (y, z) in [(Float(0.9), Float(1.4)), (Float(1.5), Float(1.9))] {
                b.tube([[-6.3, 0.4, -0.6], [-6.6, y, 0.6], [-5.6, y, z], [5.6, y, z], [6.6, y, 0.6], [6.3, 0.4, -0.6]],
                       radius: 0.22, ink)
            }
        case .waterBottle:
            b.lathe([[0, 0], [3.2, 0], [3.5, 0.6], [3.5, 19], [3.0, 20.5], [2.0, 21.2], [0, 21.2]], at: [0, 3.5, -12],
                    axis: .z, c, rough: 0.35)
            b.lathe([[0, 21], [2.3, 21], [2.3, 24], [0, 24]], at: [0, 3.5, -12], axis: .z, Hex.shade(c, 0.65))
            b.ring(radius: 1.2, tube: 0.25, at: [0, 6.0, 11], axis: .x, Hex.shade(c, 0.65))
        case .smartWatch:
            // The colour is the strap's.
            let band = (dp - 4.5) / 2
            b.box(4, 1.2, 4.5, at: 0, 0.6, 0, "#2D2D2D", r: 1)
            b.box(3.2, 0.05, 3.7, at: 0, 1.21, 0, "#101215", rough: 0.15)
            b.box(2.2, 0.4, band, at: 0, 0.2, 2.25 + band / 2, c, r: 0.15)
            b.box(2.2, 0.4, band, at: 0, 0.2, -2.25 - band / 2, c, r: 0.15)
            b.cylinder(0.5, radius: 0.35, at: 2.2, 0.7, -0.6, metal, axis: .x, metal: true)
        case .analogWatch:
            // Lying flat: a round steel case with a white dial, hour marks and hands, a crown, and a
            // leather strap (the colour) with a buckle and holes.
            let band = (dp - 4.4) / 2
            b.cylinder(1.0, radius: 2.1, at: 0, 0.6, 0, metal, rough: 0.25, metal: true)
            b.cylinder(0.06, radius: 1.8, at: 0, 1.12, 0, "#FAFAF7", rough: 0.4)
            for i in 0..<12 {
                let a = Float(i) / 12 * 2 * .pi
                let long: Float = i % 3 == 0 ? 0.42 : 0.25
                b.box(0.09, 0.03, long, at: 1.45 * sin(a), 1.16, -1.45 * cos(a), "#2B2F36", yaw: -a)
            }
            b.box(0.12, 0.03, 1.0, at: 0.25, 1.19, -0.35, "#2B2F36", yaw: -0.6)
            b.box(0.08, 0.03, 1.45, at: -0.5, 1.21, 0.45, "#2B2F36", yaw: -2.3)
            b.cylinder(0.08, radius: 0.12, at: 0, 1.22, 0, "#2B2F36")
            b.cylinder(0.5, radius: 0.28, at: 2.3, 0.6, 0, metal, axis: .x, rough: 0.3, metal: true)
            b.box(2.0, 0.35, band, at: 0, 0.18, 2.2 + band / 2, c, r: 0.15, rough: 0.8)
            b.box(2.0, 0.35, band, at: 0, 0.18, -2.2 - band / 2, c, r: 0.15, rough: 0.8)
            for k in 0..<4 {
                b.cylinder(0.05, radius: 0.12, at: 0, 0.36, 2.2 + band * 0.35 + Float(k) * 1.0, Hex.shade(c, 0.6))
            }
            let buckleZ = -2.2 - band + 0.6
            b.box(2.4, 0.2, 0.25, at: 0, 0.45, buckleZ - 0.5, metal, r: 0.08, metal: true)
            b.box(2.4, 0.2, 0.25, at: 0, 0.45, buckleZ + 0.5, metal, r: 0.08, metal: true)
            b.box(0.25, 0.2, 1.2, at: -1.1, 0.45, buckleZ, metal, r: 0.08, metal: true)
            b.box(0.25, 0.2, 1.2, at: 1.1, 0.45, buckleZ, metal, r: 0.08, metal: true)
            b.box(0.14, 0.15, 1.1, at: 0, 0.5, buckleZ, metal, r: 0.05, metal: true)
        case .nailClippers:
            // Lever clippers: two jaws, the lever on top, its rivet and a key-ring loop.
            b.box(w, 0.4, dp - 0.6, at: 0, 0.2, 0.3, metal, r: 0.2, rough: 0.3, metal: true)
            b.box(w, 0.4, dp - 0.6, at: 0, 0.65, 0.3, metal, r: 0.2, pitch: -0.08, rough: 0.3, metal: true)
            b.box(w * 0.95, 0.06, 0.5, at: 0, 0.42, -dp / 2 + 0.55, "#7A808A", rough: 0.5)
            b.box(w * 0.85, 0.18, dp * 0.82, at: 0, 1.15, dp * 0.05, metal, r: 0.08, pitch: 0.12, rough: 0.25, metal: true)
            b.cylinder(0.7, radius: 0.22, at: 0, 0.85, -dp / 2 + 1.6, "#9AA0A8", rough: 0.3, metal: true)
            b.ring(radius: 0.55, tube: 0.08, at: [0, 0.2, dp / 2 + 0.3], axis: .y, metal, rough: 0.3)
        case .keys:
            // Three keys on a ring with a leather fob (the colour).
            // The fob hangs off the far side of the ring; the keys fan out towards the viewer.
            let ringAt = SIMD2<Float>(-1.6, -2.4)
            b.ring(radius: 1.1, tube: 0.1, at: [ringAt.x, 0.12, ringAt.y], axis: .y, metal, rough: 0.3)
            b.box(1.8, 0.45, 3.0, at: -2.8, 0.25, -3.6, c, r: 0.5, yaw: 0.4, rough: 0.8)
            b.box(0.9, 0.05, 0.16, at: -2.8, 0.48, -3.6, Hex.shade(c, 0.6), yaw: 0.4)
            let keyColours = ["#C9A86A", "#C7CBD1", "#B08D57"]
            for (i, yaw) in [Float(-0.25), 0.35, 0.95].enumerated() {
                let dir = SIMD2<Float>(sin(yaw), cos(yaw))
                let head = ringAt + dir * 2.0
                let tip = head + dir * 3.6
                let mid = (head + tip) / 2
                let colour = keyColours[i]
                b.box(1.6, 0.22, 1.7, at: head.x, 0.14 + Float(i) * 0.24, head.y, colour, r: 0.45, yaw: yaw, rough: 0.3,
                      metal: true)
                b.box(0.55, 0.18, 3.6, at: mid.x, 0.12 + Float(i) * 0.24, mid.y, colour, r: 0.06, yaw: yaw, rough: 0.3,
                      metal: true)
                for k in 0..<3 {
                    let n = head + dir * (2.0 + Float(k) * 0.7)
                    b.box(0.25, 0.2, 0.3, at: n.x + dir.y * 0.3, 0.12 + Float(i) * 0.24, n.y - dir.x * 0.3, colour,
                          yaw: yaw, rough: 0.3, metal: true)
                }
            }
        case .padlock:
            // A small luggage lock lying flat: its body (the colour), three number wheels, and the
            // steel shackle at the far end.
            let bodyDepth = dp - 2.2
            b.box(w, h, bodyDepth, at: 0, h / 2, dp / 2 - bodyDepth / 2, c, r: 0.45, rough: 0.5)
            for i in 0..<3 {
                let z = dp / 2 - bodyDepth * 0.35 - Float(i) * 0.95 + 0.4
                b.cylinder(w * 0.55, radius: 0.42, at: 0, h - 0.12, z, "#2B2F36", axis: .x, rough: 0.5)
                b.box(0.12, 0.05, 0.3, at: -w * 0.12, h + 0.3, z, "#F2F2F2")
            }
            let shackle: [SIMD3<Float>] = [[-0.9, h / 2, -dp / 2 + 2.3], [-0.9, h / 2, -dp / 2 + 0.9],
                                           [-0.6, h / 2, -dp / 2 + 0.25], [0, h / 2, -dp / 2 + 0.05],
                                           [0.6, h / 2, -dp / 2 + 0.25], [0.9, h / 2, -dp / 2 + 0.9],
                                           [0.9, h / 2, -dp / 2 + 2.3]]
            b.tube(shackle, radius: 0.22, metal, rough: 0.25, metal: true)
            b.box(w * 0.6, 0.05, 0.4, at: 0, h + 0.01, dp / 2 - 0.35, Hex.shade(c, 1.2), r: 0.1)
        case .wirelessCharger:
            // A round magnetic charging pad with its cable coiled beside it, ending in a USB-C plug.
            let wire: Float = 0.2
            let puckX: Float = -3.4
            b.cylinder(0.8, radius: 3.0, at: puckX, 0.4, 0, c, rough: 0.35)
            b.cylinder(0.06, radius: 2.6, at: puckX, 0.82, 0, Hex.shade(c, 0.95), rough: 0.6)
            let ring = (0..<40).map { i -> SIMD3<Float> in
                let a = Float(i) / 40 * 2 * .pi
                return [puckX + 2.15 * cos(a), 0.86, 2.15 * sin(a)]
            }
            b.tube(ring, radius: 0.045, "#D5D9DF", closed: true)
            b.box(1.0, 0.5, 0.7, at: puckX + 3.2, 0.3, 0, c, r: 0.2)
            let loops = coil(centre: [2.0, 0, 0.3], radius: 2.0, wire: wire, loops: 2)
            // Start the coil at its point nearest the pad, so the cable doesn't cross it.
            let first = loops.indices.min { loops[$0].x < loops[$1].x } ?? 0
            let path = Array(loops[first...])
            b.tube([[puckX + 3.7, wire, 0], [puckX + 4.6, wire, 0.2], path[0]], radius: wire, c)
            b.tube(path, radius: wire, c, smooth: false)
            if let end = path.last {
                b.tube([end, [4.5, wire, 2.4]], radius: wire, c)
            }
            b.box(1.6, 0.6, 1.0, at: 5.2, 0.3, 2.4, Hex.shade(c, 0.9), r: 0.25)
            b.box(0.9, 0.3, 0.75, at: 6.3, 0.3, 2.4, metal, r: 0.12, metal: true)

        case .smartThermometer:
            // A soft squircle with an e-paper display showing the temperature.
            b.extrude(squircle(halfWidth: w / 2, halfDepth: dp / 2), thickness: h, bevel: 0.55, plane: .xz, c,
                      smooth: 0, rough: 0.35)
            b.extrude(squircle(halfWidth: w / 2 - 0.75, halfDepth: dp / 2 - 1.0), thickness: 0.06, bevel: 0.02,
                      plane: .xz, at: [0, h - 0.03, -0.25], "#D9DCD4", smooth: 0, rough: 0.9)
            let ink = "#2B2F36"
            sevenSegment(b, 2, at: -0.95, z: -0.3, y: h + 0.04, size: 1.25, ink)
            sevenSegment(b, 1, at: -0.05, z: -0.3, y: h + 0.04, size: 1.25, ink)
            b.cylinder(0.04, radius: 0.18, at: 0.6, h + 0.04, -0.8, ink)
            b.cylinder(0.05, radius: 0.09, at: 0.6, h + 0.05, -0.8, "#D9DCD4")
            b.cylinder(0.04, radius: 0.12, at: 0, h + 0.02, dp / 2 - 0.55, Hex.shade(c, 0.8), rough: 0.3)
        case .shaver:
            // A pocket shaver lying on its side: the body, a metal collar, and the two rotary
            // heads facing the far end (-z), with a button on top and a USB-C port at the back.
            let headLength: Float = 2.4
            let bodyLength = dp - headLength
            b.box(w, h, bodyLength, at: 0, h / 2, dp / 2 - bodyLength / 2, c, r: min(1.5, h / 2), rough: 0.45)
            b.box(w * 0.96, h * 0.94, headLength, at: 0, h / 2, -dp / 2 + headLength / 2, metal, r: min(1.3, h / 2),
                  rough: 0.25, metal: true)
            for x in [-w * 0.23, w * 0.23] {
                b.cylinder(0.35, radius: w * 0.2, at: x, h / 2, -dp / 2 - 0.1, "#9AA0A8", axis: .z, rough: 0.3,
                           metal: true)
                b.cylinder(0.4, radius: w * 0.09, at: x, h / 2, -dp / 2 - 0.15, "#5B6169", axis: .z, rough: 0.4)
            }
            b.cylinder(0.1, radius: 0.45, at: 0, h + 0.02, 0.6, Hex.shade(c, 1.35), rough: 0.3)
            b.box(w * 0.7, 0.04, 0.12, at: 0, h + 0.005, -dp / 2 + headLength + 0.25, Hex.shade(c, 1.25))
            b.box(0.9, 0.3, 0.08, at: 0, h / 2, dp / 2 + 0.01, "#15171B", r: 0.1)
        case .babyChangingMat:
            // Folded up, padded, with a polka-dot print and a strap with a snap round it.
            b.extrude(roundedRectOutline(width: w, height: dp, radius: 1.4), thickness: h, bevel: 0.8, plane: .xz, c,
                      smooth: 0, rough: 0.8)
            b.box(w - 2, 0.05, 0.12, at: 0, h * 0.5, dp / 2 + 0.01, Hex.shade(c, 0.8))
            for x in [-9.5, -5.0, -0.5, 4.0] as [Float] {
                for z in [-5.0, 0, 5.0] as [Float] {
                    b.cylinder(0.04, radius: 0.6, at: x, h + 0.01, z, "#FFFFFF", rough: 0.8)
                }
            }
            b.box(2.2, h + 0.3, dp + 0.3, at: w * 0.32, h / 2, 0, Hex.shade(c, 0.7), r: 0.4, rough: 0.8)
            b.cylinder(0.12, radius: 0.5, at: w * 0.32, h + 0.18, 0, metal, rough: 0.25, metal: true)
        case .smartphone:
            // Face up: the case, the glass screen with a wallpaper and the camera cut-out, and
            // the buttons on its sides.
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.9, rough: 0.5)
            b.box(w - 0.45, 0.05, dp - 0.45, at: 0, h, 0, "#0D0F13", r: 0.75, rough: 0.08)
            b.box(w - 0.75, 0.05, dp - 0.75, at: 0, h + 0.01, 0, "#33466E", r: 0.6, rough: 0.12)
            b.box(w - 0.75, 0.05, (dp - 0.75) * 0.45, at: 0, h + 0.015, (dp - 0.75) * 0.27, "#6D7FB0", r: 0.6,
                  rough: 0.12)
            b.box(1.9, 0.05, 0.55, at: 0, h + 0.03, -dp / 2 + 0.95, "#050608", r: 0.27, rough: 0.1)
            b.box(1.6, 0.05, 0.12, at: 0, h + 0.03, dp / 2 - 0.55, "#C9CDD6", r: 0.06, rough: 0.2)
            b.box(0.12, h * 0.45, 1.6, at: -w / 2 - 0.03, h / 2, -dp * 0.2, Hex.shade(c, 0.85), r: 0.05)
            b.box(0.12, h * 0.45, 1.0, at: -w / 2 - 0.03, h / 2, -dp * 0.06, Hex.shade(c, 0.85), r: 0.05)
            b.box(0.12, h * 0.45, 2.2, at: w / 2 + 0.03, h / 2, -dp * 0.12, Hex.shade(c, 0.85), r: 0.05)
        case .wallet:
            // A folded leather wallet, its stitching round the edge and a card peeking out.
            b.box(8.0, 0.1, 5.4, at: 0.8, h * 0.55, -dp / 2 + 2.3, "#4F86C6", r: 0.05, rough: 0.3)
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.7, rough: 0.8)
            b.box(w * 0.98, 0.04, 0.05, at: 0, h * 0.5, dp / 2 + 0.01, Hex.shade(c, 0.7))
            let thread = Hex.shade(c, 1.45)
            let inset: Float = 0.55
            var stitchX = -w / 2 + inset + 0.3
            while stitchX < w / 2 - inset - 0.3 {
                for edge in [-dp / 2 + inset, dp / 2 - inset] {
                    b.box(0.45, 0.03, 0.09, at: stitchX, h + 0.005, edge, thread, rough: 0.9)
                }
                stitchX += 0.8
            }
            var stitchZ = -dp / 2 + inset + 0.3
            while stitchZ < dp / 2 - inset - 0.3 {
                b.box(0.09, 0.03, 0.45, at: w / 2 - inset, h + 0.005, stitchZ, thread, rough: 0.9)
                stitchZ += 0.8
            }
            b.box(0.5, h * 0.9, dp * 0.9, at: -w / 2 + 0.2, h / 2, 0, Hex.shade(c, 0.85), r: 0.25, rough: 0.8)
        case .microfibreCloth:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.1)
            b.box(w, 0.05, 0.25, at: 0, h, 0, Hex.shade(c, 0.85))
        case .simEjectPaperclip:
            b.cylinder(dp, radius: 0.08, at: -w * 0.3, 0.08, 0, metal, axis: .z, metal: true)
            b.cylinder(dp * 0.7, radius: 0.08, at: w * 0.3, 0.08, dp * 0.15, metal, axis: .z, metal: true)

        case .luggageScale:
            // A hand-held digital scale with its webbing strap and hook laid out beside it.
            let dx: Float = -5.7
            let body: [SIMD2<Float>] = [[-5.5, -2.3], [5.5, -2.3], [6, 0], [5.5, 2.3], [-5.5, 2.3], [-6, 0]]
            b.extrude(body.map { $0 + SIMD2<Float>(dx, 0) }, thickness: 2.8, bevel: 1.1, plane: .xz, c, rough: 0.5)
            b.box(4.2, 0.1, 2.4, at: dx - 1.2, 2.82, 0, "#9FB8A0", r: 0.2, rough: 0.2)
            b.box(3.6, 0.12, 1.8, at: dx - 1.2, 2.85, 0, "#2E3B2F", r: 0.15, rough: 0.2)
            b.cylinder(0.2, radius: 0.6, at: dx + 3, 2.85, 0, "#F59E6C")
            let webbing: [SIMD3<Float>] = [[6, 0.3, 0], [9, 0.3, -1.6], [14, 0.3, -1.7], [16.5, 0.3, 0], [14, 0.3, 1.7],
                                           [9, 0.3, 1.6]]
            b.strap(webbing.map { $0 + SIMD3<Float>(dx, 0, 0) }, halfN: 1.25, halfB: 0.12, facing: [0, 1, 0], "#1E2430",
                    closed: true)
            b.box(1.2, 0.8, 3.2, at: dx + 16.8, 0.4, 0, metal, r: 0.2, metal: true)

        case .coatHanger:
            // Lying flat: the shoulders, the bar and the metal hook.
            let shoulders: [SIMD3<Float>] = [[-20.6, 0.6, 9.4], [-14, 0.6, 4.6], [-7, 0.6, -1.4], [-2, 0.6, -4.2],
                                             [0, 0.6, -4.6], [2, 0.6, -4.2], [7, 0.6, -1.4], [14, 0.6, 4.6],
                                             [20.6, 0.6, 9.4]]
            b.strap(shoulders, halfN: 0.95, halfB: 0.6, facing: [0, 1, 0], c, rough: 0.4)
            b.tube([[-20.6, 0.45, 9.6], [20.6, 0.45, 9.6]], radius: 0.45, c, smooth: false, rough: 0.4)
            b.cylinder(1.2, radius: 0.9, at: 0, 0.6, -4.8, c, rough: 0.4)
            b.tube([[0, 0.3, -5.2], [0, 0.3, -7.4], [0.3, 0.3, -9.0], [1.5, 0.3, -10.2], [3.0, 0.3, -10.1], [3.7, 0.3, -9.0],
                    [3.4, 0.3, -7.9]], radius: 0.24, metal, rough: 0.3, metal: true)
        case .sunglasses:
            // Folded, lying on their lenses' backs: dark lenses, the frame in its colour.
            let lens: [SIMD2<Float>] = [[-2.7, -1.6], [2.7, -1.9], [2.9, -0.4], [2.3, 1.7], [0.4, 2.1], [-2.2, 1.8],
                                        [-2.9, 0.2]]
            for sx in [-1, 1] as [Float] {
                var outline = lens.map { SIMD2<Float>($0.x * sx + sx * 3.4, $0.y - 0.4) }
                if sx < 0 { outline.reverse() }
                b.extrude(outline, thickness: 0.2, bevel: 0.05, plane: .xz, at: [0, 0.2, 0], "#2A2E35", rough: 0.1)
                let rim = MeshKit.rounded(outline, iterations: 2).map { SIMD3<Float>($0.x, 0.32, $0.y) }
                b.tube(rim, radius: 0.3, c, closed: true, smooth: false, rough: 0.4)
            }
            b.tube([[-0.9, 0.5, -1.9], [0, 0.9, -2.2], [0.9, 0.5, -1.9]], radius: 0.26, c, rough: 0.4)
            for (y, z) in [(Float(0.95), Float(1.6)), (Float(1.6), Float(2.1))] {
                b.tube([[-6.4, 0.45, -1.4], [-6.7, y, 0.4], [-5.6, y, z], [5.6, y, z], [6.7, y, 0.4], [6.4, 0.45, -1.4]],
                       radius: 0.26, c, rough: 0.4)
            }

        // MARK: Toiletries and health (more)
        case .bodyLotion:
            // A pump bottle lying down, with a label band.
            let start = SIMD3<Float>(0, 3.0, -11.2)
            b.lathe([[0, 0], [2.7, 0], [2.95, 0.5], [3.0, 1.2], [3.0, 13.4], [2.6, 14.6], [1.6, 15.2], [1.3, 15.4],
                     [1.3, 16.4], [0, 16.4]], at: start, axis: .z, c, rough: 0.4)
            b.lathe([[3.03, 3], [3.03, 10.4]], at: start, axis: .z, "#FFFFFF", caps: false)
            b.lathe([[3.06, 5.4], [3.06, 6.0]], at: start, axis: .z, Hex.shade(c, 0.7), caps: false)
            b.lathe([[0, 16.2], [1.55, 16.2], [1.55, 17.8], [0.6, 17.9], [0, 17.9]], at: start, axis: .z, "#FFFFFF",
                    rough: 0.4)
            b.lathe([[0, 17.8], [0.45, 17.8], [0.45, 19.6], [0, 19.6]], at: start, axis: .z, "#FFFFFF", rough: 0.4)
            b.box(1.6, 1.7, 2.6, at: 0, 3.0, 8.9, "#FFFFFF", r: 0.4)
            b.box(0.7, 0.7, 1.4, at: 0, 3.7, 10.4, "#FFFFFF", r: 0.25)
        case .sunscreen:
            // A squeeze tube lying down: crimped end, flip cap, and a little sun.
            let zs: [Float] = (0..<24).map { -9 + 14.6 * Float($0) / 23 }
            let across = zs.map { interp($0, [-9, -7, -3, 2, 4.6, 5.6], [2.8, 2.75, 2.6, 2.2, 1.7, 1.5]) }
            let up = zs.map { interp($0, [-9, -8.4, -6, -2, 2, 4.6, 5.6], [0.2, 0.6, 1.25, 1.5, 1.55, 1.55, 1.5]) }
            let path = zs.indices.map { SIMD3<Float>(0, max(up[$0], 0.2), zs[$0]) }
            b.loft(path, across: across, up: up, c, rough: 0.45)
            b.box(5.8, 0.35, 1.1, at: 0, 0.25, -9.1, Hex.shade(c, 0.85), r: 0.12)
            b.lathe([[0, 0], [1.75, 0], [1.8, 0.3], [1.8, 3.2], [1.6, 3.5], [0, 3.5]], at: [0, 1.55, 5.4], axis: .z,
                    "#FFFFFF", rough: 0.4)
            let sun = "#FFE066"
            b.cylinder(0.05, radius: 1.0, at: 0, 3.05, -2.5, sun)
            for k in 0..<8 {
                let a = Float(k) * .pi / 4
                b.box(0.75, 0.05, 0.22, at: cos(a) * 1.55, 3.02, -2.5 + sin(a) * 1.55, sun, yaw: -a)
            }
        case .towel:
            // Folded in three, with stripes near one end.
            let layer = h / 3
            let outline: [SIMD2<Float>] = [[-w / 2, -dp / 2], [w / 2, -dp / 2], [w / 2, dp / 2], [-w / 2, dp / 2]]
            for k in 0..<3 {
                let sc: Float = 1 - 0.012 * Float(k)
                b.extrude(outline.map { $0 * sc }, thickness: layer, bevel: layer * 0.48, plane: .xz,
                          at: [0, Float(k) * layer * 0.97, 0], Hex.shade(c, 1 - 0.04 * Double(2 - k)), rough: 0.95)
            }
            let stripes: [(Float, String)] = [(dp / 2 - 3.2, "#FFFFFF"), (dp / 2 - 4.6, Hex.shade(c, 0.7)),
                                              (dp / 2 - 6.0, "#FFFFFF")]
            for (z, colour) in stripes { b.box(w - 2.6, 0.12, 0.8, at: 0, h * 0.98, z, colour) }
        case .pills:
            // A blister strip of ten, under clear bubbles.
            b.box(w, 0.15, dp, at: 0, 0.075, 0, "#D9DEE5", r: 0.05, rough: 0.35, metal: true)
            b.box(w, 0.02, 0.08, at: 0, 0.16, 0, "#9AA3AE")
            for i in 0..<5 {
                for j in 0..<2 {
                    let x: Float = -3.8 + Float(i) * 1.9, z: Float = -1.25 + Float(j) * 2.5
                    b.cylinder(0.35, radius: 0.55, at: x, 0.33, z, c, rough: 0.5)
                    b.clearBox(1.45, 0.75, 1.45, at: x, 0.45, z, "#E8F0F8", opacity: 0.35, r: 0.36)
                }
            }
        case .throatLozenges:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.3)
            b.box(w + 0.05, 0.05, 1.6, at: 0, h + 0.01, -1.8, "#FFFFFF")
            for x in [-2.6, 0, 2.6] as [Float] {
                b.cylinder(0.12, radius: 0.95, at: x, h + 0.06, 1.0, "#FFD166")
                b.cylinder(0.14, radius: 0.5, at: x, h + 0.08, 1.0, "#FFE9A8")
            }

        // MARK: Documents
        case .passport:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.4)
            b.cylinder(0.05, radius: 1.7, at: 0, h, -dp * 0.06, "#E9C46A", rough: 0.3, metal: true)
            b.box(w * 0.5, 0.05, 0.3, at: 0, h, dp * 0.3, "#E9C46A", rough: 0.3, metal: true)
        case .vaccinationPapers:
            b.box(w, h, dp, at: 0, h / 2, 0, c)
            b.box(w, 0.05, dp * 0.12, at: 0, h, -dp / 2 + dp * 0.06, "#F2B84B")
            b.lines(count: 7, width: w * 0.8, top: h + 0.02, fromZ: -dp / 2 + dp * 0.2, spacing: dp * 0.1, "#B8A27A")
        case .hotelBooking:
            b.box(w, h, dp, at: 0, h / 2, 0, c)
            b.box(w, 0.05, dp * 0.1, at: 0, h, -dp / 2 + dp * 0.05, "#6FB7E9")
            b.lines(count: 9, width: w * 0.8, top: h + 0.02, fromZ: -dp / 2 + dp * 0.18, spacing: dp * 0.08, "#A8B3C2")
        case .otherDocument:
            b.box(w, h, dp, at: 0, h / 2, 0, c)
            b.lines(count: 10, width: w * 0.8, top: h + 0.02, fromZ: -dp / 2 + dp * 0.12, spacing: dp * 0.08, "#A8B3C2")

        case .foreignCurrency:
            // Three banknotes fanned out, held by a paper band, and a few coins.
            let notes: [(colour: String, yaw: Float, x: Float, z: Float)] = [("#A9C8EE", 0.18, -1.8, -0.4),
                                                                              ("#F2C6A0", 0.08, -1.2, 0.2),
                                                                              ("#B5D6A7", -0.04, -0.6, 0.5)]
            for (k, n) in notes.enumerated() {
                let y: Float = 0.06 + Float(k) * 0.14
                b.box(15, 0.12, 7, at: n.x, y, n.z, n.colour, yaw: n.yaw)
                b.box(13.4, 0.13, 5.4, at: n.x, y + 0.005, n.z, Hex.mix(n.colour, "#FFFFFF", 0.35), yaw: n.yaw)
                b.cylinder(0.14, radius: 1.2, at: n.x + 3.6 * cos(n.yaw), y + 0.02, n.z - 3.6 * sin(n.yaw),
                           Hex.shade(n.colour, 0.8))
            }
            b.box(1.8, 0.6, 7.4, at: -4.2, 0.32, 0.4, "#FFFFFF", yaw: -0.04)
            let coins: [SIMD2<Float>] = [[6.8, -2.4], [7.0, 1.6], [5.2, 3.2]]
            for (k, p) in coins.enumerated() {
                b.cylinder(0.22, radius: 1.25, at: p.x, 0.12, p.y, k == 1 ? "#C0C4CA" : "#D4AF37", rough: 0.3, metal: true)
            }

        case .other:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: min(w, h, dp) * 0.2)
            b.box(w * 1.01, h * 1.01, min(2, dp * 0.15), at: 0, h / 2, 0, Hex.shade(c, 0.8), r: 0.3)
        }
        return b.finish()
    }

    // MARK: Parts

    // MARK: Bigger models

    /// A suitcase lying open like a book: the base half on the left with compression straps,
    /// the lid half on the right with a zipped mesh divider; wheels at the bottom end, the
    /// carry handle at the top end. Footprint: (2 × width + 1.5) × height; as tall as half the depth.
    /// The lid hangs from a hinge along the spine (a child entity named "lid", at x = 0 on top of the
    /// shells), so the 3D view can swing it over to close the suitcase.
    static func openSuitcase(_ b: Builder, width w: Float, depth: Float, height h: Float, colour c: String) {
        let half = depth / 2
        let lining = "#2E3A4F"
        let base = -(w / 2 + 0.75), lidX = w / 2 + 0.75
        let corner = min(3, half / 3)
        b.box(w, half, h, at: base, half / 2, 0, c, r: corner)
        b.box(w - 2.6, 0.3, h - 2.6, at: base, half + 0.05, 0, lining, r: 0.8)
        for a in [0.55, -0.55] as [Float] {
            b.box(3, 0.5, h * 0.9, at: base, half + 0.45, 0, "#8A8F98", r: 0.2, yaw: a)
        }
        b.box(4, 0.9, 2.2, at: base, half + 0.75, 0, "#3B3F4A", r: 0.3)
        for x in [base - w / 2 + 3.5, base + w / 2 - 3.5] {
            b.cylinder(1.8, radius: 2, at: x, 2, h / 2 + 1, "#2F3542", axis: .x)
        }
        b.tube([[base - 6, half * 0.5, -h / 2 - 0.3], [base - 5, half * 0.5, -h / 2 - 3], [base + 5, half * 0.5, -h / 2 - 3],
                [base + 6, half * 0.5, -h / 2 - 0.3]], radius: 0.8, "#3B3F4A")
        b.box(1.6, half * 0.6, h - 6, at: 0, half * 0.3, 0, Hex.shade(c, 0.7), r: 0.3)

        // The lid, built relative to the hinge.
        let lid = Builder()
        lid.box(w, half, h, at: lidX, -half / 2, 0, c, r: corner)
        lid.box(w - 2.6, 0.3, h - 2.6, at: lidX, 0.05, 0, lining, r: 0.8)
        lid.box(w - 6, 0.4, h - 8, at: lidX, 0.35, 0, "#5E6B80", r: 0.5)
        let zipZ = -(h - 8) / 2
        lid.tube([[lidX - (w - 6) / 2, 0.65, zipZ], [lidX + (w - 6) / 2, 0.65, zipZ]], radius: 0.35, "#C7CBD1",
                 smooth: false)
        lid.box(1, 0.6, 2.4, at: lidX + w * 0.25, 0.8, zipZ + 1.2, metal, r: 0.2, metal: true)
        b.attach(lid, pivotNamed: "lid", at: [0, half, 0])
    }

    /// A soft-structured duffel in the style of a carry-all weekender: a leather base, leather
    /// handles joined by a wrap, a front zip pocket, a top zip, D-rings with a padded shoulder
    /// strap, and a luggage pass-through band on the back.
    static func weekender(_ b: Builder, width w: Float, depth dp: Float, height h: Float, colour c: String) {
        let leather = "#8A5A3C", zip = "#2B2F36"
        let hw = w / 2, hd = dp / 2
        let body: [SIMD2<Float>] = [[-hw, 0], [hw, 0], [hw, 3], [hw - 0.8, h - 6], [hw - 2.5, h - 1.4], [hw - 6, h],
                                    [-(hw - 6), h], [-(hw - 2.5), h - 1.4], [-(hw - 0.8), h - 6], [-hw, 3]]
        b.extrude(body, thickness: dp, bevel: 5, plane: .xy, c, rough: 0.75)
        b.extrude([[-hw - 0.3, 0], [hw + 0.3, 0], [hw + 0.3, 4.6], [-hw - 0.3, 4.6]], thickness: dp + 0.4, bevel: 1.4,
                  plane: .xy, leather, smooth: 1, rough: 0.5)
        // Front pocket.
        let pocketTop = h * 0.65
        b.extrude([[-(hw - 5), 5.5], [hw - 5, 5.5], [hw - 5, pocketTop], [-(hw - 5), pocketTop]], thickness: 1.0,
                  bevel: 0.4, plane: .xy, at: [0, 0, hd - 0.3], Hex.shade(c, 0.92), smooth: 1, rough: 0.75)
        b.tube([[-(hw - 6), pocketTop - 0.4, hd + 0.3], [hw - 6, pocketTop - 0.4, hd + 0.3]], radius: 0.3, zip,
               smooth: false)
        b.box(1.6, 3.2, 0.6, at: hw * 0.52, pocketTop - 2.2, hd + 0.6, leather, r: 0.3, rough: 0.5)
        // Top zip.
        b.tube([[-(hw - 6), h + 0.25, 0], [hw - 6, h + 0.25, 0]], radius: 0.4, zip, smooth: false)
        b.box(1.4, 0.8, 3.2, at: hw * 0.48, h + 0.7, 1.4, leather, r: 0.3, rough: 0.5)
        // Handles, joined over the top by a wrap.
        for side in [-1, 1] as [Float] {
            let handle: [SIMD3<Float>] = [[-9, h - 1.6, side * (hd - 4.2)], [-8.6, h + 3, side * (hd - 5.8)],
                                          [-5.4, h + 8.4, side * (hd - 9.2)], [0, h + 10.2, side * (hd - 10.6)],
                                          [5.4, h + 8.4, side * (hd - 9.2)], [8.6, h + 3, side * (hd - 5.8)],
                                          [9, h - 1.6, side * (hd - 4.2)]]
            b.strap(handle, halfN: 1.3, halfB: 0.3, facing: [0, 0, 1], leather, rough: 0.5)
            for x in [-9, 9] as [Float] { b.box(3.2, 4, 0.7, at: x, h - 1.4, side * (hd - 4), leather, r: 0.3, rough: 0.5) }
        }
        b.box(6, 2.6, 6.4, at: 0, h + 10.2, 0, leather, r: 1, rough: 0.5)
        // D-rings and the shoulder strap with its pad.
        for sx in [-1, 1] as [Float] {
            b.ring(radius: 1.6, tube: 0.3, at: [sx * (hw + 0.8), h - 6, 0], axis: .z, "#5A5E66", rough: 0.3, metal: true)
        }
        let strap: [SIMD3<Float>] = [[-(hw + 0.8), h - 5.4, -0.4], [-(hw + 2.2), h + 2, -1.5], [-(hw - 3), h + 12, -3],
                                     [-10, h + 17, -4], [0, h + 17.6, -4], [10, h + 17, -4], [hw - 3, h + 12, -3],
                                     [hw + 2.2, h + 2, -1.5], [hw + 0.8, h - 5.4, -0.4]]
        b.strap(strap, halfN: 1.6, halfB: 0.22, facing: [0, 0, 1], Hex.shade(c, 0.72))
        b.box(10, 0.9, 4, at: 0, h + 17.9, -4, leather, r: 0.4, rough: 0.5)
        // Pass-through band on the back.
        b.extrude([[-12, 8], [12, 8], [12, h * 0.73], [-12, h * 0.73]], thickness: 0.8, bevel: 0.3, plane: .xy,
                  at: [0, 0, -hd + 0.2], Hex.shade(c, 0.85), smooth: 1)
    }

    /// A padded protective bag for the travel pram: zipped round the top and down the ends,
    /// webbing handles with a wrap, and a pram on the front.
    static func pramBag(_ b: Builder, width w: Float, depth dp: Float, height h: Float, colour c: String) {
        let hw = w / 2, zip = "#2B2F36"
        let body: [SIMD2<Float>] = [[-hw, 0], [hw, 0], [hw + 0.5, 8], [hw + 0.6, h - 8], [hw - 0.5, h - 2], [hw - 4, h],
                                    [-(hw - 4), h], [-(hw - 0.5), h - 2], [-(hw + 0.6), h - 8], [-(hw + 0.5), 8]]
        b.extrude(body, thickness: dp, bevel: 7, plane: .xy, c, rough: 0.8)
        b.tube([[-(hw + 0.6), 8, 0], [-(hw + 0.8), h - 8, 0], [-(hw - 1.6), h - 1.4, 0], [-(hw - 8), h + 0.25, 0],
                [hw - 8, h + 0.25, 0], [hw - 1.6, h - 1.4, 0], [hw + 0.8, h - 8, 0], [hw + 0.6, 8, 0]], radius: 0.35, zip)
        b.box(1.2, 3, 0.8, at: -(hw - 8), h - 0.4, 0.5, zip, r: 0.3)
        let webbing = Hex.shade(c, 0.62)
        for side in [-1, 1] as [Float] {
            b.strap([[-8, h - 1.2, side * 5.5], [-7, h + 4, side * 3.5], [0, h + 7, side * 2.2], [7, h + 4, side * 3.5],
                     [8, h - 1.2, side * 5.5]], halfN: 1.5, halfB: 0.25, facing: [0, 0, 1], webbing)
        }
        b.box(5, 2.4, 5.2, at: 0, h + 7, 0, webbing, r: 0.8)
        pramSymbol(b, centreY: h / 2, z: dp / 2 + 0.05, scale: min(1.15, (w - 14) / 26))
    }

    /// A white pram (a bassinet with its hood up) on the front of the pram bag.
    static func pramSymbol(_ b: Builder, centreY: Float, z: Float, scale k: Float) {
        let white = "#FFFFFF"
        func at(_ x: Float, _ y: Float) -> SIMD2<Float> { [x * k, (y - 23) * k + centreY] }
        var bowl: [SIMD2<Float>] = [at(-10, 25.4)]
        for i in 0..<14 {
            let a = Float.pi + 0.05 + Float(i) / 13 * (Float.pi - 0.1)
            bowl.append(at(-0.4 + 9.6 * cos(a), 25.4 + 7.4 * sin(a)))
        }
        bowl.append(at(9.2, 25.4))
        b.extrude(bowl, thickness: 0.6, bevel: 0.2, plane: .xy, at: [0, 0, z], white, smooth: 1)
        var hood: [SIMD2<Float>] = [at(-0.6, 26.6)]
        for i in 0..<10 {
            let a = Float.pi / 2 + Float(i) / 9 * (Float.pi / 2)
            hood.append(at(-0.6 + 9 * cos(a), 26.6 + 9 * sin(a)))
        }
        b.extrude(hood, thickness: 0.6, bevel: 0.2, plane: .xy, at: [0, 0, z], white, smooth: 1)
        let handle: [SIMD2<Float>] = [at(8.6, 25), at(12.4, 30.4), at(15.4, 30.6)]
        b.tube(handle.map { SIMD3<Float>($0.x, $0.y, z + 0.2) }, radius: 0.55 * k, white, smooth: false)
        for x in [-6, 6] as [Float] {
            let hub = at(x, 12.6), axle = at(x * 0.6, 18.2)
            b.ring(radius: 2.8 * k, tube: 0.55 * k, at: [hub.x, hub.y, z + 0.2], axis: .z, white)
            b.tube([[hub.x, hub.y, z + 0.2], [axle.x, axle.y, z + 0.2]], radius: 0.35 * k, white, smooth: false)
        }
    }

    /// A jacket (zip, stand collar, welt pockets) or a coat (lapels, double row of buttons,
    /// belt), laid flat with the sleeves angled down.
    static func outerwear(_ b: Builder, coat: Bool, colour c: String) {
        let t: Float = coat ? 3.2 : 2.6
        // Literal outlines in if/else rather than a ternary, which is slow to type-check.
        let shape: [SIMD2<Float>]
        if coat {
            shape = [[0, 35], [15.5, 34.5], [14, -10], [19, 6.5], [25, 3.5], [15, -32.5], [5.5, -34.5], [0, -32.8],
                     [-5.5, -34.5], [-15, -32.5], [-25, 3.5], [-19, 6.5], [-14, -10], [-15.5, 34.5]]
        } else {
            shape = [[0, 26], [14, 25.5], [13.6, -10], [18.5, 2.5], [24.5, -0.5], [14.5, -23.5], [5.5, -25.5], [0, -23.8],
                     [-5.5, -25.5], [-14.5, -23.5], [-24.5, -0.5], [-18.5, 2.5], [-13.6, -10], [-14, 25.5]]
        }
        b.extrude(shape, thickness: t, bevel: 1.2, plane: .xz, c)
        let hem: Float = coat ? 34.5 : 25.5
        let cuff: [SIMD2<Float>]
        if coat {
            cuff = [[19, 6.5], [25, 3.5], [24, 1.2], [18.2, 4.2]]
        } else {
            cuff = [[18.5, 2.5], [24.5, -0.5], [23.4, -2.8], [17.6, 0.2]]
        }
        for side in [-1, 1] as [Float] {
            b.extrude(cuff.map { SIMD2<Float>($0.x * side, $0.y) }, thickness: t + 0.3, bevel: 0.5, plane: .xz,
                      Hex.shade(c, 0.8), smooth: 1)
        }
        b.extrude([[-14, hem], [14, hem], [14, hem - 2.6], [-14, hem - 2.6]], thickness: t + 0.3, bevel: 0.6,
                  plane: .xz, Hex.shade(c, 0.85), smooth: 1)
        if coat {
            for side in [-1, 1] as [Float] {
                let lapel: [SIMD2<Float>] = [[0, -31], [side * -5.5, -34.5], [side * -11.5, -29.5], [side * -4.5, -14]]
                b.extrude(lapel, thickness: t + 0.8, bevel: 0.6, plane: .xz, Hex.shade(c, 0.88), smooth: 1)
                for z in [-12, -3, 6, 15] as [Float] {
                    b.cylinder(0.4, radius: 0.9, at: side * 4.5, t + 0.2, z, Hex.shade(c, 0.55))
                }
            }
            b.box(29, 0.6, 3.4, at: 0, t + 0.2, 1, Hex.shade(c, 0.8), r: 0.3)
            b.box(3.4, 0.9, 4.2, at: 0, t + 0.5, 1, "#C9A227", r: 0.4, rough: 0.3, metal: true)
        } else {
            let collar: [SIMD2<Float>] = [[-5.5, -25.5], [0, -23.8], [5.5, -25.5], [6.8, -22.4], [0, -20.6], [-6.8, -22.4]]
            b.extrude(collar, thickness: t + 0.9, bevel: 0.6, plane: .xz, Hex.shade(c, 0.85), smooth: 1)
            b.box(1.8, 0.2, 46, at: 0, t + 0.1, 2.5, Hex.shade(c, 0.9))
            b.tube([[0, t + 0.3, -21], [0, t + 0.3, 25]], radius: 0.35, "#4A4A4A", smooth: false)
            b.box(0.9, 0.5, 2.4, at: 0.9, t + 0.5, -19.5, metal, r: 0.2, metal: true)
            for side in [-1, 1] as [Float] {
                b.box(7, 0.5, 0.9, at: side * 8, t + 0.2, 9, Hex.shade(c, 0.72), r: 0.2, yaw: -side * 0.5)
            }
        }
    }

    /// A lightweight travel pram, unfolded, seen side on: aluminium frame on double wheels,
    /// a hammock seat and backrest, footrest, under-seat basket, foam handlebar and a hood.
    /// It faces +x. Footprint about 82 × 44 cm, about a metre tall.
    static func travelPram(_ b: Builder, canopy c: String) {
        let frame = "#D7DADF", fabric = "#3B3F4A", tyre = "#222222"
        for sz in [-16, 16] as [Float] {
            for x in [-30, 30] as [Float] {
                for dz in [-1.7, 1.7] as [Float] {
                    b.ring(radius: 6.2, tube: 1.3, at: [x, 7.5, sz + dz], axis: .z, tyre, rough: 0.9)
                }
                b.cylinder(3.6, radius: 2.4, at: x, 7.5, sz, frame, axis: .z, rough: 0.35, metal: true)
            }
            b.tube([[30, 7.5, sz], [26, 15, sz], [22, 22, sz], [15, 36, sz], [9, 49, sz]], radius: 1.1, frame,
                   rough: 0.35, metal: true)
            b.tube([[-30, 7.5, sz], [-24, 18, sz], [-17, 30, sz], [-5, 47, sz]], radius: 1.1, frame, rough: 0.35, metal: true)
            b.tube([[-5, 47, sz], [-9, 57, sz], [-13, 67, sz], [-18, 80, sz], [-22, 90, sz], [-25, 97, sz]], radius: 1.1,
                   frame, rough: 0.35, metal: true)
            b.tube([[9, 49, sz], [-5, 47, sz]], radius: 0.9, frame, smooth: false, rough: 0.35, metal: true)
        }
        b.tube([[-25, 97, -16], [-26, 99, -12], [-26, 99.5, 0], [-26, 99, 12], [-25, 97, 16]], radius: 1.1, frame,
               rough: 0.35, metal: true)
        b.tube([[-26, 99.4, -10], [-26, 99.6, 10]], radius: 1.7, tyre, smooth: false, rough: 0.9)
        b.tube([[22, 22, -16], [22, 22, 16]], radius: 0.8, frame, smooth: false, rough: 0.35, metal: true)
        b.tube([[-17, 30, -16], [-17, 30, 16]], radius: 0.8, frame, smooth: false, rough: 0.35, metal: true)
        b.box(18, 3, 31, at: 2, 51, 0, fabric, r: 1.2, roll: 0.06)
        b.box(3, 26, 31, at: -8.5, 61, 0, fabric, r: 1.2, roll: 0.38)
        b.box(2, 13.5, 26, at: 16.5, 46, 0, fabric, r: 0.8, roll: 0.52)
        b.box(26, 8, 28, at: 1, 28.5, 0, fabric, r: 2)
        // The hood: a crescent seen from the side, as wide as the seat.
        var hood: [SIMD2<Float>] = []
        let angles = stride(from: Float(25), through: 185, by: 8).map { $0 * .pi / 180 }
        for a in angles { hood.append([-8 + 19 * cos(a), 64 + 19 * sin(a)]) }
        for a in angles.reversed() { hood.append([-8 + 16 * cos(a), 64 + 16 * sin(a)]) }
        b.extrude(hood, thickness: 34, bevel: 1.2, plane: .xy, c, smooth: 1)
    }

    /// A symmetric outline from its right half (x ≥ 0), drawn from the top centre round to the bottom centre.
    static func mirrored(_ half: [SIMD2<Float>]) -> [SIMD2<Float>] {
        half + half.reversed().map { SIMD2<Float>(-$0.x, $0.y) }
    }

    /// A rounded rectangle centred on the origin, with each corner a quarter circle.
    static func roundedRectOutline(width: Float, height: Float, radius: Float, segments: Int = 6) -> [SIMD2<Float>] {
        let r = min(radius, width / 2, height / 2)
        let cx = width / 2 - r, cy = height / 2 - r
        var out: [SIMD2<Float>] = []
        let corners: [(SIMD2<Float>, Float)] = [(SIMD2<Float>(cx, cy), 0), (SIMD2<Float>(-cx, cy), Float.pi / 2),
                                                (SIMD2<Float>(-cx, -cy), Float.pi), (SIMD2<Float>(cx, -cy), Float.pi * 1.5)]
        for (corner, start) in corners {
            for i in 0...segments {
                let a = start + Float(i) / Float(segments) * .pi / 2
                out.append(corner + SIMD2<Float>(cos(a), sin(a)) * r)
            }
        }
        return out
    }

    /// A squircle (superellipse) centred on the origin.
    static func squircle(halfWidth a: Float, halfDepth b: Float, exponent n: Float = 4, points: Int = 64)
        -> [SIMD2<Float>] {
        (0..<points).map { i in
            let t = Float(i) / Float(points) * 2 * .pi
            let c = cos(t), s = sin(t)
            let x = a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
            let y = b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
            return SIMD2<Float>(x, y)
        }
    }

    /// A seven-segment digit lying on the table at height `y`, centred at (x, z), `size` cm tall.
    static func sevenSegment(_ b: Builder, _ digit: Int, at x: Float, z: Float, y: Float, size: Float, _ colour: String) {
        // Segments a (top) b c d e f g (middle), lit for each digit.
        let lit: [[Bool]] = [
            [true, true, true, true, true, true, false], [false, true, true, false, false, false, false],
            [true, true, false, true, true, false, true], [true, true, true, true, false, false, true],
            [false, true, true, false, false, true, true], [true, false, true, true, false, true, true],
            [true, false, true, true, true, true, true], [true, true, true, false, false, false, false],
            [true, true, true, true, true, true, true], [true, true, true, true, false, true, true],
        ]
        let on = lit[max(0, min(9, digit))]
        let wd = size * 0.55, hd = size, t = size * 0.13
        let across: [(Int, Float)] = [(0, -hd / 2), (6, 0), (3, hd / 2)]
        for (i, dz) in across where on[i] { b.box(wd, 0.03, t, at: x, y, z + dz, colour) }
        let down: [(Int, Float, Float)] = [(5, -wd / 2, -hd / 4), (1, wd / 2, -hd / 4), (4, -wd / 2, hd / 4),
                                           (2, wd / 2, hd / 4)]
        for (i, dx, dz) in down where on[i] { b.box(t, 0.03, hd / 2, at: x + dx, y, z + dz, colour) }
    }

    /// A five-pointed star outline.
    static func star(centre c: SIMD2<Float>, outer: Float, inner: Float) -> [SIMD2<Float>] {
        (0..<10).map { i in
            let a = -Float.pi / 2 + Float(i) * .pi / 5
            let r = i % 2 == 0 ? outer : inner
            return c + SIMD2<Float>(cos(a) * r, sin(a) * r)
        }
    }

    /// A loosely coiled cable lying on the table.
    static func coil(centre c: SIMD3<Float>, radius r: Float, wire: Float, loops: Int = 3) -> [SIMD3<Float>] {
        let n = loops * 24
        return (0...n).map { i in
            let f = Float(i) / Float(n)
            let a = f * Float(loops) * 2 * .pi
            let rr = r * (1 + 0.07 * sin(a * 0.5))
            let y = wire + 0.25 * wire * f * Float(loops)
            return c + SIMD3<Float>(rr * cos(a) + 0.4 * sin(a / 3), y, rr * sin(a))
        }
    }

    /// A slim moulded plug (no charger block) on the end of a cable: from the cable end `p` (cm),
    /// a strain relief along +x, the head, then the pins.
    static func mouldedPlug(_ b: Builder, _ plug: PlugType?, at p: SIMD3<Float>, colour c: String) {
        b.lathe([[0.42, 0], [0.55, 0.6], [0.72, 1.3], [0.8, 1.6], [0, 1.6]], at: p, axis: .x, c, rough: 0.5)
        b.box(2.4, 1.8, 3.0, at: p.x + 2.8, p.y, p.z, c, r: 0.7, rough: 0.5)
        plugPins(b, plug, at: p.x + 4.0, y: p.y, z: p.z)
    }

    /// An IEC C7 ("figure 8") connector facing -x, lying on the table, its strain relief starting at `p` (cm).
    static func figureEight(_ b: Builder, at p: SIMD3<Float>, colour c: String) {
        b.lathe([[0, 0], [0.8, 0], [0.72, 0.3], [0.55, 1.0], [0.4, 1.6]], at: [p.x, 0.72, p.z], axis: .x, c, rough: 0.5)
        // The face: two round lobes, side by side (z), seen end on.
        var outline: [SIMD2<Float>] = []
        for i in 0..<12 {
            let a = -Float.pi * 0.62 + Float(i) / 11 * Float.pi * 1.24
            outline.append([0.6 + 0.66 * cos(a), 0.72 + 0.66 * sin(a)])
        }
        for i in 0..<12 {
            let a = Float.pi * 0.38 + Float(i) / 11 * Float.pi * 1.24
            outline.append([-0.6 + 0.66 * cos(a), 0.72 + 0.66 * sin(a)])
        }
        b.extrude(outline, thickness: 2.6, bevel: 0.25, plane: .zy, at: [p.x - 1.4, 0, p.z], c, smooth: 1, rough: 0.5)
        for dz in [-0.6, 0.6] as [Float] {
            b.cylinder(0.1, radius: 0.26, at: p.x - 2.72, 0.72, p.z + dz, "#111111", axis: .x)
        }
    }

    // MARK: Shoes

    /// Linear interpolation in a table (xs ascending), clamped at the ends.
    nonisolated static func interp(_ x: Float, _ xs: [Float], _ ys: [Float]) -> Float {
        guard let first = xs.first, let last = xs.last, xs.count == ys.count else { return ys.first ?? 0 }
        if x <= first { return ys[0] }
        if x >= last { return ys[ys.count - 1] }
        for i in 1..<xs.count where x <= xs[i] {
            let t = (x - xs[i - 1]) / max(xs[i] - xs[i - 1], 1e-6)
            return ys[i - 1] + (ys[i] - ys[i - 1]) * t
        }
        return ys[ys.count - 1]
    }

    /// A shoe's upper from toe (z = -14) to heel (z = 14), at full size: z, the top's height,
    /// half the width, and how far the middle sits to the side.
    static let shoeProfile: [SIMD4<Float>] = [[-14.0, 3.2, 1.4, 0.3], [-13.2, 3.9, 3.2, 0.25], [-11.5, 4.6, 4.15, 0.2],
                                              [-8.5, 5.5, 4.55, 0.1], [-5, 6.6, 4.45, 0], [-1.5, 7.7, 4.05, -0.1],
                                              [2, 8.5, 3.7, -0.15], [5.5, 8.9, 3.55, -0.2], [9, 9.2, 3.6, -0.2],
                                              [11.6, 9.3, 3.5, -0.2], [13.2, 9.0, 2.8, -0.2], [14.0, 8.4, 1.4, -0.2]]

    struct ShoeShape {
        var z: [Float] = []
        var top: [Float] = []
        var half: [Float] = []
        var offset: [Float] = []
        var base: Float = 0

        func at(_ q: Float) -> (top: Float, half: Float, offset: Float) {
            (ModelFactory.interp(q, z, top), ModelFactory.interp(q, z, half), ModelFactory.interp(q, z, offset))
        }

        /// Height of the upper's top surface at (x, z).
        func surface(_ x: Float, _ q: Float) -> Float {
            let p = at(q)
            let hn = (p.top - base) / 2
            let u = min(1, abs(x - p.offset) / max(p.half, 1e-4))
            return base + hn + hn * (1 - u * u).squareRoot()
        }
    }

    /// The profile sampled finely and smoothed, scaled, and mirrored for a left shoe.
    static func shoeShape(scale k: Float, mirror: Float) -> ShoeShape {
        let zs = shoeProfile.map(\.x), tops = shoeProfile.map(\.y), halves = shoeProfile.map(\.z)
        let offsets = shoeProfile.map(\.w)
        let n = 60
        var shape = ShoeShape()
        for i in 0..<n {
            let q = zs[0] + (zs[zs.count - 1] - zs[0]) * Float(i) / Float(n - 1)
            shape.z.append(q)
            shape.top.append(interp(q, zs, tops))
            shape.half.append(interp(q, zs, halves))
            shape.offset.append(interp(q, zs, offsets))
        }
        func soften(_ a: inout [Float]) {
            for _ in 0..<3 {
                let old = a
                for i in 1..<(old.count - 1) { a[i] = (old[i - 1] + 2 * old[i] + old[i + 1]) / 4 }
            }
        }
        soften(&shape.top)
        soften(&shape.half)
        soften(&shape.offset)
        shape.z = shape.z.map { $0 * k }
        shape.top = shape.top.map { $0 * k }
        shape.half = shape.half.map { $0 * k }
        shape.offset = shape.offset.map { $0 * k * mirror }
        shape.base = 1.6 * k
        return shape
    }

    /// One sneaker, toe away from the viewer: a two-tone sole, the upper, the padded opening,
    /// a heel tab, and laces (or, for a baby's, a hook-and-loop strap).
    static func shoe(_ b: Builder, colour c: String, mirror: Float, dx: Float, scale k: Float, baby: Bool) {
        let s = shoeShape(scale: k, mirror: mirror)
        var right: [SIMD2<Float>] = [], left: [SIMD2<Float>] = []
        var picks = Array(stride(from: 0, to: s.z.count, by: 3))
        if picks.last != s.z.count - 1 { picks.append(s.z.count - 1) }
        for i in picks {
            right.append([s.offset[i] + s.half[i] * 1.06 + 0.25 * k + dx, s.z[i]])
            left.append([s.offset[i] - s.half[i] * 1.06 - 0.25 * k + dx, s.z[i]])
        }
        let outline = right + left.reversed()
        b.extrude(outline, thickness: 0.7 * k, bevel: 0.25 * k, plane: .xz, "#D9D4CC", rough: 0.9)
        b.extrude(outline, thickness: 2.2 * k, bevel: 0.9 * k, plane: .xz, at: [0, 0.6 * k, 0], "#FAFAFA", rough: 0.6)

        var path: [SIMD3<Float>] = [], across: [Float] = [], up: [Float] = []
        for i in s.z.indices {
            let hn = (s.top[i] - s.base) / 2
            path.append([s.offset[i] + dx, s.base + hn, s.z[i]])
            across.append(s.half[i])
            up.append(hn)
        }
        b.loft(path, across: across, up: up, c, rough: 0.75)

        // The opening, following the upper's curve, with a padded rim.
        let zc = 9.4 * k, ax = 2.5 * k, az = 3.3 * k
        let oc = s.at(zc).offset
        var ring: [SIMD3<Float>] = [], rim: [SIMD3<Float>] = []
        for i in 0..<28 {
            let a = Float(i) / 28 * 2 * .pi
            let x = oc + ax * cos(a), z = zc + az * sin(a)
            let y = s.surface(x, z)
            ring.append([x + dx, y + 0.12 * k, z])
            rim.append([x + dx, y + 0.25 * k, z])
        }
        b.fan(centre: [oc + dx, s.surface(oc, zc) + 0.1 * k, zc], ring: ring, "#3A3F4A")
        b.tube(rim, radius: 0.38 * k, Hex.shade(c, 0.85), closed: true, smooth: false)
        b.box(1.6 * k, 3.6 * k, 0.9 * k, at: s.at(13.6 * k).offset + dx, 7.2 * k, 13.75 * k, Hex.shade(c, 0.7), r: 0.3 * k)

        if baby {
            let z = 2.0 * k, o = s.at(z).offset
            let strap: [SIMD3<Float>] = (0..<9).map { i -> SIMD3<Float> in
                let x = o + (-3.6 + 0.9 * Float(i)) * k
                return [x + dx, s.surface(x, z) + 0.2 * k, z]
            }
            b.strap(strap, halfN: 1.1 * k, halfB: 0.18 * k, facing: [0, 1, 0], Hex.shade(c, 0.75))
        } else {
            for zz in [-2.5, -0.5, 1.5, 3.5, 5.5] as [Float] {
                let z = zz * k, o = s.at(z).offset
                let lace: [SIMD3<Float>] = (0..<7).map { i -> SIMD3<Float> in
                    let x = o + (-1.9 + 3.8 * Float(i) / 6) * k
                    return [x + dx, s.surface(x, z) + 0.18 * k, z]
                }
                b.tube(lace, radius: 0.17 * k, "#FFFFFF")
            }
        }
    }

    /// Pins sticking out along +x from (x, y, z), shaped by plug type.
    static func plugPins(_ b: Builder, _ plug: PlugType?, at x: Float, y: Float, z: Float) {
        guard let plug else {
            b.box(0.8, 0.8, 0.8, at: x + 0.4, y, z, "#B0B7BF", r: 0.3)
            return
        }
        switch plug {
        case .typeIEarthed, .typeIUnearthed:
            b.box(1.7, 0.25, 0.7, at: x + 0.8, y, z - 0.6, metal, yaw: 0.5, rough: 0.3, metal: true)
            b.box(1.7, 0.25, 0.7, at: x + 0.8, y, z + 0.6, metal, yaw: -0.5, rough: 0.3, metal: true)
            if plug == .typeIEarthed {
                b.box(1.6, 0.7, 0.25, at: x + 0.8, y + 0.5, z, metal, rough: 0.3, metal: true)
            }
        case .typeG:
            b.box(1.8, 0.4, 0.8, at: x + 0.9, y - 0.3, z - 0.9, metal, rough: 0.3, metal: true)
            b.box(1.8, 0.4, 0.8, at: x + 0.9, y - 0.3, z + 0.9, metal, rough: 0.3, metal: true)
            b.box(2.2, 0.8, 0.4, at: x + 1.1, y + 0.6, z, metal, rough: 0.3, metal: true)
        case .typeF:
            b.cylinder(1.9, radius: 0.24, at: x + 0.95, y, z - 0.95, metal, axis: .x, rough: 0.3, metal: true)
            b.cylinder(1.9, radius: 0.24, at: x + 0.95, y, z + 0.95, metal, axis: .x, rough: 0.3, metal: true)
        }
    }

    /// The holes on an adapter's face, for the plug it takes.
    static func socketFace(_ b: Builder, _ plug: PlugType?, y: Float, colour: String) {
        switch plug {
        case .typeIEarthed, .typeIUnearthed:
            b.box(0.25, 0.1, 0.8, at: -0.7, y, 0, colour, yaw: 0.5)
            b.box(0.25, 0.1, 0.8, at: 0.7, y, 0, colour, yaw: -0.5)
            b.box(0.8, 0.1, 0.25, at: 0, y, 0.9, colour)
        case .typeG:
            b.box(0.8, 0.1, 0.35, at: -0.9, y, 0.6, colour)
            b.box(0.8, 0.1, 0.35, at: 0.9, y, 0.6, colour)
            b.box(0.35, 0.1, 0.8, at: 0, y, -0.8, colour)
        case .typeF:
            b.cylinder(0.1, radius: 0.3, at: -0.95, y, 0, colour)
            b.cylinder(0.1, radius: 0.3, at: 0.95, y, 0, colour)
        case nil:
            b.cylinder(0.1, radius: 1.4, at: 0, y, 0, "#E5E7EB")
        }
    }

    /// The plug an adapter shows on its other side, for the socket it fits.
    static func plugForSocket(_ socket: SocketType?) -> PlugType? {
        switch socket {
        case .I?: return .typeIEarthed
        case .G?: return .typeG
        case .F?, .E?: return .typeF
        default: return nil
        }
    }
}

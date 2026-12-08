import AppKit
import PackYourBagsCore
import RealityKit

// This file deliberately doesn't import SwiftUI: SwiftUI's `Material` would clash with RealityKit's.

/// Builds a model from primitives, in centimetres, on a table at y = 0.
@MainActor
final class Builder {
    let root = Entity()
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

    private func add(_ mesh: MeshResource, _ material: any RealityKit.Material, at p: SIMD3<Float>,
                     rotation: simd_quatf? = nil) {
        let e = ModelEntity(mesh: mesh, materials: [material])
        e.position = p / 100
        if let rotation { e.orientation = rotation }
        root.addChild(e)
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
        add(mesh, Builder.material(colour, roughness: rough, metallic: metal), at: [x, y, z], rotation: rot)
    }

    func clearBox(_ w: Float, _ h: Float, _ d: Float, at x: Float, _ y: Float, _ z: Float, _ colour: String,
                  opacity: Float, r: Float = 0) {
        let radius = min(r, min(w, h, d) / 2 * 0.98)
        let mesh = MeshResource.generateBox(width: w / 100, height: h / 100, depth: d / 100, cornerRadius: radius / 100)
        add(mesh, Builder.clear(colour, opacity: opacity), at: [x, y, z])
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
        add(mesh, Builder.material(colour, roughness: rough, metallic: metal), at: [x, y, z], rotation: rot)
    }

    func sphere(_ radius: Float, at x: Float, _ y: Float, _ z: Float, _ colour: String) {
        add(MeshResource.generateSphere(radius: radius / 100), Builder.material(colour), at: [x, y, z])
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
        add(mesh, Builder.soft(colour, roughness: rough), at: p)
    }

    /// A round tube along a path of points (cm), smoothed into curves unless `smooth` is false.
    func tube(_ path: [SIMD3<Float>], radius: Float, _ colour: String, closed: Bool = false, smooth: Bool = true,
              rough: Float = 0.6, metal: Bool = false) {
        let pts = path.map { $0 / 100 }
        let curve = smooth ? MeshKit.smooth(pts, closed: closed) : pts
        guard let mesh = MeshKit.tube(curve, halfN: radius / 100, halfB: radius / 100, closed: closed) else { return }
        add(mesh, Builder.soft(colour, roughness: rough, metallic: metal), at: [0, 0, 0])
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
        add(mesh, Builder.soft(colour, roughness: rough), at: [0, 0, 0])
    }

    /// A shape turned from a (radius, height) profile in cm, its axis along `axis` through `p`.
    func lathe(_ profile: [SIMD2<Float>], at p: SIMD3<Float>, axis: Axis = .y, _ colour: String, caps: Bool = true,
               rough: Float = 0.5, metal: Bool = false) {
        guard let mesh = MeshKit.lathe(profile.map { $0 / 100 }, caps: caps) else { return }
        add(mesh, Builder.soft(colour, roughness: rough, metallic: metal), at: p, rotation: Builder.axisRotation(axis))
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
            // A duffel: a barrel-shaped body seen from the end, extruded along its length.
            let profile: [SIMD2<Float>] = [[-13, 0], [13, 0], [12.5, 17], [8, 27], [0, 30], [-8, 27], [-12.5, 17]]
            b.extrude(profile, thickness: w - 4, bevel: 4, plane: .zy, c)
            let endPanel: [SIMD2<Float>] = profile.map { SIMD2<Float>($0.x * 1.03, $0.y * 1.03 - 0.3) }
            for side in [-1, 1] as [Float] {
                b.extrude(endPanel, thickness: 3, bevel: 1.2, plane: .zy, at: [side * (w / 2 - 1.5), 0, 0], Hex.shade(c, 0.78))
            }
            b.box(w - 6, 1.2, 25, at: 0, 0.6, 0, Hex.shade(c, 0.7), r: 0.5)
            b.tube([[-(w / 2 - 4), 30.2, 0], [w / 2 - 4, 30.2, 0]], radius: 0.45, "#3B3F4A", smooth: false)
            for x in [-14, 14] as [Float] { b.box(1, 0.8, 2.4, at: x, 30.6, 1, metal, r: 0.2, metal: true) }
            for side in [-1, 1] as [Float] {
                let handle: [SIMD3<Float>] = [[-9, 21, side * 11], [-8.5, 28, side * 8.5], [-5.5, 35, side * 4.5],
                                              [0, 37, side * 3], [5.5, 35, side * 4.5], [8.5, 28, side * 8.5],
                                              [9, 21, side * 11]]
                b.tube(handle, radius: 0.9, Hex.shade(c, 0.6), rough: 0.5)
                for x in [-9, 9] as [Float] { b.box(3, 3.6, 0.7, at: x, 21, side * 11.2, Hex.shade(c, 0.6), r: 0.3) }
            }
            b.box(5, 2.6, 8, at: 0, 37.2, 0, Hex.shade(c, 0.6), r: 1)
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
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 4)
            b.box(w * 0.92, 0.5, 1, at: 0, h + 0.1, 0, "#B0B7BF")
            let strap = Hex.shade(c, 0.6)
            b.box(w * 0.5, 1.4, 2.6, at: 0, h + 6, 0, strap, r: 0.6)
            b.box(1.8, 7, 2.6, at: -w * 0.25, h + 2.8, 0, strap, r: 0.6)
            b.box(1.8, 7, 2.6, at: w * 0.25, h + 2.8, 0, strap, r: 0.6)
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
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: min(h / 2, 3))
            b.box(w * 0.85, 0.4, 0.6, at: 0, h, -dp * 0.28, "#8A8F98")
            b.box(1.2, 0.6, 2.4, at: w * 0.36, h + 0.1, -dp * 0.2, "#8A8F98", r: 0.3)
        case .resealableBag:
            b.clearBox(w, h, dp, at: 0, h / 2, 0, c, opacity: 0.45, r: 0.6)
            b.box(w, 0.5, 1.2, at: 0, h, -dp / 2 + 1.5, "#6FB7E9", r: 0.2)
        case .documentFolder:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.8)
            b.box(w + 0.2, h + 0.3, 1, at: 0, h / 2, dp * 0.3, Hex.shade(c, 0.6), r: 0.3)
            b.box(w * 0.4, 0.1, dp * 0.15, at: -w * 0.15, h + 0.05, -dp * 0.15, "#FFFFFF")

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
            b.extrude([[-13, -16], [0, -16], [13, -16], [13, 0], [13, 16], [0, 16], [-13, 16], [-13, 0]],
                      thickness: 2.6, bevel: 1.1, plane: .xz, c)
            b.extrude([[-5.5, -16], [5.5, -16], [5, -14.4], [-5, -14.4]], thickness: 3, bevel: 0.5, plane: .xz,
                      Hex.shade(c, 0.92), smooth: 1)
            for side in [-1, 1] as [Float] {
                let wing: [SIMD2<Float>] = [[0, -13.6], [side * -5.6, -16.2], [side * -6.8, -13], [side * -2.8, -9.4]]
                b.extrude(wing, thickness: 3.3, bevel: 0.5, plane: .xz, "#FFFFFF", smooth: 1)
            }
            b.box(1.8, 0.2, 23, at: 0, 2.65, 2.5, Hex.shade(c, 0.92))
            for z in [-6, 0, 6, 12] as [Float] { b.cylinder(0.3, radius: 0.55, at: 0, 2.8, z, "#FFFFFF") }
            b.extrude([[4, -8], [9, -8], [9, -3], [6.5, -2], [4, -3]], thickness: 2.8, bevel: 0.3, plane: .xz,
                      Hex.shade(c, 0.95), smooth: 0)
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
        // MARK: Electronics
        case .laptop:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.6, rough: 0.35, metal: true)
            b.cylinder(0.05, radius: 1.5, at: 0, h, 0, Hex.shade(c, 1.1), rough: 0.2, metal: true)
            b.box(w * 0.9, 0.3, 0.5, at: 0, h * 0.5, -dp / 2, Hex.shade(c, 0.75))
        case .iecCable:
            let wire: Float = 0.35
            let coilPath = coil(centre: [-3, 0, 0], radius: 4.3, wire: wire)
            b.tube(coilPath, radius: wire, c, smooth: false)
            let start = coilPath[0], end = coilPath[coilPath.count - 1]
            b.tube([end, [end.x + 2, wire, end.z + 1.2], [3.2, wire, 2.2]], radius: wire, c)
            plugHead(b, o.options.plugType, at: 5.2, z: 2.2, body: c)
            b.tube([start, [start.x - 2, wire, start.z - 1.5], [-7.8, wire, -2.2]], radius: wire, c)
            b.box(2.6, 1.4, 2, at: -9, 0.7, -2.2, c, r: 0.6)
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
            let half: [SIMD2<Float>] = [[0, -10.5], [3.5, -13], [6.5, -12.5], [13.5, -7.5], [11, -2.5], [8.2, -4.5],
                                        [8.5, 12.5]]
            b.extrude(mirrored(half), thickness: 1.3, bevel: 0.55, plane: .xz, c)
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
        case .watchCharger:
            b.cylinder(0.4, radius: w / 2 - 0.3, at: 0, 0.2, 0, c)
            b.cylinder(0.45, radius: w / 2 - 1, at: 0, 0.22, 0, Hex.shade(c, 0.85))
            b.cylinder(h, radius: 1.4, at: 0, h / 2 + 0.1, 0, c, rough: 0.3)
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

        case .other:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: min(w, h, dp) * 0.2)
            b.box(w * 1.01, h * 1.01, min(2, dp * 0.15), at: 0, h / 2, 0, Hex.shade(c, 0.8), r: 0.3)
        }
        return b.root
    }

    // MARK: Parts

    // MARK: Bigger models

    /// A suitcase lying open like a book: the base half on the left with compression straps,
    /// the lid half on the right with a zipped mesh divider; wheels at the bottom end, the
    /// carry handle at the top end. Footprint: (2 × width + 1.5) × height; as tall as half the depth.
    static func openSuitcase(_ b: Builder, width w: Float, depth: Float, height h: Float, colour c: String) {
        let half = depth / 2
        let lining = "#2E3A4F"
        let base = -(w / 2 + 0.75), lid = w / 2 + 0.75
        for x in [base, lid] {
            b.box(w, half, h, at: x, half / 2, 0, c, r: min(3, half / 3))
            b.box(w - 2.6, 0.3, h - 2.6, at: x, half + 0.05, 0, lining, r: 0.8)
        }
        for a in [0.55, -0.55] as [Float] {
            b.box(3, 0.5, h * 0.9, at: base, half + 0.45, 0, "#8A8F98", r: 0.2, yaw: a)
        }
        b.box(4, 0.9, 2.2, at: base, half + 0.75, 0, "#3B3F4A", r: 0.3)
        b.box(w - 6, 0.4, h - 8, at: lid, half + 0.35, 0, "#5E6B80", r: 0.5)
        let zipZ = -(h - 8) / 2
        b.tube([[lid - (w - 6) / 2, half + 0.65, zipZ], [lid + (w - 6) / 2, half + 0.65, zipZ]], radius: 0.35,
               "#C7CBD1", smooth: false)
        b.box(1, 0.6, 2.4, at: lid + w * 0.25, half + 0.8, zipZ + 1.2, metal, r: 0.2, metal: true)
        for x in [base - w / 2 + 3.5, base + w / 2 - 3.5] {
            b.cylinder(1.8, radius: 2, at: x, 2, h / 2 + 1, "#2F3542", axis: .x)
        }
        b.tube([[base - 6, half * 0.5, -h / 2 - 0.3], [base - 5, half * 0.5, -h / 2 - 3], [base + 5, half * 0.5, -h / 2 - 3],
                [base + 6, half * 0.5, -h / 2 - 0.3]], radius: 0.8, "#3B3F4A")
        b.box(1.6, half * 0.6, h - 6, at: 0, half * 0.3, 0, Hex.shade(c, 0.7), r: 0.3)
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

    static func plugHead(_ b: Builder, _ plug: PlugType?, at x: Float, z: Float, body: String) {
        b.box(4.2, 2.4, 4.6, at: x, 1.2, z, body, r: 0.8)
        plugPins(b, plug, at: x + 2.1, y: 1.2, z: z)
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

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
    static func model(for o: PackObject) -> Entity {
        let b = Builder()
        let d = o.dimensions
        let w = Float(d.width), dp = Float(d.depth), h = Float(d.height)
        let c = o.options.colourHex ?? o.kind.colourHex

        switch o.kind {
        // MARK: Level 1 bags (standing: width × depth × height, front towards +z)
        case .suitcase:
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
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: min(dp / 2, 9))
            b.box(w * 0.8, 0.6, 1, at: 0, h + 0.1, 0, "#D9D2C5")
            let strap = Hex.shade(c, 0.65)
            for z in [-3, 3] as [Float] {
                b.box(w * 0.42, 1.4, 2.2, at: 0, h + 5, z, strap, r: 0.6)
                b.box(1.6, 6, 2.2, at: -w * 0.21, h + 2.4, z, strap, r: 0.6)
                b.box(1.6, 6, 2.2, at: w * 0.21, h + 2.4, z, strap, r: 0.6)
            }
        case .backpack:
            b.box(w, h, dp * 0.75, at: 0, h / 2, -dp * 0.125, c, r: min(6, dp * 0.3))
            b.box(w * 0.74, h * 0.45, dp * 0.3, at: 0, h * 0.3, dp * 0.24, Hex.shade(c, 0.9), r: 3)
            b.box(w * 0.5, 0.5, 0.8, at: 0, h * 0.45, dp * 0.39, "#FFFFFF", r: 0.2)
            b.box(w * 0.25, 1.2, 1.6, at: 0, h + 1.6, -dp * 0.125, Hex.shade(c, 0.7), r: 0.5)
            for x in [-w * 0.2, w * 0.2] {
                b.box(3.2, h * 0.7, 1.2, at: x, h * 0.55, -dp / 2 - 0.2, Hex.shade(c, 0.75), r: 0.5)
            }
        case .pramBag:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 4)
            b.box(w * 0.92, 0.5, 1, at: 0, h + 0.1, 0, "#B0B7BF")
            let strap = Hex.shade(c, 0.6)
            b.box(w * 0.5, 1.4, 2.6, at: 0, h + 6, 0, strap, r: 0.6)
            b.box(1.8, 7, 2.6, at: -w * 0.25, h + 2.8, 0, strap, r: 0.6)
            b.box(1.8, 7, 2.6, at: w * 0.25, h + 2.8, 0, strap, r: 0.6)
        case .slingBag:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: min(dp / 2, 4))
            b.box(w * 0.8, 0.4, 0.8, at: 0, h * 0.7, dp / 2 + 0.1, "#FFFFFF", r: 0.2)
            b.box(3, h * 2.4, 0.8, at: w * 0.15, h * 1.1, -dp / 2 - 0.5, Hex.shade(c, 0.7), r: 0.4, roll: 0.6)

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
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 1.2)
            b.box(w, h + 0.2, dp * 0.12, at: 0, h / 2, -dp / 2 + dp * 0.06, Hex.shade(c, 0.85), r: 0.6)
            b.box(w * 0.94, 0.15, 0.35, at: 0, h + 0.02, dp * 0.08, Hex.shade(c, 0.8))
        case .shirt:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 1)
            for (x, yaw) in [(-w * 0.11, Float(0.45)), (w * 0.11, Float(-0.45))] {
                b.box(w * 0.24, 0.7, dp * 0.13, at: x, h + 0.25, -dp / 2 + dp * 0.1, "#FFFFFF", r: 0.3, yaw: yaw)
            }
            b.box(w * 0.07, 0.2, dp * 0.66, at: 0, h + 0.05, dp * 0.12, Hex.shade(c, 0.9))
            for z in [-dp * 0.05, dp * 0.15, dp * 0.35] {
                b.cylinder(0.25, radius: 0.55, at: 0, h + 0.2, z, "#FFFFFF")
            }
        case .underwear:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.9)
            b.box(w, h + 0.15, dp * 0.18, at: 0, h / 2, -dp / 2 + dp * 0.09, Hex.shade(c, 0.85), r: 0.5)
        case .socks:
            let r = h / 2
            for x in [-w * 0.26, w * 0.26] {
                b.cylinder(dp, radius: r, at: x, r, 0, c, axis: .z)
                b.cylinder(1, radius: r * 1.04, at: x, r, dp * 0.25, "#FFFFFF", axis: .z)
            }
        case .belt:
            b.cylinder(h, radius: w / 2, at: 0, h / 2, 0, c)
            b.cylinder(h + 0.05, radius: w / 2 - 1.6, at: 0, h / 2, 0, Hex.shade(c, 0.75))
            b.box(3.4, h + 0.4, 2.6, at: w / 2 - 1, h / 2, 0, "#D4AF37", r: 0.4, rough: 0.3, metal: true)
        case .outerwear:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 2)
            b.box(w * 0.5, 1.2, dp * 0.12, at: 0, h + 0.3, -dp / 2 + dp * 0.07, Hex.shade(c, 0.85), r: 0.5)
            b.box(0.7, 0.3, dp * 0.82, at: 0, h + 0.05, dp * 0.05, "#5A5A5A")
            for x in [-w * 0.27, w * 0.27] {
                b.box(w * 0.24, 0.3, 0.5, at: x, h + 0.05, dp * 0.2, Hex.shade(c, 0.75))
            }

        // MARK: Electronics
        case .laptop:
            b.box(w, h, dp, at: 0, h / 2, 0, c, r: 0.6, rough: 0.35, metal: true)
            b.cylinder(0.05, radius: 1.5, at: 0, h, 0, Hex.shade(c, 1.1), rough: 0.2, metal: true)
            b.box(w * 0.9, 0.3, 0.5, at: 0, h * 0.5, -dp / 2, Hex.shade(c, 0.75))
        case .iecCable:
            coil(b, outer: w * 0.4, height: 1.2, c)
            plugHead(b, o.options.plugType, at: w * 0.36, z: dp * 0.18, body: c)
            b.box(2.6, 1.4, 2, at: -w * 0.4, 0.7, -dp * 0.2, c, r: 0.6)
        case .usbCCable:
            coil(b, outer: w * 0.42, height: 0.9, c)
            b.box(1.2, 0.5, 2.4, at: w * 0.36, 0.25, dp * 0.2, metal, r: 0.2, metal: true)
            b.box(1.2, 0.5, 2.4, at: -w * 0.36, 0.25, -dp * 0.2, metal, r: 0.2, metal: true)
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

        // MARK: Baby
        case .travelPram:
            b.box(w, h * 0.5, dp, at: 0, h * 0.25, 0, "#2F3640", r: 3)
            b.box(w * 0.86, h * 0.48, dp * 0.8, at: 0, h * 0.72, dp * 0.02, c, r: 3)
            for x in [-w / 2 + 4, w / 2 - 4] {
                for z in [-dp / 2 + 4, dp / 2 - 4] {
                    b.cylinder(2.6, radius: 4, at: x, 1.3, z, "#1E1E1E")
                }
            }
            b.box(w * 0.7, 2, 2, at: 0, h * 0.4, -dp / 2 - 1, "#2F3640", r: 0.8)

        // MARK: Toiletries
        case .shampoo:
            b.box(w, h, dp * 0.82, at: 0, h / 2, dp * 0.09, c, r: min(w, h) / 2 * 0.95)
            b.cylinder(dp * 0.18, radius: h * 0.38, at: 0, h / 2, -dp / 2 + dp * 0.09, "#FFFFFF", axis: .z)
            b.box(w * 0.7, 0.05, dp * 0.35, at: 0, h, dp * 0.1, "#FFFFFF")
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
            b.cylinder(w, radius: dp / 2, at: 0, dp / 2, 0, c, axis: .x)
            b.cylinder(w + 0.06, radius: 2, at: 0, dp / 2, 0, "#C9A27E", axis: .x)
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
                b.cylinder(0.6, radius: 2.4, at: x, 0.3, -dp * 0.1, ink)
                b.cylinder(0.66, radius: 2.0, at: x, 0.3, -dp * 0.1, "#BFE3F7", rough: 0.1)
            }
            b.box(1.6, 0.4, 0.4, at: 0, 0.5, -dp * 0.1, ink)
            b.box(w * 0.85, 0.4, 0.4, at: 0, 1.4, dp / 2 - 0.6, ink)
            b.box(w * 0.85, 0.4, 0.4, at: 0, 2.0, dp / 2 - 1.2, ink)
        case .waterBottle:
            b.cylinder(dp * 0.85, radius: w / 2, at: 0, w / 2, dp * 0.075, c, axis: .z)
            b.cylinder(dp * 0.15, radius: w * 0.36, at: 0, w / 2, -dp / 2 + dp * 0.075, Hex.shade(c, 0.65), axis: .z)
        case .smartWatch:
            let band = (dp - 4.5) / 2
            b.box(4, 1.2, 4.5, at: 0, 0.6, 0, c, r: 1)
            b.box(3.2, 0.05, 3.7, at: 0, 1.21, 0, "#101215", rough: 0.15)
            b.box(2.2, 0.4, band, at: 0, 0.2, 2.25 + band / 2, "#9CCBF2", r: 0.15)
            b.box(2.2, 0.4, band, at: 0, 0.2, -2.25 - band / 2, "#9CCBF2", r: 0.15)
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

    /// A coiled cable seen from above: a ring, suggested by a darker inner disc.
    static func coil(_ b: Builder, outer: Float, height: Float, _ colour: String) {
        b.cylinder(height, radius: outer, at: 0, height / 2, 0, colour)
        b.cylinder(height + 0.05, radius: outer * 0.72, at: 0, height / 2, 0, Hex.shade(colour, 0.7))
        b.cylinder(height + 0.1, radius: outer * 0.5, at: 0, height / 2, 0, colour)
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

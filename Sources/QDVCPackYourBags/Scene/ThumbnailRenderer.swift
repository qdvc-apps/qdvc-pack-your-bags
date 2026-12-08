import AppKit
import CoreImage
import Metal
import PackYourBagsCore
import RealityKit
import simd

// No SwiftUI import: RealityKit's `Material` must stay unambiguous.

/// Little 3D pictures of each kind for the Add Items picker, rendered offscreen with
/// `RealityRenderer` (macOS 15) into a Metal texture, once per kind and background colour,
/// and cached. Renders run one at a time. If rendering fails, it stops trying and the picker
/// shows the kind's symbol instead.
@MainActor
final class ThumbnailRenderer {
    static let shared = ThumbnailRenderer()

    private var cache: [String: CGImage] = [:]
    private var failed = false
    private var busy = false
    private var renderer: RealityRenderer?
    private let device = MTLCreateSystemDefaultDevice()
    private lazy var ciContext: CIContext? = device.map { CIContext(mtlDevice: $0) }

    func thumbnail(for kind: ObjectKind, background: String, pixels: Int = 256) async -> CGImage? {
        let key = "\(kind.rawValue)-\(background)-\(pixels)"
        if let image = cache[key] { return image }
        while busy {
            try? await Task.sleep(for: .milliseconds(20))
            if Task.isCancelled { return nil }
        }
        if let image = cache[key] { return image }
        guard !failed else { return nil }
        busy = true
        defer { busy = false }
        do {
            guard let image = try await render(kind, background: background, pixels: pixels) else { return nil }
            cache[key] = image
            return image
        } catch {
            failed = true
            return nil
        }
    }

    private func render(_ kind: ObjectKind, background: String, pixels: Int) async throws -> CGImage? {
        guard let device, let ciContext else { return nil }
        if renderer == nil { renderer = try RealityRenderer() }
        guard let renderer else { return nil }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: pixels,
                                                                  height: pixels, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }

        // The model, framed from the front, a little above and to the side.
        let root = Entity()
        let model = ModelFactory.model(for: PackObject(kind: kind))
        root.addChild(model)
        let bounds = model.visualBounds(relativeTo: root)
        let centre = bounds.center
        let radius = max(length(bounds.extents) / 2, 0.01)
        let camera = PerspectiveCamera()
        let fov: Float = 26
        camera.camera.fieldOfViewInDegrees = fov
        camera.camera.near = 0.005
        let distance: Float = radius / sin(fov / 2 * .pi / 180) * 1.02
        let direction = normalize(SIMD3<Float>(0.45, 0.8, 1.0))
        camera.look(at: centre, from: centre + direction * distance, relativeTo: nil)
        root.addChild(camera)
        let sun = DirectionalLight()
        sun.light.intensity = 3200
        sun.look(at: centre, from: centre + SIMD3<Float>(-1, 2.2, 1.6), relativeTo: nil)
        root.addChild(sun)
        let fill = DirectionalLight()
        fill.light.intensity = 1300
        fill.look(at: centre, from: centre + SIMD3<Float>(1.5, 1, -1), relativeTo: nil)
        root.addChild(fill)

        renderer.entities.removeAll()
        renderer.entities.append(root)
        renderer.activeCamera = camera
        renderer.cameraSettings.colorBackground = .color(Hex.cgColor(background))

        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            do {
                try renderer.updateAndRender(deltaTime: 1.0 / 60, cameraOutput: output, whenScheduled: nil,
                                             onComplete: { _ in done.resume() }, actionsBeforeRender: [],
                                             actionsAfterRender: [])
            } catch {
                done.resume()
            }
        }
        renderer.entities.removeAll()

        // An sRGB texture samples as linear values; say so, and Core Image converts back for the CGImage.
        guard let linear = CGColorSpace(name: CGColorSpace.linearSRGB),
              let image = CIImage(mtlTexture: texture, options: [.colorSpace: linear]) else { return nil }
        let upright = image.oriented(.downMirrored)
        return ciContext.createCGImage(upright, from: upright.extent)
    }
}

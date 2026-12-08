import Foundation
import RealityKit
import simd

// No SwiftUI import: RealityKit's `Material` must stay unambiguous.

/// Custom meshes for the models, built with `MeshDescriptor` (macOS 12+): soft extrusions of 2D
/// outlines (garments, bag bodies), tubes and flat straps along paths (frames, handles, straps,
/// cables), and lathe shapes (bottles, rolls). All lengths are in metres. Normals are given
/// explicitly; the app draws these meshes with face culling off, so winding can't hide a face.
/// Only the functions that create a `MeshResource` need the main actor; the geometry is plain maths.
enum MeshKit {
    /// Accumulates vertices and triangles.
    struct Soup {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []

        mutating func vertex(_ p: SIMD3<Float>, _ n: SIMD3<Float>) -> UInt32 {
            positions.append(p)
            normals.append(MeshKit.unit(n))
            return UInt32(positions.count - 1)
        }

        /// A triangle, wound so its face normal agrees with `facing`.
        mutating func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32, facing: SIMD3<Float>) {
            let pa = positions[Int(a)], pb = positions[Int(b)], pc = positions[Int(c)]
            let n = cross(pb - pa, pc - pa)
            if length(n) < 1e-12 { return }
            if dot(n, facing) >= 0 { indices += [a, b, c] } else { indices += [a, c, b] }
        }

        mutating func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) {
            let facing = normals[Int(a)] + normals[Int(b)] + normals[Int(c)] + normals[Int(d)]
            triangle(a, b, c, facing: facing)
            triangle(a, c, d, facing: facing)
        }

        @MainActor
        func resource() -> MeshResource? {
            guard !indices.isEmpty else { return nil }
            var d = MeshDescriptor(name: "shape")
            d.positions = MeshBuffers.Positions(positions)
            d.normals = MeshBuffers.Normals(normals)
            d.primitives = .triangles(indices)
            return try? MeshResource.generate(from: [d])
        }
    }

    static func unit(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let l = length(v)
        return l < 1e-9 ? SIMD3<Float>(0, 1, 0) : v / l
    }

    static func unit2(_ v: SIMD2<Float>) -> SIMD2<Float> {
        let l = length(v)
        return l < 1e-9 ? SIMD2<Float>(1, 0) : v / l
    }

    // MARK: 2D outlines

    /// Chaikin corner cutting on a closed outline: softens every corner.
    static func rounded(_ points: [SIMD2<Float>], iterations: Int) -> [SIMD2<Float>] {
        var p = dedupe(points)
        for _ in 0..<max(0, iterations) {
            var q: [SIMD2<Float>] = []
            q.reserveCapacity(p.count * 2)
            for i in p.indices {
                let a = p[i], b = p[(i + 1) % p.count]
                q.append(a * 0.75 + b * 0.25)
                q.append(a * 0.25 + b * 0.75)
            }
            p = q
        }
        return dedupe(p)
    }

    static func dedupe(_ points: [SIMD2<Float>]) -> [SIMD2<Float>] {
        var out: [SIMD2<Float>] = []
        for p in points where out.last.map({ length($0 - p) > 1e-5 }) ?? true {
            out.append(p)
        }
        if out.count > 1, let first = out.first, let last = out.last, length(first - last) < 1e-5 { out.removeLast() }
        return out
    }

    static func signedArea(_ p: [SIMD2<Float>]) -> Float {
        var a: Float = 0
        for i in p.indices {
            let u = p[i], v = p[(i + 1) % p.count]
            a += u.x * v.y - v.x * u.y
        }
        return a / 2
    }

    /// Outward unit normals at the vertices of a counter-clockwise outline.
    static func vertexNormals(_ p: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let n = p.count
        return p.indices.map { i in
            let prev = p[(i + n - 1) % n], cur = p[i], next = p[(i + 1) % n]
            let e1 = unit2(cur - prev), e2 = unit2(next - cur)
            let n1 = SIMD2<Float>(e1.y, -e1.x), n2 = SIMD2<Float>(e2.y, -e2.x)
            return unit2(n1 + n2)
        }
    }

    /// Moves every vertex inwards by `d` (mitred, clamped so sharp corners don't shoot off).
    static func inset(_ p: [SIMD2<Float>], _ normals: [SIMD2<Float>], by d: Float) -> [SIMD2<Float>] {
        guard d != 0 else { return p }
        let n = p.count
        return p.indices.map { i in
            let cur = p[i], next = p[(i + 1) % n]
            let e2 = unit2(next - cur)
            let n2 = SIMD2<Float>(e2.y, -e2.x)
            let c = max(0.45, dot(normals[i], n2))
            return cur - normals[i] * (d / c)
        }
    }

    /// Ear clipping for a simple counter-clockwise polygon.
    static func triangulate(_ p: [SIMD2<Float>]) -> [(Int, Int, Int)] {
        var idx = Array(p.indices)
        var out: [(Int, Int, Int)] = []
        func cross2(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
        func inside(_ q: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Bool {
            cross2(b - a, q - a) > 0 && cross2(c - b, q - b) > 0 && cross2(a - c, q - c) > 0
        }
        var guardCount = 0
        while idx.count > 3 && guardCount < p.count * p.count {
            guardCount += 1
            var clipped = false
            for i in idx.indices {
                let a = idx[(i + idx.count - 1) % idx.count], b = idx[i], c = idx[(i + 1) % idx.count]
                if cross2(p[b] - p[a], p[c] - p[b]) <= 1e-9 { continue }
                var blocked = false
                for j in idx where j != a && j != b && j != c && inside(p[j], p[a], p[b], p[c]) {
                    blocked = true
                    break
                }
                if blocked { continue }
                out.append((a, b, c))
                idx.remove(at: i)
                clipped = true
                break
            }
            if !clipped { break }
        }
        if idx.count >= 3 {
            for i in 1..<(idx.count - 1) { out.append((idx[0], idx[i], idx[i + 1])) }
        }
        return out
    }

    // MARK: Extrusion

    /// Which plane the outline is drawn in, and which way it's extruded.
    enum Plane {
        /// Outline in x–z (as seen from above), extruded up from y = 0: garments lying flat.
        case xz
        /// Outline in x–y (as seen from the front), extruded along z, centred on z = 0.
        case xy
        /// Outline in z–y (as seen from the side), extruded along x, centred on x = 0.
        case zy
    }

    /// A slab with the outline's shape and softly rounded edges (a quarter-round bevel).
    @MainActor
    static func extrude(_ outline: [SIMD2<Float>], thickness t: Float, bevel b0: Float, plane: Plane,
                        steps: Int = 3) -> MeshResource? {
        var p = dedupe(outline)
        guard p.count >= 3, t > 0 else { return nil }
        if signedArea(p) < 0 { p.reverse() }
        let b = max(0, min(b0, t * 0.48))
        let vn = vertexNormals(p)
        let count = p.count

        func place(_ q: SIMD2<Float>, _ w: Float) -> SIMD3<Float> {
            switch plane {
            case .xz: return [q.x, w, q.y]
            case .xy: return [q.x, q.y, w - t / 2]
            case .zy: return [w - t / 2, q.y, q.x]
            }
        }
        func direct(_ n2: SIMD2<Float>, _ nw: Float) -> SIMD3<Float> {
            switch plane {
            case .xz: return [n2.x, nw, n2.y]
            case .xy: return [n2.x, n2.y, nw]
            case .zy: return [nw, n2.y, n2.x]
            }
        }

        // Rings from the bottom face's edge, round the side, to the top face's edge.
        var rings: [(inset: Float, w: Float, side: Float, up: Float)] = []
        for k in 0...steps {
            let th = Float(k) / Float(steps) * .pi / 2
            rings.append((b * (1 - sin(th)), b * (1 - cos(th)), sin(th), -cos(th)))
        }
        for k in stride(from: steps, through: 0, by: -1) {
            let th = Float(k) / Float(steps) * .pi / 2
            rings.append((b * (1 - sin(th)), t - b * (1 - cos(th)), sin(th), cos(th)))
        }

        var soup = Soup()
        var ringIndices: [[UInt32]] = []
        var insetCache: [Float: [SIMD2<Float>]] = [:]
        for r in rings {
            let pts = insetCache[r.inset] ?? inset(p, vn, by: r.inset)
            insetCache[r.inset] = pts
            ringIndices.append((0..<count).map { i in
                soup.vertex(place(pts[i], r.w), direct(vn[i] * r.side, r.up))
            })
        }
        for k in 0..<(ringIndices.count - 1) {
            let lo = ringIndices[k], hi = ringIndices[k + 1]
            for i in 0..<count {
                let j = (i + 1) % count
                soup.quad(lo[i], lo[j], hi[j], hi[i])
            }
        }
        // Flat faces.
        let cap = inset(p, vn, by: b)
        let tris = triangulate(cap)
        for (w, up) in [(Float(0), Float(-1)), (t, Float(1))] {
            let normal = direct([0, 0], up)
            let ids = cap.map { soup.vertex(place($0, w), normal) }
            for (a, bb, c) in tris { soup.triangle(ids[a], ids[bb], ids[c], facing: normal) }
        }
        return soup.resource()
    }

    // MARK: Tubes and straps

    /// Catmull–Rom through the points, for smooth bends.
    static func smooth(_ pts: [SIMD3<Float>], closed: Bool = false, per: Int = 6) -> [SIMD3<Float>] {
        guard pts.count > 2 else { return pts }
        let n = pts.count
        func at(_ i: Int) -> SIMD3<Float> {
            closed ? pts[(i + n) % n] : pts[min(max(i, 0), n - 1)]
        }
        var out: [SIMD3<Float>] = []
        let spans = closed ? n : n - 1
        for i in 0..<spans {
            let p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2)
            for s in 0..<per {
                let t = Float(s) / Float(per)
                let t2 = t * t, t3 = t2 * t
                let a: SIMD3<Float> = 2 * p1
                let b: SIMD3<Float> = (p2 - p0) * t
                let c: SIMD3<Float> = (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                let d: SIMD3<Float> = (3 * p1 - p0 - 3 * p2 + p3) * t3
                out.append((a + b + c + d) * 0.5)
            }
        }
        if !closed { out.append(pts[n - 1]) }
        return out
    }

    /// A tube along a path with an elliptical cross-section: `halfN` across the path in the
    /// direction cross(tangent, reference), `halfB` along the remaining direction. With no
    /// reference the section is carried along the path (parallel transport).
    @MainActor
    static func tube(_ path: [SIMD3<Float>], halfN: Float, halfB: Float, reference: SIMD3<Float>? = nil,
                     closed: Bool = false, sides: Int = 12) -> MeshResource? {
        let n = path.count
        guard n >= 2 else { return nil }
        var tangents: [SIMD3<Float>] = []
        for i in 0..<n {
            let a = closed ? path[(i + n - 1) % n] : path[max(i - 1, 0)]
            let b = closed ? path[(i + 1) % n] : path[min(i + 1, n - 1)]
            tangents.append(unit(b - a))
        }
        var normals: [SIMD3<Float>] = []
        var previous: SIMD3<Float>?
        for t in tangents {
            var nv: SIMD3<Float>
            if let reference, length(cross(t, reference)) > 1e-4 {
                nv = unit(cross(t, reference))
            } else if let prev = previous {
                nv = unit(prev - t * dot(prev, t))
            } else {
                let helper: SIMD3<Float> = abs(t.y) < 0.9 ? [0, 1, 0] : [1, 0, 0]
                nv = unit(cross(t, helper))
            }
            if let prev = previous, dot(prev, nv) < 0, reference != nil { nv = -nv }
            normals.append(nv)
            previous = nv
        }
        var soup = Soup()
        var rings: [[UInt32]] = []
        for i in 0..<n {
            let t = tangents[i], nv = normals[i], bv = cross(nv, t)
            rings.append((0..<sides).map { s in
                let a = Float(s) / Float(sides) * 2 * .pi
                let offset: SIMD3<Float> = nv * (cos(a) * halfN) + bv * (sin(a) * halfB)
                let normal: SIMD3<Float> = nv * (cos(a) / max(halfN, 1e-5)) + bv * (sin(a) / max(halfB, 1e-5))
                return soup.vertex(path[i] + offset, normal)
            })
        }
        let spans = closed ? n : n - 1
        for i in 0..<spans {
            let lo = rings[i], hi = rings[(i + 1) % n]
            for s in 0..<sides {
                let s2 = (s + 1) % sides
                soup.quad(lo[s], lo[s2], hi[s2], hi[s])
            }
        }
        if !closed {
            for (end, sign) in [(0, Float(-1)), (n - 1, Float(1))] {
                let normal = tangents[end] * sign
                let centre = soup.vertex(path[end], normal)
                let ring = rings[end].map { soup.vertex(soup.positions[Int($0)], normal) }
                for s in 0..<sides {
                    soup.triangle(centre, ring[s], ring[(s + 1) % sides], facing: normal)
                }
            }
        }
        return soup.resource()
    }

    /// A tube whose cross-section changes along the path: an ellipse `across` wide (each side,
    /// horizontally) and `up` high (each side), with flat ends. Shoes and squeeze tubes.
    /// The path should run roughly level (never straight up).
    @MainActor
    static func loft(_ path: [SIMD3<Float>], across: [Float], up: [Float], sides: Int = 16) -> MeshResource? {
        let n = path.count
        guard n >= 2, across.count == n, up.count == n else { return nil }
        var soup = Soup()
        var rings: [[UInt32]] = []
        var tangents: [SIMD3<Float>] = []
        for i in 0..<n {
            let t = unit(path[min(i + 1, n - 1)] - path[max(i - 1, 0)])
            tangents.append(t)
            let side = unit(cross(SIMD3<Float>(0, 1, 0), t))
            let upward = unit(cross(t, side))
            let a = max(across[i], 1e-5), u = max(up[i], 1e-5)
            rings.append((0..<sides).map { s in
                let ang = Float(s) / Float(sides) * 2 * .pi
                let offset: SIMD3<Float> = side * (cos(ang) * a) + upward * (sin(ang) * u)
                let normal: SIMD3<Float> = side * (cos(ang) / a) + upward * (sin(ang) / u)
                return soup.vertex(path[i] + offset, normal)
            })
        }
        for i in 0..<(n - 1) {
            let lo = rings[i], hi = rings[i + 1]
            for s in 0..<sides {
                let s2 = (s + 1) % sides
                soup.quad(lo[s], lo[s2], hi[s2], hi[s])
            }
        }
        for (end, sign) in [(0, Float(-1)), (n - 1, Float(1))] {
            let normal = tangents[end] * sign
            let centre = soup.vertex(path[end], normal)
            let ring = rings[end].map { soup.vertex(soup.positions[Int($0)], normal) }
            for s in 0..<sides {
                soup.triangle(centre, ring[s], ring[(s + 1) % sides], facing: normal)
            }
        }
        return soup.resource()
    }

    /// A patch from a centre to a closed ring of points (a shoe's opening, following its curve).
    @MainActor
    static func fan(centre: SIMD3<Float>, ring: [SIMD3<Float>], normal: SIMD3<Float> = [0, 1, 0]) -> MeshResource? {
        guard ring.count >= 3 else { return nil }
        var soup = Soup()
        let c = soup.vertex(centre, normal)
        let ids = ring.map { soup.vertex($0, normal) }
        for i in ids.indices { soup.triangle(c, ids[i], ids[(i + 1) % ids.count], facing: normal) }
        return soup.resource()
    }

    // MARK: Checks (gingham)

    static func inside(_ q: SIMD2<Float>, _ poly: [SIMD2<Float>]) -> Bool {
        var result = false
        var j = poly.count - 1
        for i in poly.indices {
            let a = poly[i], b = poly[j]
            if (a.y > q.y) != (b.y > q.y) && q.x < a.x + (q.y - a.y) * (b.x - a.x) / (b.y - a.y) {
                result.toggle()
            }
            j = i
        }
        return result
    }

    /// Gingham over an outline (metres): squares of side `cell` where one stripe crosses
    /// (`mid`) or two do (`dark`), kept only where a whole square fits `margin` inside the edge.
    /// Each square is (minX, minZ, maxX, maxZ).
    static func checkCells(_ outline: [SIMD2<Float>], cell: Float, margin: Float) -> (mid: [SIMD4<Float>], dark: [SIMD4<Float>]) {
        var p = dedupe(outline)
        guard p.count >= 3, cell > 0 else { return ([], []) }
        if signedArea(p) < 0 { p.reverse() }
        let edge = inset(p, vertexNormals(p), by: margin)
        let xs = edge.map(\.x), zs = edge.map(\.y)
        guard let x0 = xs.min(), let x1 = xs.max(), let z0 = zs.min(), let z1 = zs.max() else { return ([], []) }
        var mid: [SIMD4<Float>] = [], dark: [SIMD4<Float>] = []
        let i0 = Int((x0 / cell).rounded(.down)) - 1, i1 = Int((x1 / cell).rounded(.up)) + 1
        let j0 = Int((z0 / cell).rounded(.down)) - 1, j1 = Int((z1 / cell).rounded(.up)) + 1
        for i in i0...i1 {
            for j in j0...j1 {
                let across = i % 2 == 0, along = j % 2 == 0
                guard across || along else { continue }
                let r = SIMD4<Float>(Float(i) * cell, Float(j) * cell, Float(i + 1) * cell, Float(j + 1) * cell)
                let corners: [SIMD2<Float>] = [[r.x, r.y], [r.z, r.y], [r.z, r.w], [r.x, r.w]]
                guard corners.allSatisfy({ inside($0, edge) }) else { continue }
                if across && along { dark.append(r) } else { mid.append(r) }
            }
        }
        return (mid, dark)
    }

    /// Flat squares facing up at height `y`.
    @MainActor
    static func tiles(_ rects: [SIMD4<Float>], y: Float) -> MeshResource? {
        guard !rects.isEmpty else { return nil }
        var soup = Soup()
        let up = SIMD3<Float>(0, 1, 0)
        for r in rects {
            let a = soup.vertex([r.x, y, r.y], up), b = soup.vertex([r.z, y, r.y], up)
            let c = soup.vertex([r.z, y, r.w], up), d = soup.vertex([r.x, y, r.w], up)
            soup.quad(a, b, c, d)
        }
        return soup.resource()
    }

    // MARK: Lathe

    /// A shape turned about the y-axis from a profile of (radius, y) points, bottom to top.
    @MainActor
    static func lathe(_ profile: [SIMD2<Float>], segments: Int = 32, caps: Bool = true) -> MeshResource? {
        let n = profile.count
        guard n >= 2 else { return nil }
        var soup = Soup()
        var rings: [[UInt32]] = []
        for i in 0..<n {
            let a = profile[max(i - 1, 0)], b = profile[min(i + 1, n - 1)]
            let tangent = b - a
            let n2 = unit2(SIMD2<Float>(tangent.y, -tangent.x))
            let r = profile[i].x, y = profile[i].y
            rings.append((0..<segments).map { s in
                let ang = Float(s) / Float(segments) * 2 * .pi
                return soup.vertex([r * cos(ang), y, r * sin(ang)], [n2.x * cos(ang), n2.y, n2.x * sin(ang)])
            })
        }
        for i in 0..<(n - 1) {
            for s in 0..<segments {
                let s2 = (s + 1) % segments
                soup.quad(rings[i][s], rings[i][s2], rings[i + 1][s2], rings[i + 1][s])
            }
        }
        if caps {
            for (i, up) in [(0, Float(-1)), (n - 1, Float(1))] where profile[i].x > 1e-5 {
                let normal = SIMD3<Float>(0, up, 0)
                let centre = soup.vertex([0, profile[i].y, 0], normal)
                let ring = rings[i].map { soup.vertex(soup.positions[Int($0)], normal) }
                for s in 0..<segments {
                    soup.triangle(centre, ring[s], ring[(s + 1) % segments], facing: normal)
                }
            }
        }
        return soup.resource()
    }

    // MARK: Paths

    /// Points on a circular arc in the plane spanned by `u` and `v` (angles in radians).
    static func arc(centre: SIMD3<Float>, radius: Float, from a0: Float, to a1: Float, u: SIMD3<Float>,
                    v: SIMD3<Float>, segments: Int = 24) -> [SIMD3<Float>] {
        (0...segments).map { i in
            let a = a0 + (a1 - a0) * Float(i) / Float(segments)
            return centre + u * (cos(a) * radius) + v * (sin(a) * radius)
        }
    }
}

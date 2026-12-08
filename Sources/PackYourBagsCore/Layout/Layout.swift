import Foundation

/// How an object rests on the table.
public enum RestPose: String, Sendable {
    /// Items and Level 2 bags, lying flat as modelled.
    case flat
    /// Level 1 bags standing upright.
    case standing
    /// Suitcases lying opened up like a book, lid beside the base (in flatlays, and when opened).
    case open
}

/// Where one object goes. Coordinates are metres on the table: x to the right,
/// z towards the viewer; (x, z) is the centre of the object's footprint.
public struct Placement: Equatable, Sendable {
    public var objectID: UUID
    public var x: Double
    public var z: Double
    /// Height of the surface it rests on: the table, or a cluster's platform.
    public var y: Double = 0
    public var pose: RestPose
    public var footprintWidth: Double
    public var footprintDepth: Double
    public var height: Double

    public func contains(x px: Double, z pz: Double, margin: Double = 0) -> Bool {
        abs(px - x) <= footprintWidth / 2 + margin && abs(pz - z) <= footprintDepth / 2 + margin
    }
}

/// A labelled area on the table: a group in the flatlay, or a place to drop things.
public struct LayoutRegion: Equatable, Sendable, Identifiable {
    public enum LabelEdge: Sendable { case back, front }

    public var id: String
    public var title: String
    public var subtitle: String
    public var minX: Double
    public var minZ: Double
    public var width: Double
    public var depth: Double
    /// Where an object dropped here goes, if anywhere.
    public var dropTarget: Location?
    /// Labels go on the edge nearest the viewer, so the objects never hide them.
    public var labelEdge: LabelEdge
    /// Drawn as a flat "drop here" zone rather than a raised grey platform.
    public var isDropZone: Bool

    public var maxX: Double { minX + width }
    public var maxZ: Double { minZ + depth }
    public var centreX: Double { minX + width / 2 }
    public var centreZ: Double { minZ + depth / 2 }

    public func contains(x: Double, z: Double) -> Bool {
        x >= minX && x <= maxX && z >= minZ && z <= maxZ
    }
}

public struct SceneLayout: Equatable, Sendable {
    public var placements: [Placement]
    public var regions: [LayoutRegion]
    public var minX: Double
    public var minZ: Double
    public var maxX: Double
    public var maxZ: Double
    public var maxHeight: Double

    public static let empty = SceneLayout(placements: [], regions: [], minX: -0.5, minZ: -0.4, maxX: 0.5, maxZ: 0.4,
                                          maxHeight: 0)

    public func placement(for id: UUID) -> Placement? {
        placements.first { $0.objectID == id }
    }
}

public enum FlatlayGrouping: String, CaseIterable, Sendable {
    case byBag, byCategory, byOwner

    public var displayName: String {
        switch self {
        case .byBag: return "By bag"
        case .byCategory: return "By category"
        case .byOwner: return "By owner"
        }
    }
}

public enum LayoutEngine {
    static let gap = 0.03
    static let padding = 0.05
    /// Room for the label, along the front edge of a cluster.
    static let footer = 0.07
    static let groupGap = 0.12
    /// How high a cluster's platform is; everything on it is raised by this much.
    public static let platformHeight = 0.014

    /// Footprint and height in metres for an object in a pose.
    public static func posedSize(_ o: PackObject, _ pose: RestPose) -> (width: Double, depth: Double, height: Double) {
        let d = o.dimensions
        let stack = Double(min(max(o.quantity, 1), 5))
        let w = max(d.width, 3) / 100, dp = max(d.depth, 3) / 100, h = max(d.height, 0.2) / 100
        switch pose {
        case .flat: return (w, dp, h * stack)
        case .standing: return (w, dp, h)
        case .open: return (2 * w + 0.015, h, dp / 2)
        }
    }

    /// Level 1 bags stand, as they would when packed, except suitcases, which lie open
    /// unless `closed` (the packed view's row of bags).
    static func restingPose(_ o: PackObject, closed: Bool = false) -> RestPose {
        guard o.level == .bag1 else { return .flat }
        return o.kind == .suitcase && !closed ? .open : .standing
    }

    // MARK: Packing rectangles into rows

    struct Packed {
        var origins: [Int: (x: Double, z: Double)]
        var width: Double
        var depth: Double
    }

    /// Places rectangles left to right in rows no wider than `maxRowWidth`, keeping their order.
    static func shelfPack(_ sizes: [(w: Double, d: Double)], maxRowWidth: Double, gap: Double) -> Packed {
        var origins: [Int: (x: Double, z: Double)] = [:]
        var x = 0.0, z = 0.0, rowDepth = 0.0, width = 0.0
        for (i, s) in sizes.enumerated() {
            if x > 0 && x + s.w > maxRowWidth {
                z += rowDepth + gap
                x = 0
                rowDepth = 0
            }
            origins[i] = (x, z)
            x += s.w + gap
            rowDepth = max(rowDepth, s.d)
            width = max(width, x - gap)
        }
        return Packed(origins: origins, width: width, depth: sizes.isEmpty ? 0 : z + rowDepth)
    }

    // MARK: Groups

    struct Group {
        var id: String
        var title: String
        var subtitle: String = ""
        var members: [(PackObject, RestPose)]
        var dropTarget: Location?
    }

    /// Lays out a group's members in tidy rows (biggest first, bags before the rest) and
    /// returns the placements relative to the group's top-left corner, plus the group's size.
    static func layOut(_ g: Group) -> (placements: [Placement], width: Double, depth: Double) {
        let sorted = g.members.enumerated().sorted { a, b in
            let ra = rank(a.element.0), rb = rank(b.element.0)
            if ra != rb { return ra < rb }
            let sa = posedSize(a.element.0, a.element.1), sb = posedSize(b.element.0, b.element.1)
            let areaA = sa.width * sa.depth, areaB = sb.width * sb.depth
            return areaA != areaB ? areaA > areaB : a.offset < b.offset
        }.map(\.element)
        let sizes = sorted.map { posedSize($0.0, $0.1) }
        let area = sizes.reduce(0.0) { $0 + ($1.width + gap) * ($1.depth + gap) }
        let widest = sizes.map(\.width).max() ?? 0
        let maxRow = max(widest, max(0.45, area.squareRoot() * 1.35))
        let packed = shelfPack(sizes.map { (w: $0.width, d: $0.depth) }, maxRowWidth: maxRow, gap: gap)
        let titleWidth = Double(max(g.title.count, g.subtitle.count / 2)) * 0.021 + 0.05
        let width = max(packed.width + 2 * padding, titleWidth, 0.35)
        let depth = max(packed.depth, 0.12) + 2 * padding + footer
        var out: [Placement] = []
        for (i, m) in sorted.enumerated() {
            let s = sizes[i]
            let o = packed.origins[i] ?? (0, 0)
            out.append(Placement(objectID: m.0.id, x: padding + o.x + s.width / 2, z: padding + o.z + s.depth / 2,
                                 y: platformHeight, pose: m.1, footprintWidth: s.width, footprintDepth: s.depth,
                                 height: s.height))
        }
        return (out, width, depth)
    }

    static func rank(_ o: PackObject) -> Int {
        switch o.level {
        case .bag1: return 0
        case .bag2: return 1
        case .item: return 2
        }
    }

    /// Arranges whole groups in rows and builds the scene.
    static func arrange(_ groups: [Group], originX: Double = 0, originZ: Double = 0,
                        into layout: inout SceneLayout) {
        let laid = groups.map { layOut($0) }
        let area = laid.reduce(0.0) { $0 + ($1.width + groupGap) * ($1.depth + groupGap) }
        let widest = laid.map(\.width).max() ?? 0
        let maxRow = max(widest, area.squareRoot() * 1.6)
        let packed = shelfPack(laid.map { (w: $0.width, d: $0.depth) }, maxRowWidth: maxRow, gap: groupGap)
        for (i, g) in groups.enumerated() {
            let o = packed.origins[i] ?? (0, 0)
            let gx = originX + o.x, gz = originZ + o.z
            layout.regions.append(LayoutRegion(id: g.id, title: g.title, subtitle: g.subtitle, minX: gx, minZ: gz,
                                               width: laid[i].width, depth: laid[i].depth, dropTarget: g.dropTarget,
                                               labelEdge: .front, isDropZone: false))
            for var p in laid[i].placements {
                p.x += gx
                p.z += gz
                layout.placements.append(p)
            }
        }
    }

    static func finish(_ layout: inout SceneLayout) {
        var xs: [Double] = [], zs: [Double] = []
        for p in layout.placements {
            xs += [p.x - p.footprintWidth / 2, p.x + p.footprintWidth / 2]
            zs += [p.z - p.footprintDepth / 2, p.z + p.footprintDepth / 2]
        }
        for r in layout.regions {
            xs += [r.minX, r.maxX]
            zs += [r.minZ, r.maxZ]
        }
        guard let minX = xs.min(), let maxX = xs.max(), let minZ = zs.min(), let maxZ = zs.max() else {
            layout = .empty
            return
        }
        layout.minX = minX
        layout.maxX = maxX
        layout.minZ = minZ
        layout.maxZ = maxZ
        layout.maxHeight = layout.placements.map(\.height).max() ?? 0
    }

    // MARK: Flatlay

    /// Every object in the trip laid out flat, grouped.
    public static func flatlay(_ trip: Trip, grouping: FlatlayGrouping) -> SceneLayout {
        var layout = SceneLayout(placements: [], regions: [], minX: 0, minZ: 0, maxX: 0, maxZ: 0, maxHeight: 0)
        func members(_ list: [PackObject]) -> [(PackObject, RestPose)] {
            list.map { ($0, restingPose($0)) }
        }
        var groups: [Group] = []
        switch grouping {
        case .byBag:
            for bag in trip.rootBags {
                groups.append(Group(id: "bag-\(bag.id)", title: bag.displayName,
                                    subtitle: weightSubtitle(trip, bag.id),
                                    members: members([bag] + trip.descendants(of: bag.id)), dropTarget: .inside(bag.id)))
            }
            for t in trip.travellers {
                let worn = trip.worn(by: t.id).flatMap { [$0] + trip.descendants(of: $0.id) }
                groups.append(Group(id: "worn-\(t.id)", title: "Worn by \(t.name)", members: members(worn),
                                    dropTarget: .worn(t.id)))
            }
            let loose = trip.unpackedObjects.filter { $0.level != .bag1 }.flatMap { [$0] + trip.descendants(of: $0.id) }
            groups.append(Group(id: "unpacked", title: "Not packed yet", members: members(loose), dropTarget: .unpacked))
        case .byCategory:
            for cat in ObjectCategory.allCases {
                let list = trip.objects.filter { $0.kind.category == cat }
                if !list.isEmpty {
                    groups.append(Group(id: "cat-\(cat.rawValue)", title: cat.displayName, members: members(list)))
                }
            }
        case .byOwner:
            for t in trip.travellers {
                let list = trip.objects.filter { $0.ownerID == t.id }
                if !list.isEmpty { groups.append(Group(id: "owner-\(t.id)", title: t.name, members: members(list))) }
            }
            let shared = trip.objects.filter { $0.ownerID == nil || trip.traveller($0.ownerID) == nil }
            if !shared.isEmpty { groups.append(Group(id: "owner-none", title: "Shared", members: members(shared))) }
        }
        arrange(groups, into: &layout)
        finish(&layout)
        return layout
    }

    static func weightSubtitle(_ trip: Trip, _ bagID: UUID) -> String {
        let unit = trip.settings.weightUnit
        var s = WeightFormat.string(grams: trip.estimatedCurrentGrams(bagID), unit: unit, alwaysLarge: true)
        if let limit = trip.weightLimitGrams(bagID) {
            s += " of " + WeightFormat.string(grams: limit, unit: unit, alwaysLarge: true)
        }
        return s
    }

    // MARK: Packed

    /// The packed view: Level 1 bags standing in a row (closed), with what's worn and what's
    /// not packed yet in front. With `focus`, the contents of that bag instead, laid out flat,
    /// with its own Level 2 bags closed.
    public static func packed(_ trip: Trip, focus: UUID?) -> SceneLayout {
        if let focus, let container = trip.object(focus), container.isBag {
            return packedInside(trip, container)
        }
        var layout = SceneLayout(placements: [], regions: [], minX: 0, minZ: 0, maxX: 0, maxZ: 0, maxHeight: 0)
        // The row of bags.
        var x = 0.0
        var deepest = 0.0
        for bag in trip.rootBags {
            let s = posedSize(bag, .standing)
            layout.placements.append(Placement(objectID: bag.id, x: x + s.width / 2, z: 0, y: platformHeight,
                                               pose: .standing, footprintWidth: s.width, footprintDepth: s.depth,
                                               height: s.height))
            let w = max(s.width + 0.08, 0.3)
            layout.regions.append(LayoutRegion(id: "bag-\(bag.id)", title: bag.displayName,
                                               subtitle: weightSubtitle(trip, bag.id),
                                               minX: x + s.width / 2 - w / 2, minZ: -s.depth / 2 - 0.04, width: w,
                                               depth: s.depth + 0.04 + 0.12, dropTarget: .inside(bag.id),
                                               labelEdge: .front, isDropZone: false))
            x += max(s.width, 0.22) + 0.16
            deepest = max(deepest, s.depth)
        }
        // Re-centre the row on x = 0.
        let shift = -(x - 0.16) / 2
        for i in layout.placements.indices { layout.placements[i].x += shift }
        for i in layout.regions.indices { layout.regions[i].minX += shift }

        // In front: worn things, and things not packed yet (organisers closed).
        var groups: [Group] = []
        for t in trip.travellers {
            groups.append(Group(id: "worn-\(t.id)", title: "Worn by \(t.name)",
                                members: trip.worn(by: t.id).map { ($0, RestPose.flat) }, dropTarget: .worn(t.id)))
        }
        let loose = trip.unpackedObjects.filter { $0.level != .bag1 }
        groups.append(Group(id: "unpacked", title: "Not packed yet", members: loose.map { ($0, RestPose.flat) },
                            dropTarget: .unpacked))
        var front = SceneLayout(placements: [], regions: [], minX: 0, minZ: 0, maxX: 0, maxZ: 0, maxHeight: 0)
        arrange(groups, into: &front)
        let frontWidth = front.regions.map(\.maxX).max() ?? 0
        let startZ = deepest / 2 + 0.24
        for var p in front.placements {
            p.x -= frontWidth / 2
            p.z += startZ
            layout.placements.append(p)
        }
        for var r in front.regions {
            r.minX -= frontWidth / 2
            r.minZ += startZ
            layout.regions.append(r)
        }
        finish(&layout)
        return layout
    }

    static func packedInside(_ trip: Trip, _ container: PackObject) -> SceneLayout {
        var layout = SceneLayout(placements: [], regions: [], minX: 0, minZ: 0, maxX: 0, maxZ: 0, maxHeight: 0)
        // The container itself, on the left (a suitcase lies open).
        let pose = restingPose(container)
        let cs = posedSize(container, pose)
        let contents = trip.children(of: container.id).map { ($0, restingPose($0)) }
        let group = Group(id: "inside-\(container.id)", title: "Inside \(container.displayName)",
                          subtitle: container.isBag ? weightSubtitle(trip, container.id) : "",
                          members: contents, dropTarget: .inside(container.id))
        let laid = layOut(group)
        let regionZ = -laid.depth / 2
        layout.placements.append(Placement(objectID: container.id, x: -cs.width / 2 - 0.1, z: 0, pose: pose,
                                           footprintWidth: cs.width, footprintDepth: cs.depth, height: cs.height))
        layout.regions.append(LayoutRegion(id: group.id, title: group.title, subtitle: group.subtitle, minX: 0,
                                           minZ: regionZ, width: laid.width, depth: laid.depth,
                                           dropTarget: .inside(container.id), labelEdge: .back, isDropZone: false))
        for var p in laid.placements {
            p.z += regionZ
            layout.placements.append(p)
        }
        // Drop zones on the right: up one level, and out of the bag altogether.
        var zoneZ = regionZ
        let zoneX = laid.width + 0.1
        if let parentID = container.location.containerID, let parent = trip.object(parentID) {
            layout.regions.append(LayoutRegion(id: "up-\(parentID)", title: "Move to \(parent.displayName)", subtitle: "",
                                               minX: zoneX, minZ: zoneZ, width: 0.34, depth: 0.2,
                                               dropTarget: .inside(parentID), labelEdge: .back, isDropZone: true))
            zoneZ += 0.26
        }
        layout.regions.append(LayoutRegion(id: "take-out", title: "Take out", subtitle: "Not packed yet",
                                           minX: zoneX, minZ: zoneZ, width: 0.34, depth: 0.2, dropTarget: .unpacked,
                                           labelEdge: .back, isDropZone: true))
        finish(&layout)
        return layout
    }

    /// Where an object dropped at (x, z) should go: onto a bag in view, or into a region.
    public static func dropTarget(in layout: SceneLayout, trip: Trip, x: Double, z: Double,
                                  dragging objectID: UUID) -> Location? {
        let bags = layout.placements.filter { p in
            p.objectID != objectID && (trip.object(p.objectID)?.isBag ?? false) && !trip.isInside(p.objectID, objectID)
        }
        // Smallest bag under the point first, so a pouch on top of a suitcase wins.
        if let bag = bags.filter({ $0.contains(x: x, z: z, margin: 0.01) })
            .min(by: { $0.footprintWidth * $0.footprintDepth < $1.footprintWidth * $1.footprintDepth }) {
            return .inside(bag.objectID)
        }
        let regions = layout.regions.filter { $0.dropTarget != nil && $0.contains(x: x, z: z) }
        return regions.min(by: { $0.width * $0.depth < $1.width * $1.depth })?.dropTarget
    }
}

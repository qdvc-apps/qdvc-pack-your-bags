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

/// Where a dropped object goes: a place, and optionally one of that place's named clusters.
public struct DropDestination: Equatable, Hashable, Sendable {
    public var location: Location
    public var clusterID: UUID?

    public init(_ location: Location, cluster: UUID? = nil) {
        self.location = location
        self.clusterID = cluster
    }
}

/// A labelled area on the table: a group in the flatlay, or a place to drop things.
/// Areas nest: a checked or cabin luggage mat (level 0) holds clusters (level 1), which hold
/// sub-clusters (level 2 and deeper). Each stands on the surface of the one around it.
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
    /// The named cluster an object dropped here joins, if any.
    public var dropCluster: UUID? = nil
    /// Labels go on the edge nearest the viewer, so the objects never hide them.
    public var labelEdge: LabelEdge
    /// Drawn as a flat "drop here" zone rather than a raised grey platform.
    public var isDropZone: Bool
    /// 0: a checked or cabin luggage mat; 1: a cluster; 2 and up: sub-clusters.
    public var level: Int = 1
    /// Height of the surface the platform stands on.
    public var baseY: Double = 0
    public var thickness: Double = LayoutEngine.platformHeight

    public var maxX: Double { minX + width }
    public var maxZ: Double { minZ + depth }
    public var centreX: Double { minX + width / 2 }
    public var centreZ: Double { minZ + depth / 2 }
    /// The platform's top, where its objects and label rest.
    public var surfaceY: Double { isDropZone ? 0 : baseY + thickness }
    public var destination: DropDestination? { dropTarget.map { DropDestination($0, cluster: dropCluster) } }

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
    /// How high a cluster's platform is.
    public static let platformHeight = 0.014

    /// Spacing, label room and platform thickness for each level of nesting.
    struct Style {
        var pad: Double
        var footer: Double
        var thickness: Double
        var columnGap: Double
        var rowGap: Double
        var rowFactor: Double
        var minWidth: Double
        var minDepth: Double
        var titleSize: Double
        var subtitleSize: Double
    }

    static let rootStyle = Style(pad: 0, footer: 0, thickness: 0, columnGap: 0.24, rowGap: 0.26, rowFactor: 1.6,
                                 minWidth: 0, minDepth: 0, titleSize: 0, subtitleSize: 0)

    static func style(level: Int) -> Style {
        switch level {
        case ..<1:
            return Style(pad: 0.07, footer: 0.13, thickness: 0.005, columnGap: 0.16, rowGap: 0.2, rowFactor: 1.7,
                         minWidth: 0.6, minDepth: 0.2, titleSize: titleSize(level: 0), subtitleSize: subtitleSize(level: 0))
        case 1:
            return Style(pad: 0.05, footer: 0.095, thickness: platformHeight, columnGap: 0.035, rowGap: 0.035,
                         rowFactor: 1.35, minWidth: 0.36, minDepth: 0.12, titleSize: titleSize(level: 1),
                         subtitleSize: subtitleSize(level: 1))
        default:
            return Style(pad: 0.028, footer: 0.062, thickness: 0.008, columnGap: 0.03, rowGap: 0.03, rowFactor: 1.3,
                         minWidth: 0.2, minDepth: 0.07, titleSize: titleSize(level: 2), subtitleSize: subtitleSize(level: 2))
        }
    }

    /// Label sizes in metres (the 3D view draws them at these sizes).
    public static func titleSize(level: Int) -> Double { level <= 0 ? 0.064 : (level == 1 ? 0.045 : 0.031) }
    public static func subtitleSize(level: Int) -> Double { level <= 0 ? 0.042 : (level == 1 ? 0.032 : 0.023) }
    /// Room along a region's front edge for its label.
    public static func footer(level: Int) -> Double { style(level: level).footer }

    /// Roughly how wide a label is, so a platform can be made wide enough for it.
    static func labelWidth(_ title: String, _ subtitle: String, _ st: Style) -> Double {
        var w = Double(title.count) * st.titleSize * 0.6 + 0.06
        if !subtitle.isEmpty { w += Double(subtitle.count) * st.subtitleSize * 0.56 + 0.03 }
        return w
    }

    /// In the angled view, something of height h hides about 0.8 h of the table behind it, so
    /// rows are spaced at least that far apart and the labels behind stay readable.
    static let occlusion = 0.8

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
    /// unless `closed` (the packed view's bags).
    static func restingPose(_ o: PackObject, closed: Bool = false) -> RestPose {
        guard o.level == .bag1 else { return .flat }
        return o.kind == .suitcase && !closed ? .open : .standing
    }

    // MARK: Nodes: objects and groups of them

    indirect enum Node {
        case object(PackObject, RestPose)
        case group(Group)
    }

    struct Group {
        var id: String
        var title: String
        var subtitle: String = ""
        var level: Int
        var members: [Node]
        var drop: DropDestination?
        /// The bag whose contents this group shows, if it's a bag's cluster.
        var object: UUID? = nil
        /// Members stay in the order given (trip order) rather than being sorted by size, so the
        /// luggage mats and the clusters on the table don't swap places when their contents change.
        var keepsOrder = false
    }

    /// Which members of each group went in which row, by group ID and member key (`key(_:)`).
    /// The packed view follows the flatlay's, so switching views keeps things in the same rows
    /// and order instead of shuffling them.
    typealias Arrangement = [String: [[String]]]

    /// A member's key in an arrangement: an object's ID, or for a bag's cluster, the bag's ID, so a
    /// bag matches itself whether it's shown with its contents (a group) or closed (an object).
    static func key(_ node: Node) -> String {
        switch node {
        case .object(let o, _): return o.id.uuidString
        case .group(let g): return g.object?.uuidString ?? g.id
        }
    }

    /// A node laid out with its top-left corner at the origin.
    struct Laid {
        var placements: [Placement]
        var regions: [LayoutRegion]
        var width: Double
        var depth: Double
        /// How far behind its back edge it can hide the table (and labels) in the angled view.
        var hide: Double
        /// The rows chosen for this group and every group inside it.
        var arrangement: Arrangement = [:]
    }

    static func layOut(_ node: Node, hints: Arrangement = [:]) -> Laid {
        switch node {
        case .object(let o, let pose):
            let s = posedSize(o, pose)
            let p = Placement(objectID: o.id, x: s.width / 2, z: s.depth / 2, y: 0, pose: pose,
                              footprintWidth: s.width, footprintDepth: s.depth, height: s.height)
            return Laid(placements: [p], regions: [], width: s.width, depth: s.depth, hide: occlusion * s.height)
        case .group(let g):
            return layOut(g, root: false, hints: hints)
        }
    }

    static func sortRank(_ node: Node) -> Int {
        switch node {
        case .object(let o, _): return o.level == .bag1 ? 0 : 2
        case .group: return 1
        }
    }

    /// Lays out a group's members in rows (a Level 1 bag first, then clusters, then the rest;
    /// tall things to the back, then the biggest first, unless the group `keepsOrder`), on a
    /// platform with the label along the front edge. Where `hints` has rows for the group (the
    /// flatlay's, when laying out the packed view), the members found there keep those rows.
    static func layOut(_ g: Group, root: Bool, hints: Arrangement = [:]) -> Laid {
        let st = root ? rootStyle : style(level: g.level)
        let laid = g.members.map { layOut($0, hints: hints) }
        // Tall things go to the back (so they hide nothing), then the biggest first.
        func tallness(_ i: Int) -> Int { Int((laid[i].hide / 0.1).rounded(.down)) }
        let order: [Int]
        if g.keepsOrder {
            order = Array(g.members.indices)
        } else {
            order = g.members.indices.sorted { a, b in
                let ra = sortRank(g.members[a]), rb = sortRank(g.members[b])
                if ra != rb { return ra < rb }
                let ta = tallness(a), tb = tallness(b)
                if ta != tb { return ta > tb }
                let areaA = laid[a].width * laid[a].depth, areaB = laid[b].width * laid[b].depth
                return abs(areaA - areaB) > 1e-9 ? areaA > areaB : a < b
            }
        }
        // Rows, left to right.
        let area = laid.reduce(0.0) { $0 + ($1.width + st.columnGap) * ($1.depth + st.rowGap) }
        let widest = laid.map(\.width).max() ?? 0
        let maxRow = max(widest, max(root ? 0 : st.minWidth, area.squareRoot() * st.rowFactor))
        var rows: [[Int]] = []
        var x = 0.0
        // The rows from the hints first, with the members that are still here.
        var hinted = Set<Int>()
        if let hint = hints[g.id] {
            var index: [String: Int] = [:]
            for i in g.members.indices { index[key(g.members[i])] = i }
            for keys in hint {
                let row = keys.compactMap { index[$0] }.filter { !hinted.contains($0) }
                guard !row.isEmpty else { continue }
                rows.append(row)
                hinted.formUnion(row)
            }
            if let last = rows.last { x = last.reduce(0.0) { $0 + laid[$1].width + st.columnGap } }
        }
        // Then everything else, filling rows up to the row width.
        for i in order where !hinted.contains(i) {
            if rows.isEmpty || (x > 0 && x + laid[i].width > maxRow) {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append(i)
            x += laid[i].width + st.columnGap
        }
        // Each row far enough behind the next that the next row's tall things don't hide its labels.
        var origins: [Int: (x: Double, z: Double)] = [:]
        var z = 0.0, packedWidth = 0.0, packedDepth = 0.0
        for (r, row) in rows.enumerated() {
            if r > 0 {
                // Only clusters have labels to keep clear; a row of plain things needs the usual gap.
                let labelled = rows[r - 1].contains { if case .group = g.members[$0] { return true } else { return false } }
                let hiding = labelled ? (row.map { laid[$0].hide }.max() ?? 0) : 0
                z += max(st.rowGap, hiding)
            }
            var rx = 0.0, depth = 0.0
            for i in row {
                origins[i] = (rx, z)
                rx += laid[i].width + st.columnGap
                depth = max(depth, laid[i].depth)
            }
            packedWidth = max(packedWidth, rx - st.columnGap)
            z += depth
            packedDepth = z
        }

        let inset = root ? 0 : st.pad
        let lift = root ? 0 : st.thickness
        var placements: [Placement] = []
        var regions: [LayoutRegion] = []
        var arrangement: Arrangement = [:]
        for part in laid { arrangement.merge(part.arrangement) { first, _ in first } }
        arrangement[g.id] = rows.map { row in row.map { key(g.members[$0]) } }
        for (i, part) in laid.enumerated() {
            let o = origins[i] ?? (0, 0)
            for var p in part.placements {
                p.x += inset + o.x
                p.z += inset + o.z
                p.y += lift
                placements.append(p)
            }
            for var r in part.regions {
                r.minX += inset + o.x
                r.minZ += inset + o.z
                r.baseY += lift
                regions.append(r)
            }
        }
        // A member deep inside hides less of what's behind this group's back edge.
        let hide = laid.indices.map { i in
            laid[i].hide + occlusion * lift - inset - (origins[i]?.z ?? 0)
        }.max() ?? 0
        if root {
            return Laid(placements: placements, regions: regions, width: packedWidth, depth: packedDepth, hide: hide,
                        arrangement: arrangement)
        }
        let width = max(packedWidth + 2 * st.pad, labelWidth(g.title, g.subtitle, st), st.minWidth)
        let depth = st.pad + max(packedDepth, st.minDepth) + st.pad * 0.6 + st.footer
        let own = LayoutRegion(id: g.id, title: g.title, subtitle: g.subtitle, minX: 0, minZ: 0, width: width,
                               depth: depth, dropTarget: g.drop?.location, dropCluster: g.drop?.clusterID,
                               labelEdge: .front, isDropZone: false, level: g.level, baseY: 0,
                               thickness: st.thickness)
        return Laid(placements: placements, regions: [own] + regions, width: width, depth: depth,
                    hide: max(hide, occlusion * st.thickness), arrangement: arrangement)
    }

    /// The table itself: the top-level nodes, kept in the order given.
    static func rootGroup(_ nodes: [Node]) -> Group {
        Group(id: "root", title: "", level: -1, members: nodes, drop: nil, keepsOrder: true)
    }

    /// Lays out the top-level nodes in rows and builds the scene.
    static func scene(_ nodes: [Node], hints: Arrangement = [:]) -> SceneLayout {
        let laid = layOut(rootGroup(nodes), root: true, hints: hints)
        var layout = SceneLayout(placements: laid.placements, regions: laid.regions, minX: 0, minZ: 0, maxX: 0,
                                 maxZ: 0, maxHeight: 0)
        finish(&layout)
        return layout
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
        layout.maxHeight = layout.placements.map { $0.y + $0.height }.max() ?? 0
    }

    // MARK: Building the groups

    static func countText(_ n: Int) -> String { n == 1 ? "1 thing" : "\(n) things" }

    /// The things in a place, as nodes for a group of level `level - 1`: its named clusters (as
    /// groups at `level`), then everything else. With `expand`, a bag with things in it becomes a
    /// sub-cluster showing them; otherwise it's shown closed.
    static func contents(_ trip: Trip, at location: Location, level: Int, expand: Bool) -> [Node] {
        func shown(_ o: PackObject) -> Bool { !(location == .unpacked && o.level == .bag1) }
        var out: [Node] = []
        for c in trip.clusters(at: location) {
            let members = trip.members(ofCluster: c.id).filter(shown)
            out.append(.group(Group(id: "cluster-\(c.id)", title: c.displayName,
                                    subtitle: members.isEmpty ? "Drop things here" : countText(members.count),
                                    level: level,
                                    members: members.map { node(trip, $0, level: level + 1, expand: expand) },
                                    drop: DropDestination(location, cluster: c.id))))
        }
        for o in trip.unclustered(at: location) where shown(o) {
            out.append(node(trip, o, level: level, expand: expand))
        }
        return out
    }

    static func node(_ trip: Trip, _ o: PackObject, level: Int, expand: Bool) -> Node {
        let pose = restingPose(o)
        guard expand, o.isBag, !trip.children(of: o.id).isEmpty else { return .object(o, pose) }
        return .group(Group(id: "bag-\(o.id)", title: o.displayName,
                            subtitle: o.level == .bag1 ? weightSubtitle(trip, o.id) : "",
                            level: level,
                            members: [Node.object(o, pose)] + contents(trip, at: .inside(o.id), level: level + 1, expand: true),
                            drop: DropDestination(.inside(o.id)), object: o.id))
    }

    /// Root bags grouped under "Checked luggage" and "Cabin luggage" mats. `bag` makes each bag's cluster.
    static func luggageClasses(_ trip: Trip, bag: (PackObject) -> Group) -> [Node] {
        LuggageClass.allCases.compactMap { cls -> Node? in
            let bags = trip.rootBags.filter { trip.luggageClass(ofBag: $0.id) == cls }
            guard !bags.isEmpty else { return nil }
            let grams = bags.reduce(0) { $0 + trip.estimatedCurrentGrams($1.id) }
            let count = bags.count == 1 ? "1 bag" : "\(bags.count) bags"
            let weight = WeightFormat.string(grams: grams, unit: trip.settings.weightUnit, alwaysLarge: true)
            return Node.group(Group(id: "class-\(cls.rawValue)", title: cls.groupTitle, subtitle: "\(count) · \(weight)",
                                    level: 0, members: bags.map { Node.group(bag($0)) }, drop: nil, keepsOrder: true))
        }
    }

    // MARK: Flatlay

    /// Every object in the trip laid out flat, grouped. By bag, the bags' clusters sit on
    /// checked and cabin luggage mats, and bags inside them (and named clusters) are sub-clusters.
    public static func flatlay(_ trip: Trip, grouping: FlatlayGrouping) -> SceneLayout {
        scene(flatlayNodes(trip, grouping: grouping))
    }

    /// The rows the flatlay (by bag) puts things in, for the packed view to follow.
    static func flatlayArrangement(_ trip: Trip) -> Arrangement {
        layOut(rootGroup(flatlayNodes(trip, grouping: .byBag)), root: true).arrangement
    }

    static func flatlayNodes(_ trip: Trip, grouping: FlatlayGrouping) -> [Node] {
        var nodes: [Node] = []
        switch grouping {
        case .byBag:
            nodes += luggageClasses(trip) { bag in
                Group(id: "bag-\(bag.id)", title: bag.displayName, subtitle: weightSubtitle(trip, bag.id), level: 1,
                      members: [Node.object(bag, restingPose(bag))]
                          + contents(trip, at: .inside(bag.id), level: 2, expand: true),
                      drop: DropDestination(.inside(bag.id)), object: bag.id)
            }
            for t in trip.travellers {
                nodes.append(.group(Group(id: "worn-\(t.id)", title: "Worn by \(t.name)", level: 1,
                                          members: contents(trip, at: .worn(t.id), level: 2, expand: true),
                                          drop: DropDestination(.worn(t.id)))))
            }
            nodes.append(.group(Group(id: "unpacked", title: "Not packed yet", level: 1,
                                      members: contents(trip, at: .unpacked, level: 2, expand: true),
                                      drop: DropDestination(.unpacked))))
        case .byCategory:
            for cat in ObjectCategory.allCases {
                let list = trip.objects.filter { $0.kind.category == cat }
                if !list.isEmpty {
                    nodes.append(.group(Group(id: "cat-\(cat.rawValue)", title: cat.displayName, level: 1,
                                              members: list.map { .object($0, restingPose($0)) })))
                }
            }
        case .byOwner:
            for t in trip.travellers {
                let list = trip.objects.filter { $0.ownerID == t.id }
                if !list.isEmpty {
                    nodes.append(.group(Group(id: "owner-\(t.id)", title: t.name, level: 1,
                                              members: list.map { .object($0, restingPose($0)) })))
                }
            }
            let shared = trip.objects.filter { $0.ownerID == nil || trip.traveller($0.ownerID) == nil }
            if !shared.isEmpty {
                nodes.append(.group(Group(id: "owner-none", title: "Shared", level: 1,
                                          members: shared.map { .object($0, restingPose($0)) })))
            }
        }
        return nodes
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

    /// The packed view: Level 1 bags standing (closed) on checked and cabin luggage mats, with
    /// what's worn and what's not packed yet beside them, in the same rows and order as in the
    /// flatlay (by bag), so switching views moves things as little as possible. With `focus`, the
    /// contents of that bag instead, laid out flat, with its own bags closed.
    public static func packed(_ trip: Trip, focus: UUID?) -> SceneLayout {
        if let focus, let container = trip.object(focus), container.isBag {
            return packedInside(trip, container)
        }
        var nodes = luggageClasses(trip) { bag in
            Group(id: "bag-\(bag.id)", title: bag.displayName, subtitle: weightSubtitle(trip, bag.id), level: 1,
                  members: [.object(bag, .standing)], drop: DropDestination(.inside(bag.id)), object: bag.id)
        }
        for t in trip.travellers {
            nodes.append(.group(Group(id: "worn-\(t.id)", title: "Worn by \(t.name)", level: 1,
                                      members: contents(trip, at: .worn(t.id), level: 2, expand: false),
                                      drop: DropDestination(.worn(t.id)))))
        }
        nodes.append(.group(Group(id: "unpacked", title: "Not packed yet", level: 1,
                                  members: contents(trip, at: .unpacked, level: 2, expand: false),
                                  drop: DropDestination(.unpacked))))
        return scene(nodes, hints: flatlayArrangement(trip))
    }

    static func packedInside(_ trip: Trip, _ container: PackObject) -> SceneLayout {
        var layout = SceneLayout(placements: [], regions: [], minX: 0, minZ: 0, maxX: 0, maxZ: 0, maxHeight: 0)
        // The container itself, on the left (a suitcase lies open).
        let pose = restingPose(container)
        let cs = posedSize(container, pose)
        let group = Group(id: "inside-\(container.id)", title: "Inside \(container.displayName)",
                          subtitle: container.isBag ? weightSubtitle(trip, container.id) : "", level: 1,
                          members: contents(trip, at: .inside(container.id), level: 2, expand: false),
                          drop: DropDestination(.inside(container.id)))
        let laid = layOut(group, root: false)
        let regionZ = -laid.depth / 2
        layout.placements.append(Placement(objectID: container.id, x: -cs.width / 2 - 0.12, z: 0, pose: pose,
                                           footprintWidth: cs.width, footprintDepth: cs.depth, height: cs.height))
        for var p in laid.placements {
            p.z += regionZ
            layout.placements.append(p)
        }
        for var r in laid.regions {
            r.minZ += regionZ
            layout.regions.append(r)
        }
        // Drop zones on the right: up one level, and out of the bag altogether.
        var zoneZ = regionZ
        let zoneX = laid.width + 0.12
        if let parentID = container.location.containerID, let parent = trip.object(parentID) {
            layout.regions.append(LayoutRegion(id: "up-\(parentID)", title: "Move to \(parent.displayName)",
                                               subtitle: "", minX: zoneX, minZ: zoneZ, width: 0.4, depth: 0.22,
                                               dropTarget: .inside(parentID), labelEdge: .back, isDropZone: true))
            zoneZ += 0.28
        }
        layout.regions.append(LayoutRegion(id: "take-out", title: "Take out", subtitle: "Not packed yet",
                                           minX: zoneX, minZ: zoneZ, width: 0.4, depth: 0.22, dropTarget: .unpacked,
                                           labelEdge: .back, isDropZone: true))
        finish(&layout)
        return layout
    }

    // MARK: Dropping

    /// Where an object dropped at (x, z) should go: onto a bag in view, or into the smallest
    /// region under the point (a sub-cluster before its cluster).
    public static func dropDestination(in layout: SceneLayout, trip: Trip, x: Double, z: Double,
                                       dragging objectID: UUID) -> DropDestination? {
        func allowedBag(_ id: UUID) -> Bool { id != objectID && !trip.isInside(id, objectID) }
        let bags = layout.placements.filter { p in (trip.object(p.objectID)?.isBag ?? false) && allowedBag(p.objectID) }
        // Smallest bag under the point first, so a pouch on top of a suitcase wins.
        if let bag = bags.filter({ $0.contains(x: x, z: z, margin: 0.01) })
            .min(by: { $0.footprintWidth * $0.footprintDepth < $1.footprintWidth * $1.footprintDepth }) {
            return DropDestination(.inside(bag.objectID))
        }
        let regions = layout.regions.filter { r in
            guard let target = r.dropTarget, r.contains(x: x, z: z) else { return false }
            if let c = target.containerID { return allowedBag(c) }
            return true
        }
        return regions.min(by: { $0.width * $0.depth < $1.width * $1.depth })?.destination
    }

    /// The place part of `dropDestination`.
    public static func dropTarget(in layout: SceneLayout, trip: Trip, x: Double, z: Double,
                                  dragging objectID: UUID) -> Location? {
        dropDestination(in: layout, trip: trip, x: x, z: z, dragging: objectID)?.location
    }
}

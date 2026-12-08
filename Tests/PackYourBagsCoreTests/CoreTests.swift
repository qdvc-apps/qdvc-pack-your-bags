import XCTest
@testable import PackYourBagsCore

final class CatalogueTests: XCTestCase {
    func testEveryKindHasInfo() {
        for kind in ObjectKind.allCases {
            XCTAssertFalse(kind.displayName.isEmpty, "\(kind)")
            XCTAssertGreaterThan(kind.defaultWeightGrams(kind.defaultOptions()), 0, "\(kind)")
        }
    }

    func testLevels() {
        XCTAssertEqual(ObjectKind.suitcase.level, .bag1)
        XCTAssertEqual(ObjectKind.pramBag.level, .bag1)
        XCTAssertEqual(ObjectKind.documentFolder.level, .bag2)
        XCTAssertEqual(ObjectKind.travelPram.level, .item)
        XCTAssertTrue(ObjectKind.passport.isDocument)
        XCTAssertFalse(ObjectKind.laptop.isDocument)
    }

    func testNewKindsAndSearch() {
        XCTAssertEqual(ObjectKind.handbag.level, .bag1)
        XCTAssertEqual(ObjectKind.nappies.category, .baby)
        XCTAssertTrue(ObjectKind.nappies.isConsumable)
        XCTAssertEqual(ObjectKind.giftBoxed.category, .gifts)
        XCTAssertTrue(ObjectKind.nappies.matches("diaper"))
        XCTAssertTrue(ObjectKind.travelPram.matches("Stroller"))
        XCTAssertTrue(ObjectKind.travelRouter.matches("wifi"))
        XCTAssertTrue(ObjectKind.babySleepSuit.matches("onesie"))
        XCTAssertTrue(ObjectKind.shirt.matches("clothing"), "Category names match too")
        XCTAssertFalse(ObjectKind.passport.matches("router"))
        XCTAssertTrue(ObjectKind.passport.matches(""), "An empty search shows everything")
        XCTAssertEqual(ObjectKind.smartWatch.colourLabel, "Strap colour")
        XCTAssertEqual(ObjectKind.usbFan.colourLabel, "Accent colour")
        XCTAssertEqual(ObjectKind.waterBottle.colourLabel, "Colour")
        XCTAssertEqual(ObjectKind.babyHat.colourLabel, "Colour")
        XCTAssertNil(ObjectKind.passport.colourLabel)
        var t = Trip()
        let handbag = t.add(.handbag)
        let gift = t.add(.giftBoxed, at: .inside(handbag))
        XCTAssertEqual(t.object(gift)?.location, .inside(handbag))
    }

    func testVariantsChangeWeightAndSize() {
        var o = ObjectOptions()
        o.suitcaseSize = .cabin
        XCTAssertEqual(ObjectKind.suitcase.defaultWeightGrams(o), 2400)
        XCTAssertEqual(ObjectKind.suitcase.dimensions(o).height, 55)
        o.outerwear = .coat
        XCTAssertEqual(ObjectKind.outerwear.defaultWeightGrams(o), 1500)
        XCTAssertEqual(PackObject(kind: .outerwear, options: o).name, "Coat")
    }
}

final class WeightFormatTests: XCTestCase {
    func testParse() {
        XCTAssertEqual(WeightFormat.parse("12.4", defaultUnit: .kilograms), 12400)
        XCTAssertEqual(WeightFormat.parse("12,4 kg", defaultUnit: .kilograms), 12400)
        XCTAssertEqual(WeightFormat.parse("850g", defaultUnit: .kilograms), 850)
        XCTAssertEqual(WeightFormat.parse("850 g", defaultUnit: .pounds), 850)
        XCTAssertEqual(WeightFormat.parse("1 lb", defaultUnit: .kilograms), 454)
        XCTAssertEqual(WeightFormat.parse("2", defaultUnit: .pounds), 907)
        XCTAssertNil(WeightFormat.parse("", defaultUnit: .kilograms))
        XCTAssertNil(WeightFormat.parse("heavy", defaultUnit: .kilograms))
        XCTAssertNil(WeightFormat.parse("-3", defaultUnit: .kilograms))
    }

    func testFormat() {
        XCTAssertEqual(WeightFormat.string(grams: 850, unit: .kilograms), "850 g")
        XCTAssertEqual(WeightFormat.string(grams: 12_400, unit: .kilograms), "12.4 kg")
        XCTAssertEqual(WeightFormat.string(grams: 870, unit: .kilograms, alwaysLarge: true), "0.9 kg")
        XCTAssertEqual(WeightFormat.delta(grams: 600, unit: .kilograms), "+600 g")
        XCTAssertEqual(WeightFormat.delta(grams: -1200, unit: .kilograms), "−1.2 kg")
        XCTAssertEqual(WeightFormat.plainNumber(grams: 23_000, unit: .kilograms), "23")
        XCTAssertEqual(WeightFormat.plainNumber(grams: 12_450, unit: .kilograms), "12.45")
    }
}

final class HierarchyTests: XCTestCase {
    func testContainmentRules() throws {
        var t = Trip()
        let suitcase = t.add(.suitcase)
        let backpack = t.add(.backpack)
        let pouch = t.add(.pouch)
        let folder = t.add(.documentFolder)
        let shirt = t.add(.shirt)
        let passport = t.add(.passport)

        XCTAssertTrue(t.canPlace(shirt, at: .inside(pouch)).isAllowed)
        XCTAssertTrue(t.canPlace(shirt, at: .inside(suitcase)).isAllowed)
        XCTAssertTrue(t.canPlace(pouch, at: .inside(suitcase)).isAllowed)
        XCTAssertFalse(t.canPlace(pouch, at: .inside(folder)).isAllowed, "Level 2 only inside Level 1")
        XCTAssertFalse(t.canPlace(shirt, at: .inside(folder)).isAllowed, "Folder holds documents only")
        XCTAssertTrue(t.canPlace(passport, at: .inside(folder)).isAllowed)
        XCTAssertFalse(t.canPlace(shirt, at: .inside(passport)).isAllowed, "Items aren't containers")
        XCTAssertTrue(t.canPlace(backpack, at: .inside(suitcase)).isAllowed, "Level 1 in Level 1")
        XCTAssertFalse(t.canPlace(suitcase, at: .inside(suitcase)).isAllowed)

        try t.move(backpack, to: .inside(suitcase))
        XCTAssertFalse(t.canPlace(suitcase, at: .inside(backpack)).isAllowed, "No cycles")
        XCTAssertThrowsError(try t.move(shirt, to: .inside(folder)))
        XCTAssertEqual(t.object(shirt)?.location, .unpacked)
    }

    func testWornAndPaths() throws {
        var t = Trip()
        let alice = Traveller(name: "Alice")
        t.travellers = [alice]
        let backpack = t.add(.backpack)
        let folder = t.add(.documentFolder, at: .inside(backpack))
        let passport = t.add(.passport, name: "Alice's passport", at: .inside(folder))
        let jacket = t.add(.outerwear, at: .worn(alice.id))

        XCTAssertEqual(t.object(folder)?.location, .inside(backpack))
        XCTAssertEqual(t.pathText(of: passport), "Backpack › Document folder › Alice's passport")
        XCTAssertEqual(t.pathText(of: jacket), "Worn by Alice › Jacket")
        XCTAssertEqual(t.carryingBag(of: passport)?.id, backpack)
        XCTAssertFalse(t.canPlace(backpack, at: .worn(alice.id)).isAllowed)
        XCTAssertEqual(t.search("passport").map(\.objectID), [passport])
        XCTAssertEqual(t.search("ALICE").count, 1, "Matches names, not owners unless set")

        t.removeTraveller(alice.id)
        XCTAssertEqual(t.object(jacket)?.location, .unpacked)
    }

    func testRemoveBagUnpacksContents() {
        var t = Trip()
        let pouch = t.add(.pouch)
        let comb = t.add(.comb, at: .inside(pouch))
        t.remove(pouch)
        XCTAssertNil(t.object(pouch))
        XCTAssertEqual(t.object(comb)?.location, .unpacked)
    }
}

final class WeightTests: XCTestCase {
    func makeTrip() -> (Trip, suitcase: UUID, backpack: UUID, laptop: UUID) {
        var t = Trip()
        let flight = Flight(airline: "QDVC Air", label: "PER → SIN")
        t.flights = [flight]
        let checked = BagAllowance(flightID: flight.id, name: "Checked bag", kind: .checked, maxWeightGrams: 7000)
        let cabin = BagAllowance(flightID: flight.id, name: "Cabin bag", kind: .cabin, maxWeightGrams: 7000)
        t.allowances = [checked, cabin]
        let suitcase = t.add(.suitcase)  // 3.6 kg
        let backpack = t.add(.backpack)  // 0.9 kg
        t.match(bag: suitcase, flight: flight.id, to: checked.id)
        t.match(bag: backpack, flight: flight.id, to: cabin.id)
        let laptop = t.add(.laptop, at: .inside(suitcase))  // 1.4 kg
        let shirts = t.add(.shirt, at: .inside(suitcase))
        if let i = t.index(of: shirts) { t.objects[i].quantity = 10 }  // 2 kg
        return (t, suitcase, backpack, laptop)
    }

    func testForecastAndStatus() {
        let (t, suitcase, backpack, _) = makeTrip()
        XCTAssertEqual(t.forecastGrams(suitcase), 3600 + 1400 + 2000)
        XCTAssertEqual(t.weightLimitGrams(suitcase), 7000)
        XCTAssertEqual(t.gaugeStatus(bag: suitcase), .near)
        XCTAssertEqual(t.gaugeStatus(bag: backpack), .ok)
        XCTAssertEqual(t.headroomGrams(backpack), 6100)
    }

    func testMatchReplacesAllowanceForSameFlight() {
        var (t, suitcase, _, _) = makeTrip()
        let flight = t.flights[0].id
        t.match(bag: suitcase, flight: flight, to: t.allowances[1].id)
        XCTAssertEqual(t.object(suitcase)?.allowanceIDs, [t.allowances[1].id])
        t.match(bag: suitcase, flight: flight, to: nil)
        XCTAssertEqual(t.object(suitcase)?.allowanceIDs, [])
    }

    func testWeighInsAdjustTheEstimate() {
        var (t, suitcase, _, laptop) = makeTrip()
        t.recordWeighIn(bag: suitcase, grams: 7400, at: Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(t.estimatedCurrentGrams(suitcase), 7400)
        XCTAssertEqual(t.gaugeStatus(bag: suitcase), .over)
        try? t.move(laptop, to: .unpacked)
        XCTAssertEqual(t.estimatedCurrentGrams(suitcase), 6000, "Reading minus the laptop")
        let changes = t.changesSinceLastWeighIn(suitcase)
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(changes.first?.objectID, laptop)
        XCTAssertEqual(changes.first?.gramsDelta, -1400)
    }

    func testSuggestionsMoveTheLaptopToTheBackpack() {
        var (t, suitcase, backpack, laptop) = makeTrip()
        t.recordWeighIn(bag: suitcase, grams: 7800)
        let s = t.moveSuggestions(for: suitcase)
        XCTAssertEqual(s.first?.objectID, laptop, "The smallest thing that solves it")
        XCTAssertEqual(s.first?.targetID, backpack)
        XCTAssertEqual(s.first?.solvesIt, true)
    }
}

final class CheckTests: XCTestCase {
    func testPlugsAndAdapters() {
        var t = Trip()
        t.destinations = ["SG"]
        let charger = t.add(.compactUSBPlug)
        if let i = t.index(of: charger) { t.objects[i].options.plugType = .typeIUnearthed }
        XCTAssertTrue(t.checks().contains { $0.id == "plug-typeIUnearthed-SG" })

        let adapter = t.add(.plugAdapter)
        if let i = t.index(of: adapter) {
            t.objects[i].options.adapterFrom = .typeIEarthed
            t.objects[i].options.adapterTo = .G
        }
        let issues = t.checks()
        XCTAssertFalse(issues.contains { $0.id == "plug-typeIUnearthed-SG" }, "Adapter for earthed I takes unearthed I")
        XCTAssertTrue(issues.contains { $0.id == "adapter-unpacked-typeIUnearthed-SG" })
    }

    func testPlugFits() {
        XCTAssertEqual(PlugType.typeG.fit(in: .G), .fits)
        XCTAssertEqual(PlugType.typeIEarthed.fit(in: .G), .noFit)
        if case .mayFit = PlugType.typeF.fit(in: .E) {} else { XCTFail("F in E may fit") }
        XCTAssertEqual(Countries.named("au")?.sockets, [.I])
    }

    func testCabinRules() {
        var t = Trip()
        let checked = BagAllowance(name: "Checked", kind: .checked, maxWeightGrams: 23000)
        let cabin = BagAllowance(name: "Cabin", kind: .cabin, maxWeightGrams: 7000)
        t.allowances = [checked, cabin]
        let suitcase = t.add(.suitcase)
        let backpack = t.add(.backpack)
        t.match(bag: suitcase, flight: nil, to: checked.id)
        t.match(bag: backpack, flight: nil, to: cabin.id)
        let bank = t.add(.powerbank, at: .inside(suitcase))
        let shampoo = t.add(.shampoo, at: .inside(backpack))
        if let i = t.index(of: shampoo) { t.objects[i].options.volumeMillilitres = 250 }
        let ids = Set(t.checks().map(\.id))
        XCTAssertTrue(ids.contains("battery-checked-\(bank)"))
        XCTAssertTrue(ids.contains("liquid-100-\(shampoo)"))
        XCTAssertTrue(ids.contains("liquid-bag-\(shampoo)"))

        let ziplock = t.add(.resealableBag, at: .inside(backpack))
        try? t.move(shampoo, to: .inside(ziplock))
        XCTAssertFalse(t.checks().contains { $0.id == "liquid-bag-\(shampoo)" })
        XCTAssertTrue(t.breaksCabinRules(t.object(bank)!, goingInto: suitcase))
        XCTAssertFalse(t.breaksCabinRules(t.object(bank)!, goingInto: backpack))
    }

    func testOversizeAndPieces() {
        var t = Trip()
        let cabin = BagAllowance(name: "Cabin", kind: .cabin, maxWeightGrams: 7000,
                                 maxDimensionsCm: Dimensions(width: 40, depth: 20, height: 55))
        t.allowances = [cabin]
        let big = t.add(.suitcase)  // medium: 44 × 27 × 68
        let small = t.add(.slingBag)
        t.match(bag: big, flight: nil, to: cabin.id)
        t.match(bag: small, flight: nil, to: cabin.id)
        let ids = Set(t.checks().map(\.id))
        XCTAssertTrue(ids.contains("dims-\(big)-\(cabin.id)"))
        XCTAssertFalse(ids.contains("dims-\(small)-\(cabin.id)"))
        XCTAssertTrue(ids.contains("pieces-\(cabin.id)"))
    }
}

final class CodecAndTransformTests: XCTestCase {
    func testRoundTrip() throws {
        var t = Trip(name: "Singapore")
        t.travellers = [Traveller(name: "Alice", colourIndex: 2)]
        t.destinations = ["SG"]
        t.startDate = Date(timeIntervalSince1970: 1_800_000_000)
        let bag = t.add(.suitcase)
        t.add(.socks, at: .inside(bag))
        t.add(.toothbrush, at: .worn(t.travellers[0].id))
        t.recordWeighIn(bag: bag, grams: 12_000, at: Date(timeIntervalSince1970: 1_800_000_100))
        let data = try TripCodec.encode(t)
        let back = try TripCodec.decode(data)
        XCTAssertEqual(back, t)
    }

    func testOldFilesWithMissingFieldsStillOpen() throws {
        let id = UUID()
        let json = """
        {"name": "Minimal", "objects": [{"id": "\(id.uuidString)", "kind": "socks"}]}
        """
        let t = try TripCodec.decode(Data(json.utf8))
        XCTAssertEqual(t.object(id)?.name, "Socks")
        XCTAssertEqual(t.object(id)?.location, .unpacked)
        XCTAssertEqual(t.settings.weightUnit, .kilograms)
    }

    func testNewerFilesAreRefused() {
        let json = #"{"schemaVersion": 99, "name": "Future"}"#
        XCTAssertThrowsError(try TripCodec.decode(Data(json.utf8)))
    }

    func testCopiesHaveNewIdentitiesButSameShape() {
        var t = Trip(name: "Away")
        let alice = Traveller(name: "Alice")
        t.travellers = [alice]
        let f = Flight(airline: "QDVC Air", label: "PER → SIN")
        t.flights = [f]
        t.allowances = [BagAllowance(flightID: f.id, name: "Checked", maxWeightGrams: 23000)]
        let bag = t.add(.suitcase)
        t.match(bag: bag, flight: f.id, to: t.allowances[0].id)
        let shampoo = t.add(.shampoo, at: .inside(bag))
        t.add(.shirt, at: .inside(bag), owner: alice.id)
        t.recordWeighIn(bag: bag, grams: 10_000)

        let back = t.copyForReturnTrip(leavingOut: [shampoo])
        XCTAssertEqual(back.objects.count, 2)
        XCTAssertTrue(back.weighIns.isEmpty)
        XCTAssertEqual(back.flights.first?.label, "SIN → PER")
        let newBag = back.rootBags[0]
        XCTAssertNotEqual(newBag.id, bag)
        XCTAssertEqual(back.children(of: newBag.id).count, 1)
        XCTAssertEqual(back.weightLimitGrams(newBag.id), 23000)
        XCTAssertEqual(back.children(of: newBag.id).first?.ownerID, back.travellers[0].id)
    }

    func testClothingSuggestions() {
        var t = Trip()
        t.startDate = Date(timeIntervalSince1970: 1_800_000_000)
        t.endDate = t.startDate!.addingTimeInterval(4 * 86_400)
        XCTAssertEqual(t.nights, 4)
        let socks = t.add(.socks)
        let s = t.clothingSuggestions()
        let sockSuggestion = s.first { $0.kind == .socks }
        XCTAssertEqual(sockSuggestion?.suggestedQuantity, 5)
        XCTAssertEqual(sockSuggestion?.existingObjectID, socks)
        t.apply(sockSuggestion!)
        XCTAssertEqual(t.object(socks)?.quantity, 5)
    }

    func testPackingListMarkdown() {
        var t = Trip(name: "Weekend")
        let bag = t.add(.backpack)
        let shirt = t.add(.shirt, at: .inside(bag))
        if let i = t.index(of: shirt) { t.objects[i].isPacked = true }
        let md = t.packingList().markdown
        XCTAssertTrue(md.contains("## Backpack"))
        XCTAssertTrue(md.contains("- [x] Shirt (200 g)"))
    }
}

final class LayoutTests: XCTestCase {
    func testFlatlayPlacesEveryObjectWithoutOverlap() {
        var t = Trip()
        let bag = t.add(.suitcase)
        for kind in [ObjectKind.shirt, .trousers, .socks, .laptop, .passport, .toothbrush] {
            t.add(kind, at: .inside(bag))
        }
        t.add(.pouch)
        let layout = LayoutEngine.flatlay(t, grouping: .byBag)
        XCTAssertEqual(Set(layout.placements.map(\.objectID)), Set(t.objects.map(\.id)))
        for (i, a) in layout.placements.enumerated() {
            for b in layout.placements[(i + 1)...] {
                let apart = abs(a.x - b.x) >= (a.footprintWidth + b.footprintWidth) / 2 - 1e-9
                    || abs(a.z - b.z) >= (a.footprintDepth + b.footprintDepth) / 2 - 1e-9
                XCTAssertTrue(apart, "\(a.objectID) overlaps \(b.objectID)")
            }
        }
        XCTAssertTrue(layout.regions.contains { $0.dropTarget == .inside(bag) })
        XCTAssertTrue(layout.regions.contains { $0.dropTarget == .unpacked })
    }

    func testFlatlayStandsBagsUpAndOpensSuitcases() {
        var t = Trip()
        let suitcase = t.add(.suitcase)
        let weekender = t.add(.weekender)
        t.add(.shirt, at: .inside(weekender))
        let layout = LayoutEngine.flatlay(t, grouping: .byBag)
        let open = layout.placement(for: suitcase)!
        XCTAssertEqual(open.pose, .open)
        XCTAssertEqual(open.footprintWidth, 2 * 0.44 + 0.015, accuracy: 1e-9, "Lid beside the base")
        XCTAssertEqual(open.height, 0.135, accuracy: 1e-9, "Half the depth")
        XCTAssertEqual(layout.placement(for: weekender)?.pose, .standing)
        // Everything stands on a cluster's platform, and the labels are on the front edge.
        XCTAssertTrue(layout.placements.allSatisfy { $0.y == LayoutEngine.platformHeight })
        XCTAssertTrue(layout.regions.allSatisfy { $0.labelEdge == .front })
        for r in layout.regions {
            for p in layout.placements where r.contains(x: p.x, z: p.z) {
                XCTAssertLessThan(p.z + p.footprintDepth / 2, r.maxZ - 0.05, "Room for the label in front")
            }
        }
        // In the packed view the suitcase is closed and standing; opened, it lies open.
        XCTAssertEqual(LayoutEngine.packed(t, focus: nil).placement(for: suitcase)?.pose, .standing)
        XCTAssertEqual(LayoutEngine.packed(t, focus: suitcase).placement(for: suitcase)?.pose, .open)
    }

    func testPackedViewHidesContentsUntilOpened() {
        var t = Trip()
        let bag = t.add(.suitcase)
        let pouch = t.add(.pouch, at: .inside(bag))
        let comb = t.add(.comb, at: .inside(pouch))
        let root = LayoutEngine.packed(t, focus: nil)
        XCTAssertNotNil(root.placement(for: bag))
        XCTAssertNil(root.placement(for: pouch))
        let inside = LayoutEngine.packed(t, focus: bag)
        XCTAssertNotNil(inside.placement(for: pouch))
        XCTAssertNil(inside.placement(for: comb), "The pouch stays closed")
        let p = inside.placement(for: pouch)!
        XCTAssertEqual(LayoutEngine.dropTarget(in: inside, trip: t, x: p.x, z: p.z, dragging: comb), .inside(pouch))
        XCTAssertTrue(inside.regions.contains { $0.dropTarget == .unpacked && $0.isDropZone })
    }
}

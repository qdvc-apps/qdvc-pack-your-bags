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

    func testMoreKindsAndOptions() {
        XCTAssertEqual(ObjectKind.allCases.count, 73)
        XCTAssertTrue(ObjectKind.flipFlops.matches("thongs"))
        XCTAssertTrue(ObjectKind.babyWipes.matches("diaper wipes"))
        XCTAssertTrue(ObjectKind.wirelessEarphones.matches("AirPods"))
        XCTAssertTrue(ObjectKind.throatLozenges.matches("cough drops"))
        XCTAssertTrue(ObjectKind.sunglasses.matches("sunnies"))
        XCTAssertTrue(ObjectKind.foreignCurrency.matches("cash"))
        XCTAssertTrue(ObjectKind.sunscreen.isLiquid && ObjectKind.bodyLotion.isLiquid)
        XCTAssertTrue(ObjectKind.babyWipes.isConsumable && ObjectKind.pills.isConsumable)
        XCTAssertTrue(ObjectKind.babyJacket.isClothing && ObjectKind.sneakers.isClothing)
        XCTAssertEqual(ObjectKind.sneakers.colourLabel, "Colour")
        XCTAssertEqual(ObjectKind.comb.colourLabel, "Colour")
        XCTAssertEqual(ObjectKind.sunglasses.colourLabel, "Frame colour")
        XCTAssertTrue(ObjectKind.shirt.supportsPattern && ObjectKind.babyShirt.supportsPattern)
        XCTAssertFalse(ObjectKind.trousers.supportsPattern)
        XCTAssertEqual(ObjectKind.garbageBag.level, .bag2)

        XCTAssertEqual(PackObject(kind: .wiredEarphones).options.earphoneConnector, .jack35)
        var towel = ObjectOptions()
        towel.towelSize = .large
        XCTAssertEqual(ObjectKind.towel.dimensions(towel).width, 42)
        XCTAssertEqual(ObjectKind.towel.defaultWeightGrams(towel), 800)
        XCTAssertEqual(PackObject(kind: .towel).options.towelSize, .medium)

        var t = Trip()
        let suitcase = t.add(.suitcase)
        let bin = t.add(.garbageBag, at: .inside(suitcase))
        let socks = t.add(.socks, at: .inside(bin))
        XCTAssertEqual(t.object(socks)?.location, .inside(bin), "A garbage bag holds dirty laundry")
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

final class ClusterTests: XCTestCase {
    func testClustersGroupThingsInAPlace() throws {
        var t = Trip()
        let suitcase = t.add(.suitcase)
        let shirt = t.add(.shirt, at: .inside(suitcase))
        let socks = t.add(.socks, at: .inside(suitcase))
        let night = t.addCluster(named: "Night things", at: .inside(suitcase), containing: [shirt])
        XCTAssertEqual(t.members(ofCluster: night).map(\.id), [shirt])
        XCTAssertEqual(t.unclustered(at: .inside(suitcase)).map(\.id), [socks])
        XCTAssertEqual(t.pathText(of: shirt), "Medium suitcase › Night things › Shirt")

        // Assigning moves the thing to the cluster's place.
        let comb = t.add(.comb)
        try t.assign(comb, toCluster: night)
        XCTAssertEqual(t.object(comb)?.location, .inside(suitcase))
        XCTAssertEqual(t.clusterID(of: t.object(comb)!), night)
        // Moving elsewhere leaves the cluster.
        try t.move(comb, to: .unpacked)
        XCTAssertNil(t.object(comb)?.clusterID)

        // Flatlay: a sub-cluster region that takes drops into the cluster.
        let layout = LayoutEngine.flatlay(t, grouping: .byBag)
        let region = try XCTUnwrap(layout.regions.first { $0.id == "cluster-\(night)" })
        XCTAssertEqual(region.destination, DropDestination(.inside(suitcase), cluster: night))
        XCTAssertGreaterThanOrEqual(region.level, 2)
        let p = try XCTUnwrap(layout.placement(for: shirt))
        XCTAssertTrue(region.contains(x: p.x, z: p.z))
        XCTAssertEqual(p.y, region.surfaceY, accuracy: 1e-9, "Standing on the sub-cluster's platform")
        XCTAssertEqual(LayoutEngine.dropDestination(in: layout, trip: t, x: region.centreX, z: region.maxZ - 0.01,
                                                    dragging: socks),
                       DropDestination(.inside(suitcase), cluster: night))

        // Removing the bag keeps the cluster, now with the things not packed yet.
        t.remove(suitcase)
        XCTAssertEqual(t.cluster(night)?.location, .unpacked)
        XCTAssertEqual(t.members(ofCluster: night).map(\.id), [shirt])

        // Copies keep clusters, with new identities.
        let copy = t.copyForNewTrip(named: "Again")
        XCTAssertEqual(copy.clusters.count, 1)
        XCTAssertNotEqual(copy.clusters[0].id, night)
        XCTAssertEqual(copy.members(ofCluster: copy.clusters[0].id).count, 1)

        // Saved and read back.
        let back = try TripCodec.decode(try TripCodec.encode(t))
        XCTAssertEqual(back.clusters, t.clusters)
        XCTAssertEqual(back.object(shirt)?.clusterID, night)

        t.removeCluster(night)
        XCTAssertNil(t.object(shirt)?.clusterID)
        XCTAssertNotNil(t.object(shirt), "Removing a cluster keeps its things")
    }

    func testBagsWithContentsBecomeSubClusters() throws {
        var t = Trip()
        let suitcase = t.add(.suitcase)
        let pouch = t.add(.pouch, at: .inside(suitcase))
        let brush = t.add(.toothbrush, at: .inside(pouch))
        let emptyPouch = t.add(.pouch, at: .inside(suitcase))
        let layout = LayoutEngine.flatlay(t, grouping: .byBag)
        let sub = try XCTUnwrap(layout.regions.first { $0.id == "bag-\(pouch)" })
        XCTAssertEqual(sub.dropTarget, .inside(pouch))
        for id in [pouch, brush] {
            let p = try XCTUnwrap(layout.placement(for: id))
            XCTAssertTrue(sub.contains(x: p.x, z: p.z))
        }
        XCTAssertFalse(layout.regions.contains { $0.id == "bag-\(emptyPouch)" }, "An empty pouch is just a thing")
    }

    func testLuggageClassGroups() throws {
        var t = Trip()
        let big = t.add(.suitcase)
        let backpack = t.add(.backpack)
        let pram = t.add(.pramBag)
        XCTAssertEqual(t.luggageClass(ofBag: big), .checked)
        XCTAssertEqual(t.luggageClass(ofBag: backpack), .cabin)
        XCTAssertEqual(t.luggageClass(ofBag: pram), .checked)

        let layout = LayoutEngine.flatlay(t, grouping: .byBag)
        let checked = try XCTUnwrap(layout.regions.first { $0.id == "class-checked" })
        let cabin = try XCTUnwrap(layout.regions.first { $0.id == "class-cabin" })
        XCTAssertEqual(checked.level, 0)
        XCTAssertNil(checked.dropTarget)
        XCTAssertTrue(checked.subtitle.hasPrefix("2 bags"))
        for (id, mat) in [(big, checked), (pram, checked), (backpack, cabin)] {
            let p = try XCTUnwrap(layout.placement(for: id))
            XCTAssertTrue(mat.contains(x: p.x, z: p.z))
        }
        // Chosen by hand, then decided by an allowance.
        if let i = t.index(of: backpack) { t.objects[i].options.luggageClass = .checked }
        XCTAssertEqual(t.luggageClass(ofBag: backpack), .checked)
        t.allowances.append(BagAllowance(name: "Carry-on", kind: .cabin))
        t.match(bag: backpack, flight: nil, to: t.allowances[0].id)
        XCTAssertEqual(t.luggageClass(ofBag: backpack), .cabin)
        XCTAssertTrue(t.luggageClassComesFromAllowance(backpack))
        // The packed view groups the closed bags the same way.
        XCTAssertTrue(LayoutEngine.packed(t, focus: nil).regions.contains { $0.id == "class-checked" })
    }

    func testTallThingsDontHideLabelsBehindThem() {
        var t = Trip()
        for _ in 0..<4 { t.add(.suitcase) }
        t.add(.backpack)
        t.add(.travelPram)
        let layout = LayoutEngine.flatlay(t, grouping: .byBag)
        for r in layout.regions where !r.isDropZone {
            let labelZ = r.maxZ - LayoutEngine.footer(level: r.level) * 0.36
            for p in layout.placements where p.x + p.footprintWidth / 2 > r.minX && p.x - p.footprintWidth / 2 < r.maxX {
                let back = p.z - p.footprintDepth / 2
                guard back > r.maxZ else { continue }
                XCTAssertGreaterThanOrEqual(back - labelZ, 0.75 * (p.y + p.height) - 0.03,
                                            "\(r.title)'s label is hidden by something in front")
            }
        }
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
        // Everything stands on the platform of the innermost region around it, and the labels
        // are on the front edge.
        for p in layout.placements {
            let around = layout.regions.filter { $0.contains(x: p.x, z: p.z) }
            let innermost = around.max { $0.level < $1.level }
            XCTAssertEqual(p.y, innermost?.surfaceY ?? -1, accuracy: 1e-9)
        }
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

    /// A trip with enough bags that the flatlay needs more than one row on the checked mat.
    private func manyBags() -> (Trip, [UUID]) {
        var t = Trip()
        var bags: [UUID] = []
        for _ in 0..<4 { bags.append(t.add(.suitcase)) }
        bags.append(t.add(.pramBag))
        bags.append(t.add(.backpack))
        bags.append(t.add(.slingBag))
        bags.append(t.add(.weekender))
        for (i, s) in bags.prefix(4).enumerated() {
            for k in [ObjectKind.shirt, .trousers, .outerwear, .laptop, .socks, .underwear].prefix(2 + i) {
                t.add(k, at: .inside(s))
            }
        }
        let pouch = t.add(.pouch, at: .inside(bags[5]))
        t.add(.toothbrush, at: .inside(pouch))
        t.add(.passport, at: .inside(bags[5]))
        let loose = t.add(.pouch)
        t.add(.comb, at: .inside(loose))
        t.add(.plugAdapter)
        t.add(.sunglasses)
        return (t, bags)
    }

    /// Checks that rectangles (by name: left and back edges) share rows, and are in the same order
    /// along each row and from back to front, in both views.
    private func assertSameArrangement(_ a: [String: (x: Double, z: Double)], _ b: [String: (x: Double, z: Double)],
                                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Set(a.keys), Set(b.keys), file: file, line: line)
        let names = a.keys.sorted()
        for (i, m) in names.enumerated() {
            for n in names[(i + 1)...] {
                guard let am = a[m], let an = a[n], let bm = b[m], let bn = b[n] else { continue }
                let sameRowA = abs(am.z - an.z) < 1e-9, sameRowB = abs(bm.z - bn.z) < 1e-9
                XCTAssertEqual(sameRowA, sameRowB, "\(m) and \(n) share a row in one view only", file: file, line: line)
                if sameRowA {
                    XCTAssertEqual(am.x < an.x, bm.x < bn.x, "\(m) and \(n) swap places", file: file, line: line)
                } else {
                    XCTAssertEqual(am.z < an.z, bm.z < bn.z, "\(m) and \(n) swap rows", file: file, line: line)
                }
            }
        }
    }

    func testPackedViewKeepsTheFlatlaysRowsAndOrder() {
        let (t, bags) = manyBags()
        let flat = LayoutEngine.flatlay(t, grouping: .byBag)
        let packed = LayoutEngine.packed(t, focus: nil)
        // The mats and clusters on the table, and the bags' clusters on each mat.
        func clusters(_ l: SceneLayout, level: Int) -> [String: (x: Double, z: Double)] {
            var out: [String: (x: Double, z: Double)] = [:]
            for r in l.regions where r.level == level { out[r.id] = (r.minX, r.minZ) }
            return out
        }
        func onTable(_ l: SceneLayout) -> [String: (x: Double, z: Double)] {
            let loose = clusters(l, level: 1).filter { !$0.key.hasPrefix("bag-") }
            return clusters(l, level: 0).merging(loose) { first, _ in first }
        }
        assertSameArrangement(onTable(flat), onTable(packed))
        for mat in ["class-checked", "class-cabin"] {
            func onMat(_ l: SceneLayout) -> [String: (x: Double, z: Double)] {
                guard let m = l.regions.first(where: { $0.id == mat }) else { return [:] }
                return clusters(l, level: 1).filter { m.contains(x: $0.value.x + 0.01, z: $0.value.z + 0.01) }
            }
            assertSameArrangement(onMat(flat), onMat(packed))
        }
        let checkedRows = Set(bags.prefix(5).compactMap { id in flat.regions.first { $0.id == "bag-\(id)" }?.minZ })
        XCTAssertGreaterThan(checkedRows.count, 1, "The test needs more than one row of checked bags")
        // Things not packed yet keep their places too, though the loose pouch is closed when packed.
        func unpacked(_ l: SceneLayout) -> [String: (x: Double, z: Double)] {
            var out: [String: (x: Double, z: Double)] = [:]
            for o in t.unpackedObjects where o.level != .bag1 {
                let name = "\(o.displayName) \(o.id)"
                if let r = l.regions.first(where: { $0.id == "bag-\(o.id)" }) {
                    out[name] = (r.minX, r.minZ)
                } else if let p = l.placement(for: o.id) {
                    out[name] = (p.x - p.footprintWidth / 2, p.z - p.footprintDepth / 2)
                }
            }
            return out
        }
        assertSameArrangement(unpacked(flat), unpacked(packed))
    }

    func testBagsKeepTheirPlacesWhenTheirContentsChange() throws {
        let (start, bags) = manyBags()
        var t = start
        func firstRow(_ l: SceneLayout) throws -> [UUID] {
            let mat = try XCTUnwrap(l.regions.first { $0.id == "class-checked" })
            let clusters = l.regions.filter { r in r.level == 1 && mat.contains(x: r.centreX, z: r.centreZ) }
            let front = clusters.map(\.minZ).min() ?? 0
            return clusters.filter { abs($0.minZ - front) < 1e-9 }.sorted { $0.minX < $1.minX }
                .compactMap { UUID(uuidString: String($0.id.dropFirst(4))) }
        }
        let before = try firstRow(LayoutEngine.flatlay(t, grouping: .byBag))
        XCTAssertEqual(before.first, bags[0], "Bags keep trip order on their mat")
        // Packing a lot into the last suitcase doesn't move it ahead of the others.
        for _ in 0..<6 { t.add(.towel, at: .inside(bags[3])) }
        XCTAssertEqual(try firstRow(LayoutEngine.flatlay(t, grouping: .byBag)).first, bags[0])
        XCTAssertEqual(try firstRow(LayoutEngine.packed(t, focus: nil)).first, bags[0])
    }
}

final class ReplaceAndClusterMoveTests: XCTestCase {
    func testNewKindsAndTheWirelessCharger() throws {
        for kind in [ObjectKind.smartThermometer, .shaver, .smartphone, .wallet, .wirelessCharger] {
            XCTAssertEqual(kind.level, .item, "\(kind)")
        }
        XCTAssertEqual(ObjectKind.wirelessCharger.rawValue, "watchCharger", "Trip files keep the stored value")
        XCTAssertEqual(ObjectKind.wirelessCharger.displayName, "Wireless charging cable")
        XCTAssertTrue(ObjectKind.smartphone.matches("phone"))
        XCTAssertEqual(ObjectKind.usbCCable.colourLabel, "Colour")
        XCTAssertTrue(ObjectKind.pouch.supportsStripes)
        XCTAssertFalse(ObjectKind.shirt.supportsStripes)
        // An old trip file's puck cable comes back with the new name; a name of one's own stays.
        let id = UUID()
        let old = #"{"id":"\#(id.uuidString)","kind":"watchCharger","name":"Smart watch charging puck cable"}"#
        let decoded = try JSONDecoder().decode(PackObject.self, from: Data(old.utf8))
        XCTAssertEqual(decoded.kind, .wirelessCharger)
        XCTAssertEqual(decoded.displayName, "Wireless charging cable")
        let named = #"{"id":"\#(id.uuidString)","kind":"watchCharger","name":"Bedside charger"}"#
        XCTAssertEqual(try JSONDecoder().decode(PackObject.self, from: Data(named.utf8)).name, "Bedside charger")
    }

    func testReplacingABagKeepsWhatsInsideAndWhereItIs() throws {
        var t = Trip()
        let suitcase = t.add(.suitcase)
        let shirt = t.add(.shirt, at: .inside(suitcase))
        let pouch = t.add(.pouch, at: .inside(suitcase))
        let i = try XCTUnwrap(t.index(of: suitcase))
        t.objects[i].isPacked = true
        t.objects[i].weightGrams = 4000
        t.objects[i].options.colourHex = "#123456"
        XCTAssertTrue(t.replacementKinds(for: suitcase).contains(.weekender))
        XCTAssertFalse(t.replacementKinds(for: suitcase).contains(.pouch), "Only other Level 1 bags")
        XCTAssertFalse(t.replacementKinds(for: suitcase).contains(.suitcase))
        try t.replace(suitcase, with: .weekender)
        let bag = try XCTUnwrap(t.object(suitcase))
        XCTAssertEqual(bag.kind, .weekender)
        XCTAssertEqual(bag.displayName, "Weekender bag", "A default name follows the kind")
        XCTAssertTrue(bag.isPacked)
        XCTAssertNil(bag.weightGrams, "The old bag's weight goes")
        XCTAssertEqual(bag.options.colourHex, "#123456", "A chosen colour stays")
        XCTAssertNil(bag.options.suitcaseSize)
        XCTAssertEqual(t.object(shirt)?.location, .inside(suitcase))
        XCTAssertEqual(t.object(pouch)?.location, .inside(suitcase))
        // A name of one's own stays.
        t.objects[i].name = "Big blue"
        try t.replace(suitcase, with: .backpack)
        XCTAssertEqual(t.object(suitcase)?.displayName, "Big blue")
    }

    func testDocumentFoldersStillHoldOnlyDocuments() {
        var t = Trip()
        let backpack = t.add(.backpack)
        let pouch = t.add(.pouch, at: .inside(backpack))
        t.add(.toothbrush, at: .inside(pouch))
        XCTAssertFalse(t.replacementKinds(for: pouch).contains(.documentFolder))
        XCTAssertThrowsError(try t.replace(pouch, with: .documentFolder))
        let folder = t.add(.documentFolder, at: .inside(backpack))
        let passport = t.add(.passport, at: .inside(folder))
        XCTAssertTrue(t.replacementKinds(for: passport).contains(.hotelBooking))
        XCTAssertFalse(t.replacementKinds(for: passport).contains(.shirt), "Not a document, so not in the folder")
    }

    func testMovingAClusterTakesItsThingsAlong() throws {
        var t = Trip()
        let suitcase = t.add(.suitcase)
        let backpack = t.add(.backpack)
        let shirt = t.add(.shirt, at: .inside(suitcase))
        let socks = t.add(.socks, at: .inside(suitcase))
        let other = t.add(.trousers, at: .inside(suitcase))
        let night = t.addCluster(named: "Night things", at: .inside(suitcase), containing: [shirt, socks])
        let places = t.destinations(forCluster: night)
        XCTAssertTrue(places.contains(.inside(backpack)))
        XCTAssertFalse(places.contains(.inside(suitcase)), "Not where it already is")
        try t.moveCluster(night, to: .inside(backpack))
        XCTAssertEqual(t.cluster(night)?.location, .inside(backpack))
        XCTAssertEqual(Set(t.members(ofCluster: night).map(\.id)), [shirt, socks])
        XCTAssertEqual(t.object(shirt)?.location, .inside(backpack))
        XCTAssertEqual(t.object(other)?.location, .inside(suitcase), "Things outside the cluster stay")
    }

    func testAClusterCantGoInsideOneOfItsOwnBags() {
        var t = Trip()
        let suitcase = t.add(.suitcase)
        let pouch = t.add(.pouch, at: .inside(suitcase))
        let cluster = t.addCluster(named: "Toiletries", at: .inside(suitcase), containing: [pouch])
        XCTAssertFalse(t.destinations(forCluster: cluster).contains(.inside(pouch)))
        XCTAssertThrowsError(try t.moveCluster(cluster, to: .inside(pouch)))
        XCTAssertEqual(t.cluster(cluster)?.location, .inside(suitcase), "Nothing moved")
    }
}

final class MoreKindsTests: XCTestCase {
    func testNewColoursAndKinds() {
        for kind in [ObjectKind.wirelessCharger, .smartThermometer, .microfibreCloth, .ethernetCable] {
            XCTAssertEqual(kind.colourLabel, "Colour", "\(kind)")
        }
        XCTAssertEqual(ObjectKind.laptopSleeve.level, .bag2)
        XCTAssertEqual(ObjectKind.shoppingBag.level, .bag2)
        XCTAssertEqual(ObjectKind.babyChangingMat.category, .baby)
        XCTAssertTrue(ObjectKind.wirelessPowerbank.isSpareLithiumBattery, "Same rules as any powerbank")
        XCTAssertTrue(ObjectKind.usbCHub.matches("dongle"))
        XCTAssertTrue(ObjectKind.ethernetCable.matches("RJ45"))
    }

    func testALaptopGoesInItsSleeve() {
        var t = Trip()
        let backpack = t.add(.backpack)
        let sleeve = t.add(.laptopSleeve, at: .inside(backpack))
        let laptop = t.add(.laptop, at: .inside(sleeve))
        XCTAssertEqual(t.object(laptop)?.location, .inside(sleeve))
        XCTAssertTrue(t.replacementKinds(for: sleeve).contains(.shoppingBag))
    }

    func testAWirelessPowerbankInACheckedBagIsFlagged() {
        var t = Trip()
        let checked = BagAllowance(name: "Checked", kind: .checked, maxWeightGrams: 23000)
        t.allowances = [checked]
        let suitcase = t.add(.suitcase)
        t.match(bag: suitcase, flight: nil, to: checked.id)
        let powerbank = t.add(.wirelessPowerbank, at: .inside(suitcase))
        XCTAssertTrue(t.checks().map(\.id).contains("battery-checked-\(powerbank)"),
                      "Spare lithium batteries belong in the cabin")
    }
}

final class PackedFilterTests: XCTestCase {
    func testTheFilterKeepsTheBagsAroundAMatch() throws {
        var t = Trip()
        let suitcase = t.add(.suitcase)
        let pouch = t.add(.pouch, at: .inside(suitcase))
        let comb = t.add(.comb, at: .inside(pouch))
        let shirt = t.add(.shirt, at: .inside(suitcase))
        for id in [suitcase, pouch, shirt] {
            let i = try XCTUnwrap(t.index(of: id))
            t.objects[i].isPacked = true
        }
        let o = { (id: UUID) in t.object(id)! }
        // Not packed: the comb, and the ticked bags it's in, to show where it is; not the shirt.
        XCTAssertTrue(PackedFilter.notPacked.shows(o(comb), in: t))
        XCTAssertTrue(PackedFilter.notPacked.shows(o(pouch), in: t))
        XCTAssertTrue(PackedFilter.notPacked.shows(o(suitcase), in: t))
        XCTAssertFalse(PackedFilter.notPacked.shows(o(shirt), in: t))
        // Packed: the shirt and the bags, not the comb.
        XCTAssertTrue(PackedFilter.packed.shows(o(shirt), in: t))
        XCTAssertFalse(PackedFilter.packed.shows(o(comb), in: t))
        XCTAssertTrue(PackedFilter.all.shows(o(comb), in: t))
        let cluster = t.addCluster(named: "Shirts", at: .inside(suitcase), containing: [shirt])
        XCTAssertFalse(PackedFilter.notPacked.shows(cluster: cluster, in: t), "Nothing in it is left to pack")
        XCTAssertTrue(PackedFilter.packed.shows(cluster: cluster, in: t))
    }

    func testMoreKindsAndColours() {
        XCTAssertEqual(ObjectKind.smallTray.colourLabel, "Colour")
        XCTAssertEqual(ObjectKind.powerbank.colourLabel, "Colour")
        XCTAssertEqual(ObjectKind.analogWatch.colourLabel, "Strap colour")
        XCTAssertEqual(ObjectKind.vest.colourLabel, "Colour", "Clothing")
        XCTAssertTrue(ObjectKind.vest.isClothing)
        XCTAssertTrue(ObjectKind.vest.matches("sleeveless"))
        XCTAssertTrue(ObjectKind.padlock.matches("TSA"))
        XCTAssertTrue(ObjectKind.keys.matches("keyring"))
        XCTAssertEqual(ObjectKind.nailClippers.category, .toiletries)
    }
}
